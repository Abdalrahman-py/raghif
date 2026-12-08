-- Jawwal Pay through ELIAS PRO (API v2): hold the bag, then book only once paid.
--
-- Owner's decisions (2026-12-05):
--  * A bag is held in its own table while the buyer pays. A `purchases` row
--    (the booking, the receipt QR, the owner's queue, the inbox push) is
--    created only after Elias reports `paid`. No unpaid status ever reaches
--    `purchases`, so record_scan, receipts and the queue need no change.
--  * A hold is released only when Elias reports a final non-paid status
--    (failed, expired, cancelled). Never on a clock: Elias says an `otp_sent`
--    payment past `expires_at` is not necessarily dead, and `processing` can
--    still turn `paid`.
--  * A `paid` that arrives after its hold was released is still honoured: the
--    booking is created even if the bakery is oversold by one. Refunds are a
--    manual wallet transfer, so turning a paid buyer away is worse.
--  * The buyer pays the fee: the amount charged is the bag price grossed up
--    so the bakery nets the full price (elias_charge_amount).
--
-- Every function here is for the elias-pay / elias-webhook edge functions
-- only (service role). Clients have no privilege on the table or functions.
-- Lock order is the queue's: stores row first, then the hold / purchase row.

create table public.payment_holds (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  store_id uuid not null references public.stores(id),
  hold_date date not null,
  amount numeric(8, 2) not null check (amount > 0),
  -- pending: the bag is held; paid: turned into a booking; released: bag back on sale.
  status text not null default 'pending' check (status in ('pending', 'paid', 'released')),
  payment_reference text unique,
  elias_status text,
  purchase_id uuid references public.purchases(id) on delete set null,
  -- Paid, but no booking could be made (the buyer already had one that day):
  -- support must transfer the money back by hand.
  needs_refund boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- One open payment per person per day, across all bakeries.
create unique index payment_holds_one_pending_per_day
  on public.payment_holds (user_id, hold_date) where status = 'pending';
create index payment_holds_store_day_pending
  on public.payment_holds (store_id, hold_date) where status = 'pending';

alter table public.payment_holds enable row level security;
revoke all on public.payment_holds from public, anon, authenticated;

alter table public.payments
  add column if not exists payment_reference text unique,
  add column if not exists provider_transaction_id text;

-- shortcut: fee rate is the ~6% the owner was told, unconfirmed by Elias;
-- replace with the confirmed formula (and any fixed part) once they answer.
create function public.elias_charge_amount(p_price numeric)
returns numeric
language sql immutable
set search_path = ''
as $$ select ceil(p_price / (1 - 0.06) * 100) / 100 $$;

-- Bags taken today at a store: paid bookings plus open holds.
create function public.elias_taken(p_store_id uuid, p_date date)
returns int
language sql stable
set search_path = ''
as $$
  select (select count(*) from public.purchases where store_id = p_store_id and purchase_date = p_date)::int
       + (select count(*) from public.payment_holds
           where store_id = p_store_id and hold_date = p_date and status = 'pending')::int
$$;

-- Hold one bag for p_user_id at p_store_id for today. A retry for the same
-- store returns the open hold (the edge function then retries the Elias create
-- with the same Idempotency-Key = hold id).
create function public.elias_hold_bag(p_user_id uuid, p_store_id uuid)
returns public.payment_holds
language plpgsql security definer
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Hebron')::date;
  v_store public.stores;
  v_hold public.payment_holds;
  v_taken int;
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

  insert into public.payment_holds (user_id, store_id, hold_date, amount)
  values (p_user_id, p_store_id, v_today, public.elias_charge_amount(v_store.bag_price))
  returning * into v_hold;
  update public.stores
     set bags_remaining = greatest(least(bags_remaining - 1, daily_bag_limit - v_taken - 1), 0)
   where id = p_store_id;
  return v_hold;
end;
$$;

-- Give an open hold back when its Elias create was refused outright (no
-- payment exists). Refuses once a payment_reference is attached: from then on
-- only elias_settle may release it, on a final status from Elias.
create function public.elias_release_unsent(p_hold_id uuid)
returns public.payment_holds
language plpgsql security definer
set search_path = ''
as $$
declare
  v_store_id uuid;
  v_hold public.payment_holds;
begin
  select store_id into v_store_id from public.payment_holds where id = p_hold_id;
  perform 1 from public.stores where id = v_store_id for update;
  select * into v_hold from public.payment_holds where id = p_hold_id for update;
  if v_hold.id is null then raise exception 'hold not found'; end if;
  if v_hold.payment_reference is not null then raise exception 'payment already created'; end if;
  if v_hold.status <> 'pending' then return v_hold; end if;
  update public.payment_holds set status = 'released', updated_at = now()
   where id = p_hold_id returning * into v_hold;
  update public.stores
     set bags_remaining = least(bags_remaining + 1,
                                greatest(daily_bag_limit - public.elias_taken(v_store_id, v_hold.hold_date), 0))
   where id = v_store_id;
  return v_hold;
end;
$$;

create function public.elias_attach_reference(p_hold_id uuid, p_reference text, p_status text)
returns public.payment_holds
language plpgsql security definer
set search_path = ''
as $$
declare v_hold public.payment_holds;
begin
  update public.payment_holds
     set payment_reference = p_reference, elias_status = p_status, updated_at = now()
   where id = p_hold_id and (payment_reference is null or payment_reference = p_reference)
  returning * into v_hold;
  if v_hold.id is null then raise exception 'hold not found or has another reference'; end if;
  return v_hold;
end;
$$;

-- Apply a payment status read from Elias. Safe to call any number of times
-- and concurrently (confirm reply, status poll and webhook can all race):
-- the first `paid` books, the rest return the same hold.
create function public.elias_settle(
  p_reference text, p_status text, p_provider_transaction_id text default null,
  p_amount numeric default null, p_external_reference text default null)
returns public.payment_holds
language plpgsql security definer
set search_path = ''
as $$
declare
  v_store_id uuid;
  v_store public.stores;
  v_hold public.payment_holds;
  v_sold int;
  v_purchase_id uuid;
begin
  select store_id into v_store_id from public.payment_holds where payment_reference = p_reference;
  if v_store_id is null then raise exception 'unknown payment_reference'; end if;
  select * into v_store from public.stores where id = v_store_id for update;
  select * into v_hold from public.payment_holds where payment_reference = p_reference for update;

  if v_hold.status = 'paid' then return v_hold; end if;

  if p_status = 'paid' then
    -- Book only the payment we created: same hold, same amount.
    if (p_amount is not null and p_amount <> v_hold.amount)
       or (p_external_reference is not null and p_external_reference <> v_hold.id::text) then
      raise exception 'payment does not match hold';
    end if;
    select count(*) into v_sold from public.purchases
     where store_id = v_store_id and purchase_date = v_hold.hold_date;
    begin
      insert into public.purchases (store_id, user_id, purchase_date, batch_number, status)
      values (v_store_id, v_hold.user_id, v_hold.hold_date,
              v_sold / greatest(v_store.batch_size, 1) + 1, 'waiting')
      returning id into v_purchase_id;
    exception when unique_violation then
      v_purchase_id := null; -- already booked that day: money must go back by hand
    end;
    insert into public.payments (purchase_id, store_id, user_id, amount, method, provider,
                                 payment_reference, provider_transaction_id)
    values (v_purchase_id, v_store_id, v_hold.user_id, v_hold.amount, 'jawwal_pay', 'jawwal_pay',
            p_reference, p_provider_transaction_id)
    on conflict (payment_reference) do nothing;
    -- A released hold gave its bag back; a late `paid` takes one again (may oversell by one).
    if v_hold.status = 'released' and v_purchase_id is not null then
      update public.stores set bags_remaining = greatest(bags_remaining - 1, 0) where id = v_store_id;
    end if;
    update public.payment_holds
       set status = 'paid', elias_status = p_status, purchase_id = v_purchase_id,
           needs_refund = (v_purchase_id is null), updated_at = now()
     where id = v_hold.id returning * into v_hold;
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

-- The owner's allocation must count open holds too, or saving it would put
-- held bags back on sale. Same body as 20261027143000 otherwise, now with
-- search_path = '' (AGENTS.md: convert queue RPCs when touching them).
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
  select count(*) into v_future from public.purchases where store_id = p_store_id and purchase_date = v_today + 1;
  if greatest(p_daily_bag_limit, 0) < v_future then raise exception 'allocation below existing future bookings'; end if;
  v_sold := public.elias_taken(p_store_id, v_today);
  update public.stores set daily_bag_limit = greatest(p_daily_bag_limit, 0), batch_size = greatest(p_batch_size, 1),
    bags_remaining = greatest(p_daily_bag_limit - v_sold, 0), open_time = p_open_time, close_time = p_close_time
  where id = p_store_id returning * into v_store;
  return v_store;
end;
$$;

-- The admin bakery edit recomputes today's stock too: count open holds there
-- as well. Same body as 20261104101000 otherwise.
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

-- Deleting an account mid-payment would delete the hold (cascade), and a
-- later `paid` would then be money with no record. Refuse while a payment is
-- open, with the same message as an active booking. Same body as
-- 20261201120000 otherwise.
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
    select 1 from public.payment_holds where user_id = v_uid and status = 'pending'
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

revoke execute on function public.elias_charge_amount(numeric) from public, anon, authenticated;
revoke execute on function public.elias_taken(uuid, date) from public, anon, authenticated;
revoke execute on function public.elias_hold_bag(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.elias_release_unsent(uuid) from public, anon, authenticated;
revoke execute on function public.elias_attach_reference(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.elias_settle(text, text, text, numeric, text) from public, anon, authenticated;
grant execute on function public.elias_charge_amount(numeric) to service_role;
grant execute on function public.elias_taken(uuid, date) to service_role;
grant execute on function public.elias_hold_bag(uuid, uuid) to service_role;
grant execute on function public.elias_release_unsent(uuid) to service_role;
grant execute on function public.elias_attach_reference(uuid, text, text) to service_role;
grant execute on function public.elias_settle(text, text, text, numeric, text) to service_role;
grant select on public.payment_holds to service_role;
