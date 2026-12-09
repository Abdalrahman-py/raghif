-- Bakery wallets (20261209130000): no wallet, no sale; the hold keeps its own
-- copy of wallet and phone; a paid into another wallet, or with none named,
-- is recorded for refund and the bag goes back. Rolls back fixtures.
begin;
reset role;
create function pg_temp.must_fail(stmt text, needle text) returns void language plpgsql as $$
begin execute stmt; raise exception 'unexpected success';
exception when others then
 if sqlerrm = 'unexpected success' or position(needle in sqlerrm) = 0 then raise; end if;
end $$;
create function pg_temp.bags() returns int language sql as
 $$ select bags_remaining from public.stores where id = 'e3000000-0000-0000-0000-000000000001' $$;

-- Clients can neither read wallets nor change them.
do $$ begin
  if has_table_privilege('anon', 'public.store_payment_accounts', 'select')
     or has_table_privilege('authenticated', 'public.store_payment_accounts', 'select')
     or has_table_privilege('authenticated', 'public.store_payment_accounts', 'insert')
     or has_table_privilege('authenticated', 'public.store_payment_accounts', 'update') then
    raise exception 'clients can touch store_payment_accounts'; end if;
  if not has_table_privilege('service_role', 'public.store_payment_accounts', 'select') then
    raise exception 'service_role cannot read wallets'; end if;
end $$;

insert into auth.users(id) values
 ('e3100000-0000-0000-0000-000000000001'), ('e3100000-0000-0000-0000-000000000002'),
 ('e3100000-0000-0000-0000-000000000003'), ('e3100000-0000-0000-0000-000000000004');
insert into public.profiles(id, phone, pin_hash, name, role) values
 ('e3100000-0000-0000-0000-000000000001', 'bw-owner', 'x', 'Owner', 'owner'),
 ('e3100000-0000-0000-0000-000000000002', '0591110001', 'x', 'One', 'buyer'),
 ('e3100000-0000-0000-0000-000000000003', '0591110002', 'x', 'Two', 'buyer'),
 ('e3100000-0000-0000-0000-000000000004', '0591110003', 'x', 'Three', 'buyer');
insert into public.stores(id, name, owner_id, status, is_open, daily_bag_limit, bags_remaining, batch_size, bag_price) values
 ('e3000000-0000-0000-0000-000000000001', 'Bakery D', 'e3100000-0000-0000-0000-000000000001', 'active', true, 3, 3, 1, 3.00);

-- No wallet: refused before any stock changes.
select pg_temp.must_fail($q$select public.elias_hold_bag('e3100000-0000-0000-0000-000000000002','e3000000-0000-0000-0000-000000000001')$q$, 'bakery has no wallet');
do $$ begin
  if pg_temp.bags() <> 3 or exists (select 1 from public.payment_holds where store_id = 'e3000000-0000-0000-0000-000000000001') then
    raise exception 'no-wallet refusal changed stock or made a hold'; end if;
end $$;

insert into public.store_payment_accounts(store_id, provider_account_username)
values ('e3000000-0000-0000-0000-000000000001', 'wallet-d');

-- The hold copies wallet and phone; an admin changing the wallet afterwards
-- changes neither the hold nor its retry, and the paid books against the copy.
do $$ declare h public.payment_holds; again public.payment_holds; begin
  h := public.elias_hold_bag('e3100000-0000-0000-0000-000000000002', 'e3000000-0000-0000-0000-000000000001');
  if h.provider_account_username <> 'wallet-d' or h.mobile <> '0591110001' then
    raise exception 'hold did not copy wallet and phone: %', row_to_json(h); end if;
  update public.store_payment_accounts set provider_account_username = 'wallet-new'
   where store_id = 'e3000000-0000-0000-0000-000000000001';
  again := public.elias_hold_bag('e3100000-0000-0000-0000-000000000002', 'e3000000-0000-0000-0000-000000000001');
  if again.id <> h.id or again.provider_account_username <> 'wallet-d' then
    raise exception 'wallet change reached the open hold'; end if;
  perform public.elias_attach_reference(h.id, 'PAY-W1', 'otp_sent');
  h := public.elias_settle('PAY-W1', 'paid', 'JP-W1', 3.20, h.id::text, 'wallet-d');
  if h.purchase_id is null or h.needs_refund then raise exception 'paid into the hold wallet not booked: %', row_to_json(h); end if;
  if pg_temp.bags() <> 2 then raise exception 'booking stock wrong: %', pg_temp.bags(); end if;
end $$;

-- Paid into another wallet: recorded, wallet_mismatch, no booking, bag back.
do $$ declare h public.payment_holds; begin
  h := public.elias_hold_bag('e3100000-0000-0000-0000-000000000003', 'e3000000-0000-0000-0000-000000000001');
  if h.provider_account_username <> 'wallet-new' then raise exception 'new hold did not take the new wallet'; end if;
  perform public.elias_attach_reference(h.id, 'PAY-W2', 'otp_sent');
  if pg_temp.bags() <> 1 then raise exception 'hold did not take a bag'; end if;
  h := public.elias_settle('PAY-W2', 'paid', 'JP-W2', 3.20, h.id::text, 'wallet-d');
  if h.status <> 'paid' or not h.needs_refund or h.purchase_id is not null or h.refund_reason <> 'wallet_mismatch' then
    raise exception 'other wallet not flagged: %', row_to_json(h); end if;
  if (select count(*) from public.payments where payment_reference = 'PAY-W2' and purchase_id is null) <> 1 then
    raise exception 'other wallet payment not recorded'; end if;
  if pg_temp.bags() <> 2 then raise exception 'other wallet kept the bag: %', pg_temp.bags(); end if;
end $$;

-- Paid with no wallet named: same.
do $$ declare h public.payment_holds; begin
  h := public.elias_hold_bag('e3100000-0000-0000-0000-000000000004', 'e3000000-0000-0000-0000-000000000001');
  perform public.elias_attach_reference(h.id, 'PAY-W3', 'otp_sent');
  h := public.elias_settle('PAY-W3', 'paid', 'JP-W3', 3.20, h.id::text);
  if h.refund_reason <> 'wallet_mismatch' or h.purchase_id is not null then
    raise exception 'missing wallet not flagged: %', row_to_json(h); end if;
  if pg_temp.bags() <> 2 then raise exception 'missing wallet kept the bag: %', pg_temp.bags(); end if;
end $$;

-- Clearing the wallet stops new sales.
delete from public.store_payment_accounts where store_id = 'e3000000-0000-0000-0000-000000000001';
select pg_temp.must_fail($q$select public.elias_hold_bag('e3100000-0000-0000-0000-000000000003','e3000000-0000-0000-0000-000000000001')$q$, 'bakery has no wallet');

-- The setter (20261209140000): service role only, and the passed caller must be an admin.
do $$ begin
  if has_function_privilege('authenticated', 'public.admin_set_store_wallet(uuid, uuid, text)', 'execute')
     or has_function_privilege('anon', 'public.admin_set_store_wallet(uuid, uuid, text)', 'execute') then
    raise exception 'clients can call admin_set_store_wallet'; end if;
  if not has_function_privilege('service_role', 'public.admin_set_store_wallet(uuid, uuid, text)', 'execute') then
    raise exception 'service_role cannot call admin_set_store_wallet'; end if;
end $$;
select pg_temp.must_fail($q$select public.admin_set_store_wallet('e3100000-0000-0000-0000-000000000002','e3000000-0000-0000-0000-000000000001','w')$q$, 'not authorized');
select pg_temp.must_fail($q$select public.admin_set_store_wallet(null,'e3000000-0000-0000-0000-000000000001','w')$q$, 'not authorized');
insert into public.admins(user_id) values ('e3100000-0000-0000-0000-000000000001');
select pg_temp.must_fail($q$select public.admin_set_store_wallet('e3100000-0000-0000-0000-000000000001','e3000000-0000-0000-0000-0000000000ff','w')$q$, 'store not found');
do $$ declare r public.store_payment_accounts; begin
  r := public.admin_set_store_wallet('e3100000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', '  wallet-x ');
  if r.provider_account_username <> 'wallet-x' or r.verified_by <> 'e3100000-0000-0000-0000-000000000001' then
    raise exception 'set wallet wrong: %', row_to_json(r); end if;
  r := public.admin_set_store_wallet('e3100000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 'wallet-y');
  if (select count(*) from public.store_payment_accounts where store_id = 'e3000000-0000-0000-0000-000000000001') <> 1
     or r.provider_account_username <> 'wallet-y' then raise exception 'update made a second row or kept the old wallet'; end if;
  perform public.admin_set_store_wallet('e3100000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', '');
  if exists (select 1 from public.store_payment_accounts where store_id = 'e3000000-0000-0000-0000-000000000001') then
    raise exception 'blank username did not clear the wallet'; end if;
end $$;
rollback;
