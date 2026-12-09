-- A paid payment that cannot become a booking (20261209120000): recorded with
-- no booking, flagged needs_refund with a reason, bag back on sale; a paid on
-- an earlier day's hold touches no stock. Rolls back fixtures.
begin;
reset role;
create function pg_temp.must_fail(stmt text, needle text) returns void language plpgsql as $$
begin execute stmt; raise exception 'unexpected success';
exception when others then
 if sqlerrm = 'unexpected success' or position(needle in sqlerrm) = 0 then raise; end if;
end $$;
create function pg_temp.bags() returns int language sql as
 $$ select bags_remaining from public.stores where id = 'e2000000-0000-0000-0000-000000000001' $$;

do $$ begin
  if has_function_privilege('authenticated', 'public.elias_settle(text, text, text, numeric, text, text, int, numeric)', 'execute')
     or has_function_privilege('anon', 'public.elias_settle(text, text, text, numeric, text, text, int, numeric)', 'execute') then
    raise exception 'clients can call elias_settle'; end if;
end $$;

insert into auth.users(id) values
 ('e2100000-0000-0000-0000-000000000001'), ('e2100000-0000-0000-0000-000000000002'),
 ('e2100000-0000-0000-0000-000000000003'), ('e2100000-0000-0000-0000-000000000004');
insert into public.profiles(id, phone, pin_hash, name, role) values
 ('e2100000-0000-0000-0000-000000000001', 'up-owner', 'x', 'Owner', 'owner'),
 ('e2100000-0000-0000-0000-000000000002', 'up-one', 'x', 'One', 'buyer'),
 ('e2100000-0000-0000-0000-000000000003', 'up-two', 'x', 'Two', 'buyer'),
 ('e2100000-0000-0000-0000-000000000004', 'up-three', 'x', 'Three', 'buyer');
insert into public.stores(id, name, owner_id, status, is_open, daily_bag_limit, bags_remaining, batch_size, bag_price) values
 ('e2000000-0000-0000-0000-000000000001', 'Bakery C', 'e2100000-0000-0000-0000-000000000001', 'active', true, 3, 3, 1, 3.00);
insert into public.store_payment_accounts(store_id, provider_account_username) values
 ('e2000000-0000-0000-0000-000000000001', 'wallet-c');

-- Wrong amount: payment recorded at the amount paid, no booking, bag back.
do $$ declare h public.payment_holds; p public.payments; begin
  h := public.elias_hold_bag('e2100000-0000-0000-0000-000000000002', 'e2000000-0000-0000-0000-000000000001');
  perform public.elias_attach_reference(h.id, 'PAY-AM', 'otp_sent');
  if pg_temp.bags() <> 2 then raise exception 'hold did not take a bag'; end if;
  h := public.elias_settle('PAY-AM', 'paid', 'JP-AM', 0.01, h.id::text, p_merchant_commission => 0.18);
  if h.status <> 'paid' or not h.needs_refund or h.purchase_id is not null or h.refund_reason <> 'amount_mismatch' then
    raise exception 'amount mismatch not flagged: %', row_to_json(h); end if;
  select * into p from public.payments where payment_reference = 'PAY-AM';
  if p.id is null or p.purchase_id is not null or p.amount <> 0.01 or p.merchant_commission_amount <> 0.18 then
    raise exception 'amount mismatch payment wrong: %', row_to_json(p); end if;
  if exists (select 1 from public.purchases where user_id = 'e2100000-0000-0000-0000-000000000002') then
    raise exception 'amount mismatch booked'; end if;
  if pg_temp.bags() <> 3 then raise exception 'amount mismatch kept the bag: %', pg_temp.bags(); end if;
end $$;

-- Wrong external reference: same as a wrong amount.
do $$ declare h public.payment_holds; begin
  h := public.elias_hold_bag('e2100000-0000-0000-0000-000000000002', 'e2000000-0000-0000-0000-000000000001');
  perform public.elias_attach_reference(h.id, 'PAY-ER', 'otp_sent');
  h := public.elias_settle('PAY-ER', 'paid', null, 3.20, 'someone-else');
  if h.refund_reason <> 'amount_mismatch' or h.purchase_id is not null then
    raise exception 'reference mismatch not flagged: %', row_to_json(h); end if;
  if (select count(*) from public.payments where payment_reference = 'PAY-ER') <> 1 then
    raise exception 'reference mismatch payment not recorded'; end if;
  if pg_temp.bags() <> 3 then raise exception 'reference mismatch kept the bag'; end if;
end $$;

-- A matching paid books once and keeps the commission; a second report changes nothing.
do $$ declare h public.payment_holds; h2 public.payment_holds; begin
  h := public.elias_hold_bag('e2100000-0000-0000-0000-000000000003', 'e2000000-0000-0000-0000-000000000001');
  perform public.elias_attach_reference(h.id, 'PAY-OK', 'otp_sent');
  h := public.elias_settle('PAY-OK', 'paid', 'JP-OK', 3.20, h.id::text, 'wallet-c', p_merchant_commission => 0.19);
  h2 := public.elias_settle('PAY-OK', 'paid', 'JP-OK', 0.01);
  if h.purchase_id is null or h.needs_refund or h.refund_reason is not null or h2.purchase_id <> h.purchase_id then
    raise exception 'matching paid did not book once: % / %', row_to_json(h), row_to_json(h2); end if;
  if (select merchant_commission_amount from public.payments where payment_reference = 'PAY-OK') <> 0.19 then
    raise exception 'commission not stored'; end if;
  if (select count(*) from public.payments where payment_reference = 'PAY-OK') <> 1 then
    raise exception 'double paid made two payments'; end if;
  if pg_temp.bags() <> 2 then raise exception 'booking stock wrong: %', pg_temp.bags(); end if;
end $$;

-- Already booked that day, with a second pending hold holding a bag: the
-- payment is recorded, flagged, and the bag goes back on sale.
do $$ declare h public.payment_holds; begin
  insert into public.payment_holds (user_id, store_id, hold_date, amount, payment_reference, provider_account_username)
  values ('e2100000-0000-0000-0000-000000000003', 'e2000000-0000-0000-0000-000000000001',
          (now() at time zone 'Asia/Hebron')::date, 3.20, 'PAY-AB', 'wallet-c');
  update public.stores set bags_remaining = bags_remaining - 1 where id = 'e2000000-0000-0000-0000-000000000001';
  h := public.elias_settle('PAY-AB', 'paid', 'JP-AB', 3.20, p_provider_account_username => 'wallet-c');
  if h.status <> 'paid' or not h.needs_refund or h.refund_reason <> 'already_booked' or h.purchase_id is not null then
    raise exception 'already booked not flagged: %', row_to_json(h); end if;
  if (select count(*) from public.payments where payment_reference = 'PAY-AB' and purchase_id is null) <> 1 then
    raise exception 'already booked payment not recorded'; end if;
  if pg_temp.bags() <> 2 then raise exception 'already booked kept the bag: %', pg_temp.bags(); end if;
end $$;

-- A paid on yesterday's hold: recorded, day_passed, no booking, today's stock untouched.
do $$ declare h public.payment_holds; begin
  insert into public.payment_holds (user_id, store_id, hold_date, amount, payment_reference)
  values ('e2100000-0000-0000-0000-000000000004', 'e2000000-0000-0000-0000-000000000001',
          (now() at time zone 'Asia/Hebron')::date - 1, 3.20, 'PAY-DP');
  h := public.elias_settle('PAY-DP', 'paid', 'JP-DP', 3.20);
  if h.status <> 'paid' or not h.needs_refund or h.refund_reason <> 'day_passed' or h.purchase_id is not null then
    raise exception 'day passed not flagged: %', row_to_json(h); end if;
  if exists (select 1 from public.purchases where user_id = 'e2100000-0000-0000-0000-000000000004') then
    raise exception 'day passed booked'; end if;
  if (select count(*) from public.payments where payment_reference = 'PAY-DP') <> 1 then
    raise exception 'day passed payment not recorded'; end if;
  if pg_temp.bags() <> 2 then raise exception 'day passed changed today''s stock: %', pg_temp.bags(); end if;
end $$;

select pg_temp.must_fail($q$update public.payment_holds set refund_reason = 'nope' where payment_reference = 'PAY-DP'$q$, 'refund_reason');
rollback;
