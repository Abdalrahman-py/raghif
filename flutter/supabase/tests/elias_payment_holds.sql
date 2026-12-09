-- Jawwal Pay holds (20261205120000_elias_payment_holds): last bag, double
-- `paid`, release on final status only, late `paid`, and client lockout.
-- Run after all migrations; rolls back fixtures.
begin;
reset role;
create function pg_temp.must_fail(stmt text, needle text) returns void language plpgsql as $$
begin execute stmt; raise exception 'unexpected success';
exception when others then
 if sqlerrm = 'unexpected success' or position(needle in sqlerrm) = 0 then raise; end if;
end $$;

-- Clients can touch none of it.
do $$
begin
  if has_table_privilege('authenticated', 'public.payment_holds', 'select')
     or has_table_privilege('anon', 'public.payment_holds', 'select') then
    raise exception 'clients can read payment_holds'; end if;
  if has_function_privilege('authenticated', 'public.elias_hold_bag(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.elias_settle(text, text, text, numeric, text, text, int, numeric)', 'execute')
     or has_function_privilege('anon', 'public.elias_settle(text, text, text, numeric, text, text, int, numeric)', 'execute')
     or has_function_privilege('authenticated', 'public.elias_release_unsent(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.elias_attach_reference(uuid, text, text, timestamptz)', 'execute') then
    raise exception 'clients can call elias_* functions'; end if;
  if public.elias_charge_amount(3.00) <> 3.20 then
    raise exception 'charge for 3.00 is %, want 3.20', public.elias_charge_amount(3.00); end if;
end $$;

insert into auth.users(id) values
 ('e0000000-0000-0000-0000-000000000001'), ('e0000000-0000-0000-0000-000000000002'),
 ('e0000000-0000-0000-0000-000000000003'), ('e0000000-0000-0000-0000-000000000004');
insert into public.profiles(id, phone, pin_hash, name, role) values
 ('e0000000-0000-0000-0000-000000000001', 'el-owner', 'x', 'Owner', 'owner'),
 ('e0000000-0000-0000-0000-000000000002', 'el-one', 'x', 'One', 'buyer'),
 ('e0000000-0000-0000-0000-000000000003', 'el-two', 'x', 'Two', 'buyer'),
 ('e0000000-0000-0000-0000-000000000004', 'el-three', 'x', 'Three', 'buyer');
-- Bakery A has one bag left; Bakery B has plenty.
insert into public.stores(id, name, owner_id, status, is_open, daily_bag_limit, bags_remaining, batch_size, bag_price) values
 ('e1000000-0000-0000-0000-000000000001', 'Bakery A', 'e0000000-0000-0000-0000-000000000001', 'active', true, 1, 1, 1, 3.00),
 ('e1000000-0000-0000-0000-000000000002', 'Bakery B', 'e0000000-0000-0000-0000-000000000001', 'active', true, 5, 5, 1, 3.00);
insert into public.store_payment_accounts(store_id, provider_account_username) values
 ('e1000000-0000-0000-0000-000000000001', 'wallet-a'), ('e1000000-0000-0000-0000-000000000002', 'wallet-b');

-- The edge functions call these as service_role; the assertions below run as
-- the table owner so they can read every table.
do $$ begin
  if not has_function_privilege('service_role', 'public.elias_settle(text, text, text, numeric, text, text, int, numeric)', 'execute')
     or not has_function_privilege('service_role', 'public.elias_hold_bag(uuid, uuid)', 'execute') then
    raise exception 'service_role cannot call elias_* functions'; end if;
end $$;

-- Last bag: the first hold wins, the second buyer is told before any OTP is sent.
do $$ declare h public.payment_holds; again public.payment_holds; begin
  h := public.elias_hold_bag('e0000000-0000-0000-0000-000000000002', 'e1000000-0000-0000-0000-000000000001');
  if h.status <> 'pending' or h.amount <> 3.20 then raise exception 'bad hold: %', row_to_json(h); end if;
  again := public.elias_hold_bag('e0000000-0000-0000-0000-000000000002', 'e1000000-0000-0000-0000-000000000001');
  if again.id <> h.id then raise exception 'retry made a second hold'; end if;
  if (select bags_remaining from public.stores where id = 'e1000000-0000-0000-0000-000000000001') <> 0 then
    raise exception 'hold did not take the bag'; end if;
  perform public.elias_attach_reference(h.id, 'PAY-ONE', 'otp_sent');
end $$;
select pg_temp.must_fail($q$select public.elias_hold_bag('e0000000-0000-0000-0000-000000000003','e1000000-0000-0000-0000-000000000001')$q$, 'sold out');
-- One open payment per person per day, across bakeries.
select pg_temp.must_fail($q$select public.elias_hold_bag('e0000000-0000-0000-0000-000000000002','e1000000-0000-0000-0000-000000000002')$q$, 'another bakery');
-- A hold with a payment can only be released by Elias's final status.
select pg_temp.must_fail($q$select public.elias_release_unsent(id) from public.payment_holds where payment_reference = 'PAY-ONE'$q$, 'payment already created');

-- Non-final statuses keep the bag held, whatever the clock says.
do $$ declare h public.payment_holds; begin
  h := public.elias_settle('PAY-ONE', 'otp_sent');
  h := public.elias_settle('PAY-ONE', 'processing');
  if h.status <> 'pending' then raise exception 'non-final status released the hold'; end if;
  if (select bags_remaining from public.stores where id = 'e1000000-0000-0000-0000-000000000001') <> 0 then
    raise exception 'non-final status gave the bag back'; end if;
end $$;

-- A failed payment gives the bag back; the second buyer can now hold it.
do $$ declare h public.payment_holds; two public.payment_holds; begin
  h := public.elias_settle('PAY-ONE', 'failed');
  if h.status <> 'released' then raise exception 'failed did not release'; end if;
  if (select bags_remaining from public.stores where id = 'e1000000-0000-0000-0000-000000000001') <> 1 then
    raise exception 'released bag not back on sale'; end if;
  two := public.elias_hold_bag('e0000000-0000-0000-0000-000000000003', 'e1000000-0000-0000-0000-000000000001');
  perform public.elias_attach_reference(two.id, 'PAY-TWO', 'otp_sent');
end $$;

-- A paid report whose amount or reference is not the hold's: elias_unbookable_paid.sql.

-- Confirm reply and webhook both report paid: one booking, one payment.
do $$ declare h public.payment_holds; h2 public.payment_holds; begin
  h := public.elias_settle('PAY-TWO', 'paid', 'JP-2', 3.20,
         (select id::text from public.payment_holds where payment_reference = 'PAY-TWO'), 'wallet-a');
  h2 := public.elias_settle('PAY-TWO', 'paid', 'JP-2');
  if h.status <> 'paid' or h.purchase_id is null or h2.purchase_id <> h.purchase_id then
    raise exception 'paid did not book once: % / %', row_to_json(h), row_to_json(h2); end if;
  if (select count(*) from public.purchases where user_id = 'e0000000-0000-0000-0000-000000000003') <> 1 then
    raise exception 'double paid made two bookings'; end if;
  if (select count(*) from public.payments where payment_reference = 'PAY-TWO') <> 1 then
    raise exception 'double paid made two payments'; end if;
  if (select status from public.purchases where id = h.purchase_id) <> 'waiting' then
    raise exception 'booking not waiting'; end if;
  if (select amount from public.payments where payment_reference = 'PAY-TWO') <> 3.20 then
    raise exception 'payment amount wrong'; end if;
  -- A later failure report cannot undo a paid hold.
  h := public.elias_settle('PAY-TWO', 'failed');
  if h.status <> 'paid' then raise exception 'failed after paid changed the hold'; end if;
  if (select bags_remaining from public.stores where id = 'e1000000-0000-0000-0000-000000000001') <> 0 then
    raise exception 'stock wrong after paid'; end if;
end $$;

-- A late paid for the released first hold is honoured, overselling by one.
do $$ declare h public.payment_holds; begin
  h := public.elias_settle('PAY-ONE', 'paid', 'JP-1', p_provider_account_username => 'wallet-a');
  if h.status <> 'paid' or h.purchase_id is null or h.needs_refund then
    raise exception 'late paid not booked: %', row_to_json(h); end if;
  if (select count(*) from public.purchases where store_id = 'e1000000-0000-0000-0000-000000000001') <> 2 then
    raise exception 'late paid should oversell by one'; end if;
  if (select bags_remaining from public.stores where id = 'e1000000-0000-0000-0000-000000000001') <> 0 then
    raise exception 'stock went negative or up'; end if;
end $$;

-- Already booked that day (by the late paid above), then another payment is
-- paid: the money is recorded and flagged for a manual refund, no second booking.
do $$ declare h public.payment_holds; begin
  insert into public.payment_holds (user_id, store_id, hold_date, amount, payment_reference, provider_account_username)
  values ('e0000000-0000-0000-0000-000000000002', 'e1000000-0000-0000-0000-000000000002',
          (now() at time zone 'Asia/Hebron')::date, 3.20, 'PAY-DUP', 'wallet-b');
  h := public.elias_settle('PAY-DUP', 'paid', p_provider_account_username => 'wallet-b');
  if not h.needs_refund or h.purchase_id is not null or h.refund_reason <> 'already_booked' then
    raise exception 'dup paid not flagged: %', row_to_json(h); end if;
  if (select purchase_id from public.payments where payment_reference = 'PAY-DUP') is not null then
    raise exception 'dup payment linked to a booking'; end if;
end $$;

-- A create that Elias refused outright releases without a reference.
do $$ declare h public.payment_holds; begin
  h := public.elias_hold_bag('e0000000-0000-0000-0000-000000000004', 'e1000000-0000-0000-0000-000000000002');
  h := public.elias_release_unsent(h.id);
  if h.status <> 'released' then raise exception 'unsent hold not released'; end if;
  if (select bags_remaining from public.stores where id = 'e1000000-0000-0000-0000-000000000002') <> 5 then
    raise exception 'unsent release lost a bag'; end if;
  -- Holds again, so the owner's allocation below has an open hold to count.
  h := public.elias_hold_bag('e0000000-0000-0000-0000-000000000004', 'e1000000-0000-0000-0000-000000000002');
end $$;

-- Saving the owner's allocation counts open holds, so held bags stay held.
reset role;
select set_config('request.jwt.claim.sub', 'e0000000-0000-0000-0000-000000000001', true);
set local role authenticated;
select public.save_store_allocation('e1000000-0000-0000-0000-000000000002', 5, 1, (now() at time zone 'Asia/Hebron')::date);
reset role;
do $$ begin
  -- Bakery B: one open hold (buyer three); the dup payment made no booking.
  if (select bags_remaining from public.stores where id = 'e1000000-0000-0000-0000-000000000002') <> 4 then
    raise exception 'allocation ignored open holds: %',
      (select bags_remaining from public.stores where id = 'e1000000-0000-0000-0000-000000000002'); end if;
end $$;

-- The admin bakery edit counts open holds the same way.
insert into public.admins(user_id) values ('e0000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub', 'e0000000-0000-0000-0000-000000000001', true);
set local role authenticated;
select public.admin_update_store('e1000000-0000-0000-0000-000000000002', p_daily_bag_limit => 5);
reset role;
do $$ begin
  if (select bags_remaining from public.stores where id = 'e1000000-0000-0000-0000-000000000002') <> 4 then
    raise exception 'admin edit ignored open holds'; end if;
end $$;

-- No deleting an account while its payment is open (the hold would vanish).
select set_config('request.jwt.claim.sub', 'e0000000-0000-0000-0000-000000000004', true);
set local role authenticated;
select pg_temp.must_fail($q$select public.delete_my_account()$q$, 'active booking');
reset role;
rollback;
