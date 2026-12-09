-- Abandoned holds: give the bag back when the code ran out (#105).
--
-- * New hold status `abandoned`: a `pending` hold whose code deadline
--   (expires_at, or created_at + 10 minutes when Elias gave none) passed more
--   than 5 minutes ago, and whose stored elias_status is not `processing`.
--   Its bag goes back on sale (today's holds only) and the buyer may pay again.
--   Set lazily, never on a timer. Elias's record is never changed.
-- * elias_sweep_abandoned(store default null): service-role cleanup for any
--   date up to today. Locks bakeries in id order with skip locked (a busy
--   bakery is swept next time); the update re-checks each hold under its lock.
--   The edge functions call it as a separate request before their main call.
--   save_store_allocation and admin_update_store sweep their own bakery under
--   the lock they already hold.
-- * elias_hold_bag: the buyer's own retry abandons their pending hold as soon
--   as its deadline has passed (no 5-minute wait), never while processing;
--   both bakeries are locked in id order when that hold is elsewhere.
-- * elias_settle: a late `paid` on an abandoned hold the same day books and
--   takes a bag again (may oversell by one); a final unpaid status on it only
--   records the status.
-- * delete_my_account first abandons the caller's eligible holds.
--
-- Accepted limit, do not "fix": the processing check reads our stored
-- elias_status, which can be stale. A hold Elias moved to `processing`
-- without telling us can be abandoned, and a late `paid` on it then
-- oversells the bakery by one bag.
-- Lock order unchanged: stores row first, then the hold / purchase row.

alter table public.payment_holds drop constraint payment_holds_status_check;
alter table public.payment_holds add constraint payment_holds_status_check
  check (status in ('pending', 'paid', 'released', 'abandoned'));

-- True when a pending hold's code ran out more than p_grace ago and Elias is
-- not processing it.
create function public.elias_abandonable(h public.payment_holds, p_grace interval)
returns boolean
language sql stable
set search_path = ''
as $$
  select h.status = 'pending' and h.elias_status is distinct from 'processing'
     and coalesce(h.expires_at, h.created_at + interval '10 minutes') + p_grace < now()
$$;

-- Abandon one bakery's eligible holds (optionally one buyer's), any date up
-- to today; give today's bags back. Internal: callers lock bakeries in id order.
create function public.elias_abandon(p_store_id uuid, p_user_id uuid, p_grace interval)
returns int
language plpgsql security definer
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Hebron')::date;
  v_n int;
  v_today_n int;
begin
  perform 1 from public.stores where id = p_store_id for update;
  -- The update re-checks the condition on each row once it holds its lock.
  with gone as (
    update public.payment_holds h set status = 'abandoned', updated_at = now()
     where h.store_id = p_store_id and h.hold_date <= v_today
       and (p_user_id is null or h.user_id = p_user_id)
       and public.elias_abandonable(h, p_grace)
    returning h.hold_date)
  select count(*), count(*) filter (where hold_date = v_today) into v_n, v_today_n from gone;
  if v_today_n > 0 then
    update public.stores
       set bags_remaining = least(bags_remaining + v_today_n,
                                  greatest(daily_bag_limit - public.elias_taken(p_store_id, v_today), 0))
     where id = p_store_id;
  end if;
  return v_n;
end;
$$;

-- Abandon eligible holds at every bakery (or one), skipping bakeries locked
-- by another transaction right now. Never call it inside another RPC that
-- already holds a different bakery's lock.
create function public.elias_sweep_abandoned(p_store_id uuid default null)
returns int
language plpgsql security definer
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Hebron')::date;
  v_store uuid;
  v_n int := 0;
begin
  for v_store in
    select distinct h.store_id from public.payment_holds h
     where h.hold_date <= v_today and (p_store_id is null or h.store_id = p_store_id)
       and public.elias_abandonable(h, interval '5 minutes')
     order by h.store_id
  loop
    perform 1 from public.stores where id = v_store for update skip locked;
    if found then
      v_n := v_n + public.elias_abandon(v_store, null, interval '5 minutes');
    end if;
  end loop;
  return v_n;
end;
$$;

revoke execute on function public.elias_abandonable(public.payment_holds, interval) from public, anon, authenticated;
revoke execute on function public.elias_abandon(uuid, uuid, interval) from public, anon, authenticated, service_role;
revoke execute on function public.elias_sweep_abandoned(uuid) from public, anon, authenticated;
grant execute on function public.elias_sweep_abandoned(uuid) to service_role;

-- Hold one bag for p_user_id at p_store_id for today. A retry for the same
-- store returns the open hold (the edge function then retries the Elias create
-- with the same Idempotency-Key = hold id, and the hold's wallet and phone),
-- unless its code ran out: then it is abandoned and a new hold is made.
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
  v_other uuid;
begin
  -- The buyer's open hold may be at another bakery: lock both bakeries in id order.
  select store_id into v_other from public.payment_holds
   where user_id = p_user_id and hold_date = v_today and status = 'pending';
  perform 1 from public.stores where id in (p_store_id, v_other) order by id for update;
  -- The buyer's own retry: their hold whose code ran out goes now (no 5-minute wait).
  if v_other is not null then
    perform public.elias_abandon(v_other, p_user_id, interval '0');
  end if;
  select * into v_store from public.stores where id = p_store_id;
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

    if v_purchase_id is not null and v_was in ('released', 'abandoned') then
      -- A released or abandoned hold gave its bag back; a late `paid` takes one again (may oversell by one).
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

  -- Anything else (including a final unpaid status on an abandoned hold, whose
  -- bag is already back) only records the status.
  update public.payment_holds set elias_status = p_status, updated_at = now()
   where id = v_hold.id returning * into v_hold;
  return v_hold;
end;
$$;

-- Allocation sweeps its own bakery under its lock. Same body as 20261205120000 otherwise.
create or replace function public.save_store_allocation(p_store_id uuid, p_daily_bag_limit int, p_batch_size int,
  p_purchase_date date, p_open_time time default null, p_close_time time default null)
returns public.stores
language plpgsql security definer
set search_path = ''
as $$
declare
  v_sold int;
  v_future int;
  v_store public.stores;
  v_today date := (now() at time zone 'Asia/Hebron')::date;
begin
  select * into v_store from public.stores where id = p_store_id and owner_id = auth.uid() for update;
  if v_store.id is null then raise exception 'not the store owner'; end if;
  if p_purchase_date is distinct from v_today then raise exception 'allocation is for today only'; end if;
  perform public.elias_sweep_abandoned(p_store_id);
  select count(*) into v_future from public.purchases where store_id = p_store_id and purchase_date = v_today + 1;
  if greatest(p_daily_bag_limit, 0) < v_future then raise exception 'allocation below existing future bookings'; end if;
  v_sold := public.elias_taken(p_store_id, v_today);
  update public.stores set daily_bag_limit = greatest(p_daily_bag_limit, 0), batch_size = greatest(p_batch_size, 1),
    bags_remaining = greatest(p_daily_bag_limit - v_sold, 0), open_time = p_open_time, close_time = p_close_time
  where id = p_store_id returning * into v_store;
  return v_store;
end;
$$;

-- The admin edit sweeps its own bakery under its lock. Same body as 20261205120000 otherwise.
create or replace function public.admin_update_store(
  p_store uuid,
  p_name text default null,
  p_area text default null,
  p_governorate text default null,
  p_daily_bag_limit int default null,
  p_bag_price numeric default null,
  p_batch_size int default null,
  p_open_time time default null,
  p_close_time time default null
)
returns public.stores
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Hebron')::date;
  v_store public.stores;
  v_sold int;
  v_future int;
  v_limit int;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;

  -- stores row first, then purchases: the queue's lock order.
  select * into v_store from public.stores where id = p_store for update;
  if v_store.id is null then raise exception 'store not found'; end if;
  perform public.elias_sweep_abandoned(p_store);

  v_limit := coalesce(p_daily_bag_limit, v_store.daily_bag_limit);
  if v_limit < 0 then raise exception 'daily limit cannot be negative'; end if;
  if p_bag_price is not null and p_bag_price < 0 then
    raise exception 'price cannot be negative';
  end if;

  select count(*) into v_future from public.purchases
   where store_id = p_store and purchase_date = v_today + 1;
  if v_limit < v_future then
    raise exception 'allocation below existing future bookings';
  end if;
  v_sold := public.elias_taken(p_store, v_today);

  update public.stores set
    name = coalesce(nullif(btrim(p_name), ''), name),
    area = coalesce(p_area, area),
    governorate = coalesce(p_governorate, governorate),
    daily_bag_limit = v_limit,
    bags_remaining = greatest(v_limit - v_sold, 0),
    bag_price = coalesce(p_bag_price, bag_price),
    batch_size = greatest(coalesce(p_batch_size, batch_size), 1),
    open_time = coalesce(p_open_time, open_time),
    close_time = coalesce(p_close_time, close_time)
  where id = p_store
  returning * into v_store;
  return v_store;
end;
$$;

-- Abandons the caller's eligible holds first. Same body as 20261209150000 otherwise.
create or replace function public.delete_my_account()
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Hebron')::date;
  v_store uuid;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.profiles where id = v_uid and role = 'owner')
     or exists (select 1 from public.stores where owner_id = v_uid)
     or exists (select 1 from public.admins where user_id = v_uid) then
    raise exception 'account managed by support' using errcode = 'P0001';
  end if;
  -- The caller's holds whose code ran out stop counting first (bakeries in id order).
  for v_store in select distinct store_id from public.payment_holds
                  where user_id = v_uid and status = 'pending' order by store_id loop
    perform public.elias_abandon(v_store, v_uid, interval '5 minutes');
  end loop;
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
