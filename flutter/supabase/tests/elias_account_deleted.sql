-- Account deletion never loses a payment (20261209150000): holds survive
-- with no buyer, a paid on such a hold is recorded as account_deleted and
-- books nothing; only today's pending hold blocks deletion. Rolls back.
begin;
reset role;
create function pg_temp.as_user(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
  set role authenticated;
end $$;
create function pg_temp.must_fail(stmt text, needle text) returns void language plpgsql as $$
begin execute stmt; raise exception 'unexpected success';
exception when others then
 if sqlerrm = 'unexpected success' or position(needle in sqlerrm) = 0 then raise; end if;
end $$;
create function pg_temp.bags() returns int language sql as
 $$ select bags_remaining from public.stores where id = 'e3000000-0000-0000-0000-000000000001' $$;

insert into auth.users(id) values
 ('e3100000-0000-0000-0000-000000000001'), ('e3100000-0000-0000-0000-000000000002'),
 ('e3100000-0000-0000-0000-000000000003'), ('e3100000-0000-0000-0000-000000000004');
insert into public.profiles(id, phone, pin_hash, name, role) values
 ('e3100000-0000-0000-0000-000000000001', 'ad-owner', 'x', 'Owner', 'owner'),
 ('e3100000-0000-0000-0000-000000000002', 'ad-old', 'x', 'Old hold', 'buyer'),
 ('e3100000-0000-0000-0000-000000000003', 'ad-today', 'x', 'Today hold', 'buyer'),
 ('e3100000-0000-0000-0000-000000000004', 'ad-released', 'x', 'Released hold', 'buyer');
insert into public.stores(id, name, owner_id, status, is_open, daily_bag_limit, bags_remaining, batch_size, bag_price) values
 ('e3000000-0000-0000-0000-000000000001', 'Bakery D', 'e3100000-0000-0000-0000-000000000001', 'active', true, 5, 5, 1, 3.00);
insert into public.store_payment_accounts(store_id, provider_account_username) values
 ('e3000000-0000-0000-0000-000000000001', 'wallet-d');

-- Old: a pending hold stuck from yesterday. Released: today's hold released by Elias.
-- Today: a pending hold for today, holding a bag.
insert into public.payment_holds (user_id, store_id, hold_date, amount, payment_reference, provider_account_username, mobile)
values ('e3100000-0000-0000-0000-000000000002', 'e3000000-0000-0000-0000-000000000001',
        (now() at time zone 'Asia/Hebron')::date - 1, 3.20, 'PAY-OLD', 'wallet-d', 'ad-old');
do $$ declare h public.payment_holds; begin
  h := public.elias_hold_bag('e3100000-0000-0000-0000-000000000004', 'e3000000-0000-0000-0000-000000000001');
  perform public.elias_attach_reference(h.id, 'PAY-REL', 'otp_sent');
  perform public.elias_settle('PAY-REL', 'failed');
  h := public.elias_hold_bag('e3100000-0000-0000-0000-000000000003', 'e3000000-0000-0000-0000-000000000001');
  perform public.elias_attach_reference(h.id, 'PAY-TODAY', 'otp_sent');
  if pg_temp.bags() <> 4 then raise exception 'fixture stock wrong: %', pg_temp.bags(); end if;
end $$;

-- Today's pending hold blocks deletion.
select pg_temp.as_user('e3100000-0000-0000-0000-000000000003');
select pg_temp.must_fail($$select public.delete_my_account()$$, 'active booking');

-- An earlier day's pending hold does not; a released hold does not either.
select pg_temp.as_user('e3100000-0000-0000-0000-000000000002');
select public.delete_my_account();
select pg_temp.as_user('e3100000-0000-0000-0000-000000000004');
select public.delete_my_account();
reset role;

-- The holds stay, with no buyer, keeping their copy of the wallet phone.
do $$ begin
  if not exists (select 1 from public.payment_holds where payment_reference = 'PAY-OLD'
                 and user_id is null and status = 'pending' and mobile = 'ad-old') then
    raise exception 'old hold lost on deletion: %', (select row_to_json(h) from public.payment_holds h where payment_reference = 'PAY-OLD'); end if;
  if not exists (select 1 from public.payment_holds where payment_reference = 'PAY-REL'
                 and user_id is null and status = 'released' and mobile = 'ad-released') then
    raise exception 'released hold lost on deletion'; end if;
end $$;

-- A paid on a buyerless hold: payment recorded, account_deleted, no booking, stock untouched.
do $$ declare h public.payment_holds; p public.payments; begin
  h := public.elias_settle('PAY-OLD', 'paid', 'JP-OLD', 3.20, p_provider_account_username => 'wallet-d');
  if h.status <> 'paid' or not h.needs_refund or h.purchase_id is not null or h.refund_reason <> 'account_deleted' then
    raise exception 'old hold paid not flagged: %', row_to_json(h); end if;
  select * into p from public.payments where payment_reference = 'PAY-OLD';
  if p.id is null or p.purchase_id is not null or p.user_id is not null or p.amount <> 3.20 then
    raise exception 'old hold payment wrong: %', row_to_json(p); end if;

  h := public.elias_settle('PAY-REL', 'paid', 'JP-REL', h.amount, p_provider_account_username => 'wallet-d');
  if h.status <> 'paid' or not h.needs_refund or h.purchase_id is not null or h.refund_reason <> 'account_deleted' then
    raise exception 'released hold paid not flagged: %', row_to_json(h); end if;
  if (select count(*) from public.payments where payment_reference = 'PAY-REL') <> 1 then
    raise exception 'released hold payment not recorded'; end if;

  if exists (select 1 from public.purchases where store_id = 'e3000000-0000-0000-0000-000000000001') then
    raise exception 'buyerless paid booked'; end if;
  if pg_temp.bags() <> 4 then raise exception 'buyerless paid changed stock: %', pg_temp.bags(); end if;
end $$;
rollback;
