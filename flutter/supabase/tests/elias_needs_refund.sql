-- Support's needs-refund list and mark-refunded (20261209151000). Each call
-- runs as a real role with a JWT subject, like PostgREST. Rolls back fixtures.
begin;
reset role;
create function pg_temp.as_user(uid uuid, r text default 'authenticated') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
  execute format('set role %I', r);
end $$;
create function pg_temp.must_fail(stmt text, needle text) returns void language plpgsql as $$
begin execute stmt; raise exception 'unexpected success';
exception when others then
 if sqlerrm = 'unexpected success' or position(needle in sqlerrm) = 0 then raise; end if;
end $$;

-- Clients still cannot read holds directly.
do $$ begin
  if has_table_privilege('authenticated', 'public.payment_holds', 'select')
     or has_table_privilege('anon', 'public.payment_holds', 'select') then
    raise exception 'clients can read payment_holds'; end if;
  if has_function_privilege('anon', 'public.admin_list_needs_refund()', 'execute')
     or has_function_privilege('anon', 'public.admin_mark_refunded(uuid)', 'execute') then
    raise exception 'anon can call the refund functions'; end if;
end $$;

insert into auth.users(id) values
 ('e6100000-0000-0000-0000-000000000001'), ('e6100000-0000-0000-0000-000000000002'),
 ('e6100000-0000-0000-0000-000000000003'), ('e6100000-0000-0000-0000-000000000004');
insert into public.profiles(id, phone, pin_hash, name, role) values
 ('e6100000-0000-0000-0000-000000000001', 'nr-admin', 'x', 'Admin', 'buyer'),
 ('e6100000-0000-0000-0000-000000000002', 'nr-owner', 'x', 'Owner', 'owner'),
 ('e6100000-0000-0000-0000-000000000003', 'nr-one', 'x', 'One', 'buyer'),
 ('e6100000-0000-0000-0000-000000000004', 'nr-two', 'x', 'Two', 'buyer');
insert into public.admins(user_id) values ('e6100000-0000-0000-0000-000000000001');
insert into public.stores(id, name, owner_id, status, is_open, daily_bag_limit, bags_remaining, batch_size, bag_price) values
 ('e6000000-0000-0000-0000-000000000001', 'Bakery R', 'e6100000-0000-0000-0000-000000000002', 'active', true, 3, 3, 1, 3.00);
-- One owed refund, one paid booking, one already refunded, one released.
insert into public.payment_holds(id, user_id, store_id, hold_date, amount, status, payment_reference,
                                 needs_refund, refund_reason, mobile, refunded_at) values
 ('e6200000-0000-0000-0000-000000000001', 'e6100000-0000-0000-0000-000000000003', 'e6000000-0000-0000-0000-000000000001',
  current_date, 3.20, 'paid', 'PAY-NR1', true, 'already_booked', '0599000001', null),
 ('e6200000-0000-0000-0000-000000000002', 'e6100000-0000-0000-0000-000000000004', 'e6000000-0000-0000-0000-000000000001',
  current_date, 3.20, 'paid', 'PAY-OK', false, null, '0599000002', null),
 ('e6200000-0000-0000-0000-000000000003', 'e6100000-0000-0000-0000-000000000004', 'e6000000-0000-0000-0000-000000000001',
  current_date - 1, 3.20, 'paid', 'PAY-NR0', true, 'day_passed', '0599000002', now() - interval '1 day'),
 ('e6200000-0000-0000-0000-000000000004', 'e6100000-0000-0000-0000-000000000003', 'e6000000-0000-0000-0000-000000000001',
  current_date - 1, 3.20, 'released', 'PAY-RL', false, null, '0599000001', null);

-- Non-admins are refused by both functions.
select pg_temp.as_user('e6100000-0000-0000-0000-000000000003');
select pg_temp.must_fail('select * from public.admin_list_needs_refund()', 'not authorized');
select pg_temp.must_fail($q$select public.admin_mark_refunded('e6200000-0000-0000-0000-000000000001')$q$, 'not authorized');
select pg_temp.must_fail('select * from public.payment_holds', 'permission denied');
reset role;

-- The list shows only needs-refund holds not yet refunded, with what support needs.
select pg_temp.as_user('e6100000-0000-0000-0000-000000000001');
do $$ declare r record; n int; begin
  select count(*) into n from public.admin_list_needs_refund();
  if n <> 1 then raise exception 'list has % rows, want 1', n; end if;
  select * into r from public.admin_list_needs_refund();
  if r.hold_id <> 'e6200000-0000-0000-0000-000000000001' or r.refund_reason <> 'already_booked'
     or r.amount <> 3.20 or r.store_id <> 'e6000000-0000-0000-0000-000000000001' or r.store_name <> 'Bakery R'
     or r.payment_reference <> 'PAY-NR1' or r.mobile <> '0599000001' then
    raise exception 'list row wrong: %', row_to_json(r); end if;
end $$;

-- Only a needs-refund hold can be marked; marking sets the time and hides it.
select pg_temp.must_fail($q$select public.admin_mark_refunded('e6200000-0000-0000-0000-000000000002')$q$, 'not a needs-refund hold');
select pg_temp.must_fail($q$select public.admin_mark_refunded('e6200000-0000-0000-0000-0000000000ff')$q$, 'not a needs-refund hold');
do $$ declare t timestamptz; t2 timestamptz; begin
  t := public.admin_mark_refunded('e6200000-0000-0000-0000-000000000001');
  if t is null then raise exception 'mark returned no time'; end if;
  if exists (select 1 from public.admin_list_needs_refund()) then raise exception 'refunded hold still listed'; end if;
  -- Marking again keeps the first time.
  t2 := public.admin_mark_refunded('e6200000-0000-0000-0000-000000000001');
  if t2 <> t then raise exception 'second mark moved the time: % / %', t, t2; end if;
end $$;
reset role;
do $$ begin
  if (select refunded_at from public.payment_holds where id = 'e6200000-0000-0000-0000-000000000001') is null then
    raise exception 'refunded_at not stored'; end if;
end $$;

rollback;
