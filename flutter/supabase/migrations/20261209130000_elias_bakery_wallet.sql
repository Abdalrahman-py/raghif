-- Every payment goes to the bakery's own Jawwal Pay wallet (#102).
--
-- * store_payment_accounts holds one wallet (Elias provider_account_username)
--   per bakery. Only the service role can read it: anon can read every column
--   of stores, so the wallet cannot live there. #101 adds the admin setter
--   that checks the wallet against Elias; until then rows are added by hand.
-- * elias_hold_bag refuses a bakery with no wallet ('bakery has no wallet')
--   before any stock changes, and copies the wallet and the buyer's phone onto
--   the hold. The create and its retries send the hold's copy, so an admin
--   changing the wallet mid-payment changes nothing for that payment.
-- * elias_settle: a `paid` whose provider_account_username differs from the
--   hold's copy, or is missing, is recorded with no booking, needs_refund,
--   refund_reason 'wallet_mismatch', and the held bag goes back on sale.
-- Columns on payment_holds stay nullable: holds made before this have none.
-- Lock order unchanged: stores row first, then the hold / purchase row.

create table public.store_payment_accounts (
  store_id uuid primary key references public.stores(id) on delete cascade,
  provider_account_username text not null check (btrim(provider_account_username) <> ''),
  verified_at timestamptz not null default now(),
  verified_by uuid
);
alter table public.store_payment_accounts enable row level security;
revoke all on public.store_payment_accounts from public, anon, authenticated;
grant select on public.store_payment_accounts to service_role;

alter table public.payment_holds
  add column provider_account_username text,
  add column mobile text;

-- Hold one bag for p_user_id at p_store_id for today. A retry for the same
-- store returns the open hold (the edge function then retries the Elias create
-- with the same Idempotency-Key = hold id, and the hold's wallet and phone).
create or replace function public.elias_hold_bag(p_user_id uuid, p_store_id uuid)
returns public.payment_holds
language plpgsql security definer
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Hebron')::date;
  v_store public.stores;
  v_hold public.payment_holds;
  v_taken int;
  v_wallet text;
begin
  select * into v_store from public.stores where id = p_store_id for update;
  if exists (select 1 from public.profiles where id = p_user_id and account_status = 'disabled') then
    raise exception 'account disabled';
  end if;
  if exists (select 1 from public.purchases where user_id = p_user_id and purchase_date = v_today) then
    raise exception 'already reserved a bag today';
  end if;

  select * into v_hold from public.payment_holds
   where user_id = p_user_id and hold_date = v_today and status = 'pending'
   for update;
  if found then
    if v_hold.store_id = p_store_id then return v_hold; end if;
    raise exception 'payment in progress at another bakery';
  end if;

  v_taken := public.elias_taken(p_store_id, v_today);
  if v_store.id is null or v_store.status <> 'active' or not v_store.is_open
     or v_store.bags_remaining <= 0 or v_taken >= v_store.daily_bag_limit then
    raise exception 'store closed or sold out';
  end if;
  select provider_account_username into v_wallet
    from public.store_payment_accounts where store_id = p_store_id;
  if v_wallet is null then raise exception 'bakery has no wallet'; end if;

  insert into public.payment_holds (user_id, store_id, hold_date, amount, provider_account_username, mobile)
  values (p_user_id, p_store_id, v_today, public.elias_charge_amount(v_store.bag_price), v_wallet,
          (select phone from public.profiles where id = p_user_id))
  returning * into v_hold;
  update public.stores
     set bags_remaining = greatest(least(bags_remaining - 1, daily_bag_limit - v_taken - 1), 0)
   where id = p_store_id;
  return v_hold;
end;
$$;

-- Apply a payment status read from Elias. Safe to call any number of times
-- and concurrently (confirm reply, status poll and webhook can all race):
-- the first `paid` decides, the rest return the same hold.
create or replace function public.elias_settle(
  p_reference text, p_status text, p_provider_transaction_id text default null,
  p_amount numeric default null, p_external_reference text default null,
  p_provider_account_username text default null, p_otp_attempts_remaining int default null,
  p_merchant_commission numeric default null)
returns public.payment_holds
language plpgsql security definer
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Hebron')::date;
  v_store_id uuid;
  v_store public.stores;
  v_hold public.payment_holds;
  v_was text;
  v_sold int;
  v_purchase_id uuid;
  v_reason text;
begin
  select store_id into v_store_id from public.payment_holds where payment_reference = p_reference;
  if v_store_id is null then raise exception 'unknown payment_reference'; end if;
  select * into v_store from public.stores where id = v_store_id for update;
  select * into v_hold from public.payment_holds where payment_reference = p_reference for update;

  if v_hold.status = 'paid' then return v_hold; end if;

  if p_status = 'paid' then
    v_was := v_hold.status;
    if v_hold.hold_date <> v_today then
      v_reason := 'day_passed';
    elsif (p_amount is not null and p_amount <> v_hold.amount)
       or (p_external_reference is not null and p_external_reference <> v_hold.id::text) then
      v_reason := 'amount_mismatch';
    elsif p_provider_account_username is null
       or p_provider_account_username is distinct from v_hold.provider_account_username then
      -- Not paid into the wallet this hold named (or Elias did not say): refund.
      v_reason := 'wallet_mismatch';
    else
      select count(*) into v_sold from public.purchases
       where store_id = v_store_id and purchase_date = v_hold.hold_date;
      begin
        insert into public.purchases (store_id, user_id, purchase_date, batch_number, status)
        values (v_store_id, v_hold.user_id, v_hold.hold_date,
                v_sold / greatest(v_store.batch_size, 1) + 1, 'waiting')
        returning id into v_purchase_id;
      exception when unique_violation then
        v_reason := 'already_booked';
      end;
    end if;

    insert into public.payments (purchase_id, store_id, user_id, amount, method, provider,
                                 payment_reference, provider_transaction_id, merchant_commission_amount)
    values (v_purchase_id, v_store_id, v_hold.user_id, coalesce(p_amount, v_hold.amount),
            'jawwal_pay', 'jawwal_pay', p_reference, p_provider_transaction_id, p_merchant_commission)
    on conflict (payment_reference) do nothing;

    update public.payment_holds
       set status = 'paid', elias_status = p_status, purchase_id = v_purchase_id,
           needs_refund = (v_purchase_id is null), refund_reason = v_reason, updated_at = now()
     where id = v_hold.id returning * into v_hold;

    if v_purchase_id is not null and v_was = 'released' then
      -- A released hold gave its bag back; a late `paid` takes one again (may oversell by one).
      update public.stores set bags_remaining = greatest(bags_remaining - 1, 0) where id = v_store_id;
    elsif v_purchase_id is null and v_was = 'pending' and v_reason <> 'day_passed' then
      -- The held bag goes back on sale (same formula as a release).
      update public.stores
         set bags_remaining = least(bags_remaining + 1,
                                    greatest(daily_bag_limit - public.elias_taken(v_store_id, v_hold.hold_date), 0))
       where id = v_store_id;
    end if;
    return v_hold;
  end if;

  if p_status in ('failed', 'expired', 'cancelled') and v_hold.status = 'pending' then
    update public.payment_holds set status = 'released', elias_status = p_status, updated_at = now()
     where id = v_hold.id returning * into v_hold;
    update public.stores
       set bags_remaining = least(bags_remaining + 1,
                                  greatest(daily_bag_limit - public.elias_taken(v_store_id, v_hold.hold_date), 0))
     where id = v_store_id;
    return v_hold;
  end if;

  update public.payment_holds set elias_status = p_status, updated_at = now()
   where id = v_hold.id returning * into v_hold;
  return v_hold;
end;
$$;

