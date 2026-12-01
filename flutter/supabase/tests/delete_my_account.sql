-- Rollback-only checks for 20261201120000_delete_my_account.
begin;

create function pg_temp.as_user(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
  set role authenticated;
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

create function pg_temp.ok(ok boolean, msg text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'check failed: %', msg; end if;
end $$;

-- Owner with a store; buyer 1 collected and paid yesterday; buyer 2 waits today.
insert into auth.users (id) values
  ('da000000-0000-0000-0000-000000000001'),
  ('da000000-0000-0000-0000-000000000002'),
  ('da000000-0000-0000-0000-000000000003');
insert into public.profiles (id, phone, pin_hash, name, role) values
  ('da000000-0000-0000-0000-000000000001', 'dm-1', 'x', 'dm-owner', 'owner'),
  ('da000000-0000-0000-0000-000000000002', 'dm-2', 'x', 'dm-buyer1', 'buyer'),
  ('da000000-0000-0000-0000-000000000003', 'dm-3', 'x', 'dm-buyer2', 'buyer');
insert into public.stores (id, name, owner_id, is_open, daily_bag_limit, bags_remaining, batch_size, bag_price) values
  ('db000000-0000-0000-0000-000000000001', 'dm-store', 'da000000-0000-0000-0000-000000000001', true, 5, 4, 2, 3.00);
insert into public.purchases (id, store_id, user_id, purchase_date, batch_number, status) values
  ('dc000000-0000-0000-0000-000000000001', 'db000000-0000-0000-0000-000000000001',
   'da000000-0000-0000-0000-000000000002', (now() at time zone 'Asia/Hebron')::date - 1, 1, 'collected'),
  ('dc000000-0000-0000-0000-000000000002', 'db000000-0000-0000-0000-000000000001',
   'da000000-0000-0000-0000-000000000003', (now() at time zone 'Asia/Hebron')::date, 1, 'waiting');
insert into public.payments (purchase_id, store_id, user_id, amount) values
  ('dc000000-0000-0000-0000-000000000001', 'db000000-0000-0000-0000-000000000001',
   'da000000-0000-0000-0000-000000000002', 3.00);

-- Anonymous callers cannot run it at all; a missing session is refused.
do $$ begin
  perform pg_temp.ok(not has_function_privilege('anon', 'public.delete_my_account()', 'EXECUTE'), 'anon cannot execute');
end $$;
select pg_temp.as_user(null);
select pg_temp.must_fail($$select public.delete_my_account()$$, 'authentication required');

-- Owners and buyers with a booking still to collect go through support.
select pg_temp.as_user('da000000-0000-0000-0000-000000000001');
select pg_temp.must_fail($$select public.delete_my_account()$$, 'account managed by support');
select pg_temp.as_user('da000000-0000-0000-0000-000000000003');
select pg_temp.must_fail($$select public.delete_my_account()$$, 'active booking');

-- Buyer 1 deletes: account, profile and bookings go; the payment stays, detached.
select pg_temp.as_user('da000000-0000-0000-0000-000000000002');
select public.delete_my_account();
reset role;
do $$ begin
  perform pg_temp.ok(not exists (select 1 from auth.users where id = 'da000000-0000-0000-0000-000000000002'), 'auth user deleted');
  perform pg_temp.ok(not exists (select 1 from public.profiles where id = 'da000000-0000-0000-0000-000000000002'), 'profile deleted');
  perform pg_temp.ok(not exists (select 1 from public.purchases where id = 'dc000000-0000-0000-0000-000000000001'), 'booking deleted');
  perform pg_temp.ok((select count(*) = 1 from public.payments
    where store_id = 'db000000-0000-0000-0000-000000000001' and amount = 3.00
      and user_id is null and purchase_id is null), 'payment kept and detached');
  perform pg_temp.ok((select count(*) = 2 from public.profiles where phone in ('dm-1', 'dm-3')), 'other accounts untouched');
end $$;

rollback;
