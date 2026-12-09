-- Respect the code deadline and attempts at checkout (#104).
--
-- * payment_holds.expires_at: the code deadline Elias gives with a payment.
--   elias_attach_reference takes it as a new optional input (default null,
--   so the deployed webhook keeps working until it is redeployed); a later
--   link without a deadline keeps the stored one. The checkout refuses a code
--   after it (otp_expired) without calling Elias.
-- * elias_settle: when Elias reports zero OTP attempts left and the status is
--   not paid or processing, the hold is released and its bag goes back on
--   sale. This goes beyond the gateway guide: Elias keeps the payment open
--   until one more confirm fails it. We send no extra confirm; a late paid
--   still books through the released path (may oversell by one).
-- Lock order unchanged: stores row first, then the hold / purchase row.

alter table public.payment_holds add column expires_at timestamptz;

drop function public.elias_attach_reference(uuid, text, text);

create function public.elias_attach_reference(
  p_hold_id uuid, p_reference text, p_status text, p_expires_at timestamptz default null)
returns public.payment_holds
language plpgsql security definer
set search_path = ''
as $$
declare v_hold public.payment_holds;
begin
  update public.payment_holds
     set payment_reference = p_reference, elias_status = p_status,
         expires_at = coalesce(p_expires_at, expires_at), updated_at = now()
   where id = p_hold_id and (payment_reference is null or payment_reference = p_reference)
  returning * into v_hold;
  if v_hold.id is null then raise exception 'hold not found or has another reference'; end if;
  return v_hold;
end;
$$;

revoke execute on function public.elias_attach_reference(uuid, text, text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.elias_attach_reference(uuid, text, text, timestamptz) to service_role;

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

  -- No code attempts left and not paid/processing: release now (see header).
  if v_hold.status = 'pending'
     and (p_status in ('failed', 'expired', 'cancelled')
          or (p_otp_attempts_remaining = 0 and p_status not in ('paid', 'processing'))) then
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
