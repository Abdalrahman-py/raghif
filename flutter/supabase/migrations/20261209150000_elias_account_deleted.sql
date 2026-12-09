-- Deleting an account never loses a payment (#103).
--
-- * payment_holds.user_id becomes nullable and set null on profile deletion:
--   holds survive account deletion and keep their copy of the buyer's wallet
--   phone (mobile) for support.
-- * elias_settle: a `paid` on a hold with no buyer records the payment with no
--   booking, needs_refund, refund_reason 'account_deleted'. Stock goes back
--   only for a pending hold of today (none can exist: deletion refuses it).
-- * delete_my_account refuses only while the buyer has a pending hold for
--   today; an earlier day's stuck hold no longer traps the account.
-- Lock order unchanged: stores row first, then the hold / purchase row.

alter table public.payment_holds
  alter column user_id drop not null,
  drop constraint payment_holds_user_id_fkey,
  add constraint payment_holds_user_id_fkey
    foreign key (user_id) references public.profiles(id) on delete set null;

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
    if v_hold.user_id is null then
      -- The buyer deleted their account: nobody to book for, refund by hand.
      v_reason := 'account_deleted';
    elsif v_hold.hold_date <> v_today then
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
    elsif v_purchase_id is null and v_was = 'pending' and v_hold.hold_date = v_today then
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

create or replace function public.delete_my_account()
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Hebron')::date;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.profiles where id = v_uid and role = 'owner')
     or exists (select 1 from public.stores where owner_id = v_uid)
     or exists (select 1 from public.admins where user_id = v_uid) then
    raise exception 'account managed by support' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from public.purchases
    where user_id = v_uid and purchase_date >= v_today
      and status in ('waiting', 'notified')
  ) or exists (
    -- Only today's open payment; older stuck holds are support's, and survive deletion.
    select 1 from public.payment_holds
    where user_id = v_uid and status = 'pending' and hold_date >= v_today
  ) then
    raise exception 'active booking' using errcode = 'P0001';
  end if;

  delete from auth.users where id = v_uid;
  if not found then
    raise exception 'profile not found' using errcode = 'P0001';
  end if;
end;
$$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
