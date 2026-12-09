-- Every paid payment is recorded, even when it cannot become a booking (#100).
--
-- Before this, a `paid` whose amount or external reference did not match its
-- hold raised and rolled back: money arrived with nothing to show for it. And
-- an `already_booked` `paid` on a pending hold left its bag held for good.
--
-- Now a `paid` that cannot book records one payment with no booking, moves the
-- hold to `paid` with `needs_refund` and a `refund_reason`, and puts a pending
-- hold's bag back on sale:
--  * amount_mismatch  the amount or external reference is not this hold's;
--  * already_booked   the buyer already has a booking that day;
--  * day_passed       the hold is from an earlier day: never books, touches no
--                     stock (bags_remaining is today's stock only).
-- wallet_mismatch and account_deleted are listed now and used by #102 / #103.
-- The payment row records the amount Elias says was paid, and Elias's
-- merchant_commission_amount for audit.
--
-- elias_settle gains three optional inputs (wallet username, OTP attempts
-- left, commission); all default to null so the deployed elias-webhook, which
-- calls it with named arguments, keeps working. Only the commission is used
-- here; the other two are for #102 and #104.
-- Lock order unchanged: stores row first, then the hold / purchase row.

alter table public.payment_holds
  add column refund_reason text check (refund_reason in
    ('amount_mismatch', 'wallet_mismatch', 'already_booked', 'account_deleted', 'day_passed'));

alter table public.payments
  add column merchant_commission_amount numeric(8, 2);

drop function public.elias_settle(text, text, text, numeric, text);

-- Apply a payment status read from Elias. Safe to call any number of times
-- and concurrently (confirm reply, status poll and webhook can all race):
-- the first `paid` decides, the rest return the same hold.
create function public.elias_settle(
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

revoke execute on function public.elias_settle(text, text, text, numeric, text, text, int, numeric)
  from public, anon, authenticated;
grant execute on function public.elias_settle(text, text, text, numeric, text, text, int, numeric)
  to service_role;
