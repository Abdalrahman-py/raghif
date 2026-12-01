-- Rollback-only checks for wallet payments: the simulated client path is gone
-- (20261201155000), and legacy simulated rows still count as cash on pickup.
begin;

create function pg_temp.as_user(uid uuid, r text default 'authenticated') returns void
  language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
  execute format('set role %I', r);
end $$;

create function pg_temp.must_fail(stmt text, needle text) returns void
  language plpgsql as $$
begin
  execute stmt;
  raise exception 'expected failure containing "%" but statement succeeded: %', needle, stmt;
exception when others then
  if sqlerrm like 'expected failure containing%' then raise; end if;
  if position(lower(needle) in lower(sqlerrm)) = 0 then
    raise exception 'wrong failure for [%]: got "%", wanted "%"', stmt, sqlerrm, needle;
  end if;
end $$;

create function pg_temp.ok(ok boolean, msg text) returns void
  language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'check failed: %', msg; end if;
end $$;

insert into auth.users (id) values
  ('c1000000-0000-0000-0000-000000000001'),
  ('c1000000-0000-0000-0000-000000000002'),
  ('c1000000-0000-0000-0000-000000000003');
insert into public.profiles (id, phone, pin_hash, name, role) values
  ('c1000000-0000-0000-0000-000000000001', 'wp-1', 'x', 'wp-owner', 'owner'),
  ('c1000000-0000-0000-0000-000000000002', 'wp-2', 'x', 'wp-buyer1', 'buyer'),
  ('c1000000-0000-0000-0000-000000000003', 'wp-3', 'x', 'wp-buyer2', 'buyer');
insert into public.stores (id, name, owner_id, is_open, daily_bag_limit, bags_remaining, batch_size, bag_price) values
  ('c2000000-0000-0000-0000-000000000001', 'wp-store', 'c1000000-0000-0000-0000-000000000001', true, 5, 5, 2, 4.50);
insert into public.purchases (id, store_id, user_id, purchase_date, batch_number, status) values
  ('c3000000-0000-0000-0000-000000000001', 'c2000000-0000-0000-0000-000000000001',
   'c1000000-0000-0000-0000-000000000002', (now() at time zone 'Asia/Hebron')::date, 1, 'notified'),
  ('c3000000-0000-0000-0000-000000000002', 'c2000000-0000-0000-0000-000000000001',
   'c1000000-0000-0000-0000-000000000003', (now() at time zone 'Asia/Hebron')::date, 1, 'notified');

-- The simulated client paths are gone.
do $$ begin
  perform pg_temp.ok(to_regprocedure('public.record_wallet_payment(uuid)') is null, 'record_wallet_payment dropped');
  perform pg_temp.ok(to_regprocedure('public.verify_my_wallet(text)') is null, 'verify_my_wallet dropped');
end $$;

-- A legacy simulated row, as record_wallet_payment used to write it.
insert into public.payments (purchase_id, store_id, user_id, amount, method, provider) values
  ('c3000000-0000-0000-0000-000000000001', 'c2000000-0000-0000-0000-000000000001',
   'c1000000-0000-0000-0000-000000000002', 4.50, 'jawwal_pay', 'simulated');

-- A simulated wallet payment moved no money (20261109120000): collecting the
-- bag turns it into the cash row, still one row per bag.
select pg_temp.as_user('c1000000-0000-0000-0000-000000000001');
select public.collect_purchase('c3000000-0000-0000-0000-000000000001');
-- The unpaid bag is paid in cash when collected.
select public.collect_purchase('c3000000-0000-0000-0000-000000000002');
reset role;
do $$ begin
  perform pg_temp.ok((select count(*) = 2 from public.payments where store_id = 'c2000000-0000-0000-0000-000000000001'), 'one row per bag');
  perform pg_temp.ok((select method = 'cash' and provider is null and amount = 4.50 from public.payments where purchase_id = 'c3000000-0000-0000-0000-000000000001'), 'simulated becomes cash');
  perform pg_temp.ok((select method = 'cash' and provider is null from public.payments where purchase_id = 'c3000000-0000-0000-0000-000000000002'), 'unpaid becomes cash');
end $$;

-- "Cash taken" counts both bags: the simulated one was paid in cash.
select pg_temp.as_user('c1000000-0000-0000-0000-000000000001');
do $$
declare r record;
begin
  select * into r from public.store_daily_summaries('c2000000-0000-0000-0000-000000000001', 5) limit 1;
  perform pg_temp.ok(r.sold = 2 and r.collected = 2 and r.cash_total = 9.00, 'cash total includes the simulated bag');
end $$;

-- The client never inserts a payment.
select pg_temp.as_user('c1000000-0000-0000-0000-000000000002');
select pg_temp.must_fail($$insert into public.payments (purchase_id, store_id, user_id, amount, method)
  values ('c3000000-0000-0000-0000-000000000001', 'c2000000-0000-0000-0000-000000000001',
          'c1000000-0000-0000-0000-000000000002', 0, 'jawwal_pay')$$, 'permission denied');

reset role;
rollback;
