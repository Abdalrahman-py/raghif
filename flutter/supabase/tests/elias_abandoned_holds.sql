-- Abandoned holds (#105): the bag goes back when the code ran out. Rolls back fixtures.
begin;
reset role;
create function pg_temp.bags(s text) returns int language sql as
 $$ select bags_remaining from public.stores where id = ('e5000000-0000-0000-0000-00000000000' || s)::uuid $$;
create function pg_temp.st(h uuid) returns text language sql as
 $$ select status from public.payment_holds where id = h $$;
create function pg_temp.u(n int) returns uuid language sql as
 $$ select ('e5100000-0000-0000-0000-0000000000' || lpad(n::text, 2, '0'))::uuid $$;
create function pg_temp.a() returns uuid language sql as $$ select 'e5000000-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.b() returns uuid language sql as $$ select 'e5000000-0000-0000-0000-000000000002'::uuid $$;
-- A hold with its code deadline moved back by the given age.
create function pg_temp.hold(n int, s uuid, ref text, age interval, est text default 'otp_sent')
returns uuid language plpgsql as $$
declare h public.payment_holds;
begin
  h := public.elias_hold_bag(pg_temp.u(n), s);
  if ref is not null then
    perform public.elias_attach_reference(h.id, ref, est, now() - age);
  else
    update public.payment_holds set created_at = now() - interval '10 minutes' - age where id = h.id;
  end if;
  return h.id;
end $$;

do $$ begin
  if has_function_privilege('authenticated', 'public.elias_sweep_abandoned(uuid)', 'execute')
     or has_function_privilege('anon', 'public.elias_sweep_abandoned(uuid)', 'execute') then
    raise exception 'clients can call elias_sweep_abandoned'; end if;
  if not has_function_privilege('service_role', 'public.elias_sweep_abandoned(uuid)', 'execute') then
    raise exception 'service_role cannot call elias_sweep_abandoned'; end if;
  if has_function_privilege('authenticated', 'public.elias_abandon(uuid, uuid, interval)', 'execute')
     or has_function_privilege('service_role', 'public.elias_abandon(uuid, uuid, interval)', 'execute') then
    raise exception 'elias_abandon is callable from outside'; end if;
end $$;

insert into auth.users(id) select pg_temp.u(n) from generate_series(1, 14) n;
insert into public.profiles(id, phone, pin_hash, name, role)
  select pg_temp.u(n), 'ab-' || n, 'x', 'Buyer ' || n, case when n = 1 then 'owner' else 'buyer' end
  from generate_series(1, 14) n;
insert into public.stores(id, name, owner_id, status, is_open, daily_bag_limit, bags_remaining, batch_size, bag_price) values
 ('e5000000-0000-0000-0000-000000000001', 'Bakery A', pg_temp.u(1), 'active', true, 20, 20, 1, 3.00),
 ('e5000000-0000-0000-0000-000000000002', 'Bakery B', null, 'active', true, 20, 20, 1, 3.00);
insert into public.store_payment_accounts(store_id, provider_account_username) values
 ('e5000000-0000-0000-0000-000000000001', 'wallet-a'), ('e5000000-0000-0000-0000-000000000002', 'wallet-b');

-- Past the deadline by less than 5 minutes: kept. By more: abandoned, bag back.
do $$ declare h uuid; begin
  h := pg_temp.hold(2, pg_temp.a(), 'PAY-E2', interval '4 minutes');
  perform public.elias_sweep_abandoned();
  if pg_temp.st(h) <> 'pending' or pg_temp.bags('1') <> 19 then
    raise exception 'abandoned before deadline + 5 min: % %', pg_temp.st(h), pg_temp.bags('1'); end if;
  update public.payment_holds set expires_at = now() - interval '6 minutes' where id = h;
  perform public.elias_sweep_abandoned();
  if pg_temp.st(h) <> 'abandoned' or pg_temp.bags('1') <> 20 then
    raise exception 'not abandoned after deadline + 5 min: % %', pg_temp.st(h), pg_temp.bags('1'); end if;
  perform public.elias_sweep_abandoned();
  if pg_temp.bags('1') <> 20 then raise exception 'second sweep gave a bag twice: %', pg_temp.bags('1'); end if;
end $$;

-- No deadline from Elias: creation + 10 minutes stands in for it.
do $$ declare h uuid; begin
  h := pg_temp.hold(3, pg_temp.a(), null, interval '4 minutes');
  perform public.elias_sweep_abandoned();
  if pg_temp.st(h) <> 'pending' then raise exception 'no-deadline hold abandoned early'; end if;
  update public.payment_holds set created_at = now() - interval '16 minutes' where id = h;
  perform public.elias_sweep_abandoned();
  if pg_temp.st(h) <> 'abandoned' or pg_temp.bags('1') <> 20 then
    raise exception 'no-deadline hold not abandoned: % %', pg_temp.st(h), pg_temp.bags('1'); end if;
end $$;

-- Processing is never abandoned, however old.
do $$ declare h uuid; begin
  h := pg_temp.hold(4, pg_temp.a(), 'PAY-E4', interval '1 hour', 'processing');
  perform public.elias_sweep_abandoned();
  if pg_temp.st(h) <> 'pending' or pg_temp.bags('1') <> 19 then
    raise exception 'processing hold abandoned: % %', pg_temp.st(h), pg_temp.bags('1'); end if;
end $$;

-- An earlier day's hold is abandoned without touching today's stock.
do $$ declare h uuid; v int := pg_temp.bags('2'); begin
  insert into public.payment_holds (user_id, store_id, hold_date, amount, created_at)
  values (pg_temp.u(5), pg_temp.b(), (now() at time zone 'Asia/Hebron')::date - 1, 3.20, now() - interval '1 day')
  returning id into h;
  perform public.elias_sweep_abandoned();
  if pg_temp.st(h) <> 'abandoned' then raise exception 'old hold not abandoned'; end if;
  if pg_temp.bags('2') <> v then raise exception 'old hold changed today stock: % -> %', v, pg_temp.bags('2'); end if;
end $$;

-- A hold that turned paid before the sweep took its lock stays paid: the
-- sweep decides on the row as it is under the lock.
do $$ declare h uuid; begin
  h := pg_temp.hold(6, pg_temp.a(), 'PAY-E6', interval '1 hour');
  perform public.elias_settle('PAY-E6', 'paid', 'JP-E6', 3.20, h::text, 'wallet-a');
  perform public.elias_sweep_abandoned();
  if pg_temp.st(h) <> 'paid' or pg_temp.bags('1') <> 18 then
    raise exception 'paid hold touched by sweep: % %', pg_temp.st(h), pg_temp.bags('1'); end if;
end $$;

-- A late paid on an abandoned hold the same day books and takes a bag again;
-- a final unpaid status on one only records it.
do $$ declare h public.payment_holds; begin
  select * into h from public.payment_holds where payment_reference = 'PAY-E2';
  h := public.elias_settle('PAY-E2', 'paid', 'JP-E2', 3.20, h.id::text, 'wallet-a');
  if h.status <> 'paid' or h.purchase_id is null or h.needs_refund then
    raise exception 'late paid on abandoned did not book: %', row_to_json(h); end if;
  if pg_temp.bags('1') <> 17 then raise exception 'late paid stock wrong: %', pg_temp.bags('1'); end if;
end $$;

-- The buyer's own retry after the deadline (no 5-minute wait) gets a new
-- hold; the stock nets out. While processing it gets the same hold.
do $$ declare old uuid; h public.payment_holds; begin
  old := pg_temp.hold(7, pg_temp.a(), 'PAY-E7', interval '1 minute');
  h := public.elias_hold_bag(pg_temp.u(7), pg_temp.a());
  if h.id = old or pg_temp.st(old) <> 'abandoned' then
    raise exception 'retry after deadline kept the old hold: % %', h.id = old, pg_temp.st(old); end if;
  if pg_temp.bags('1') <> 16 then raise exception 'retry stock wrong: %', pg_temp.bags('1'); end if;
  h := public.elias_settle('PAY-E7', 'failed');
  if h.status <> 'abandoned' or h.elias_status <> 'failed' or pg_temp.bags('1') <> 16 then
    raise exception 'final unpaid on abandoned: % %', row_to_json(h), pg_temp.bags('1'); end if;

  old := pg_temp.hold(8, pg_temp.a(), 'PAY-E8', interval '1 hour', 'processing');
  h := public.elias_hold_bag(pg_temp.u(8), pg_temp.a());
  if h.id <> old then raise exception 'retry abandoned a processing hold'; end if;

  -- Not yet past the deadline: same hold.
  old := pg_temp.hold(9, pg_temp.a(), 'PAY-E9', interval '-2 minutes');
  h := public.elias_hold_bag(pg_temp.u(9), pg_temp.a());
  if h.id <> old then raise exception 'retry before deadline abandoned the hold'; end if;
end $$;

-- Retry at another bakery: the old hold is abandoned there and its bag goes back.
do $$ declare old uuid; h public.payment_holds; va int; vb int; begin
  old := pg_temp.hold(10, pg_temp.a(), 'PAY-E10', interval '1 minute');
  va := pg_temp.bags('1'); vb := pg_temp.bags('2');
  h := public.elias_hold_bag(pg_temp.u(10), pg_temp.b());
  if h.store_id <> pg_temp.b() or pg_temp.st(old) <> 'abandoned' then
    raise exception 'retry at another bakery: % %', row_to_json(h), pg_temp.st(old); end if;
  if pg_temp.bags('1') <> va + 1 or pg_temp.bags('2') <> vb - 1 then
    raise exception 'cross-bakery retry stock: % %', pg_temp.bags('1'), pg_temp.bags('2'); end if;
  -- Before its deadline the other bakery's hold still blocks.
  perform pg_temp.hold(11, pg_temp.a(), 'PAY-E11', interval '-2 minutes');
  begin
    perform public.elias_hold_bag(pg_temp.u(11), pg_temp.b());
    raise exception 'open hold at another bakery did not block';
  exception when others then
    if sqlerrm not like '%another bakery%' then raise; end if;
  end;
end $$;

-- Deleting an account first abandons the caller's eligible holds.
do $$ begin perform pg_temp.hold(12, pg_temp.a(), 'PAY-E12', interval '6 minutes'); end $$;
select set_config('request.jwt.claim.sub', pg_temp.u(12)::text, true);
set local role authenticated;
select public.delete_my_account();
reset role;
do $$ begin
  if exists (select 1 from public.profiles where id = pg_temp.u(12)) then raise exception 'account not deleted'; end if;
  if (select status from public.payment_holds where payment_reference = 'PAY-E12') <> 'abandoned' then
    raise exception 'deleted buyer hold not abandoned'; end if;
end $$;

-- Allocation and the admin edit clean up their own bakery and still count
-- open holds. A: bookings E6, E2; open holds E4, E7's new one, E8, E9, E11.
do $$ begin
  perform pg_temp.hold(13, pg_temp.a(), 'PAY-E13', interval '6 minutes');
  perform pg_temp.hold(14, pg_temp.b(), 'PAY-E14', interval '6 minutes');
end $$;
select set_config('request.jwt.claim.sub', pg_temp.u(1)::text, true);
set local role authenticated;
select public.save_store_allocation('e5000000-0000-0000-0000-000000000001', 20, 1, (now() at time zone 'Asia/Hebron')::date);
reset role;
do $$ begin
  if (select status from public.payment_holds where payment_reference = 'PAY-E13') <> 'abandoned' then
    raise exception 'allocation did not clean up its bakery'; end if;
  if (select status from public.payment_holds where payment_reference = 'PAY-E14') <> 'pending' then
    raise exception 'allocation cleaned up another bakery'; end if;
  if pg_temp.bags('1') <> 20 - 2 - 5 then raise exception 'allocation stock: %', pg_temp.bags('1'); end if;
end $$;
insert into public.admins(user_id) values (pg_temp.u(2));
select set_config('request.jwt.claim.sub', pg_temp.u(2)::text, true);
set local role authenticated;
select public.admin_update_store('e5000000-0000-0000-0000-000000000002', p_daily_bag_limit => 20);
reset role;
do $$ begin
  if (select status from public.payment_holds where payment_reference = 'PAY-E14') <> 'abandoned' then
    raise exception 'admin edit did not clean up its bakery'; end if;
  -- B: open hold E10 only.
  if pg_temp.bags('2') <> 20 - 1 then raise exception 'admin edit stock: %', pg_temp.bags('2'); end if;
end $$;
rollback;
