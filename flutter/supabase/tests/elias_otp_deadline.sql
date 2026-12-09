-- Code deadline and attempts at checkout (#104). Rolls back fixtures.
begin;
reset role;
create function pg_temp.bags() returns int language sql as
 $$ select bags_remaining from public.stores where id = 'e4000000-0000-0000-0000-000000000001' $$;

do $$ begin
  if has_function_privilege('authenticated', 'public.elias_attach_reference(uuid, text, text, timestamptz)', 'execute')
     or has_function_privilege('anon', 'public.elias_attach_reference(uuid, text, text, timestamptz)', 'execute') then
    raise exception 'clients can call elias_attach_reference'; end if;
  if not has_function_privilege('service_role', 'public.elias_attach_reference(uuid, text, text, timestamptz)', 'execute') then
    raise exception 'service_role cannot call elias_attach_reference'; end if;
end $$;

insert into auth.users(id) values
 ('e4100000-0000-0000-0000-000000000001'), ('e4100000-0000-0000-0000-000000000002'),
 ('e4100000-0000-0000-0000-000000000003'), ('e4100000-0000-0000-0000-000000000004');
insert into public.profiles(id, phone, pin_hash, name, role) values
 ('e4100000-0000-0000-0000-000000000001', 'od-owner', 'x', 'Owner', 'owner'),
 ('e4100000-0000-0000-0000-000000000002', 'od-one', 'x', 'One', 'buyer'),
 ('e4100000-0000-0000-0000-000000000003', 'od-two', 'x', 'Two', 'buyer'),
 ('e4100000-0000-0000-0000-000000000004', 'od-three', 'x', 'Three', 'buyer');
insert into public.stores(id, name, owner_id, status, is_open, daily_bag_limit, bags_remaining, batch_size, bag_price) values
 ('e4000000-0000-0000-0000-000000000001', 'Bakery D', 'e4100000-0000-0000-0000-000000000001', 'active', true, 3, 3, 1, 3.00);
insert into public.store_payment_accounts(store_id, provider_account_username) values
 ('e4000000-0000-0000-0000-000000000001', 'wallet-d');

-- Linking a reference stores the deadline; a later link without one (the
-- deployed webhook, a status re-read) keeps it.
do $$ declare h public.payment_holds; begin
  h := public.elias_hold_bag('e4100000-0000-0000-0000-000000000002', 'e4000000-0000-0000-0000-000000000001');
  h := public.elias_attach_reference(h.id, 'PAY-D1', 'otp_sent', '2026-12-09T10:05:00Z');
  if h.expires_at is distinct from '2026-12-09T10:05:00Z'::timestamptz then
    raise exception 'deadline not stored: %', row_to_json(h); end if;
  h := public.elias_attach_reference(h.id, 'PAY-D1', 'otp_sent');
  if h.expires_at is distinct from '2026-12-09T10:05:00Z'::timestamptz then
    raise exception 'relink wiped the deadline: %', row_to_json(h); end if;
end $$;

-- Attempts left, or zero attempts while processing: the hold stays.
do $$ declare h public.payment_holds; begin
  h := public.elias_settle('PAY-D1', 'otp_sent', p_otp_attempts_remaining => 1);
  if h.status <> 'pending' then raise exception 'one attempt left released: %', row_to_json(h); end if;
  h := public.elias_settle('PAY-D1', 'processing', p_otp_attempts_remaining => 0);
  if h.status <> 'pending' or h.elias_status <> 'processing' then
    raise exception 'processing with zero attempts released: %', row_to_json(h); end if;
  if pg_temp.bags() <> 2 then raise exception 'stock moved: %', pg_temp.bags(); end if;
end $$;

-- Zero attempts and not paid/processing: released, bag back. A later paid
-- still books (and takes a bag again).
do $$ declare h public.payment_holds; begin
  h := public.elias_settle('PAY-D1', 'otp_sent', p_otp_attempts_remaining => 0);
  if h.status <> 'released' or h.elias_status <> 'otp_sent' then
    raise exception 'zero attempts did not release: %', row_to_json(h); end if;
  if pg_temp.bags() <> 3 then raise exception 'zero attempts kept the bag: %', pg_temp.bags(); end if;
  h := public.elias_settle('PAY-D1', 'otp_sent', p_otp_attempts_remaining => 0);
  if pg_temp.bags() <> 3 then raise exception 'second zero-attempts report gave a bag twice: %', pg_temp.bags(); end if;
  h := public.elias_settle('PAY-D1', 'paid', 'JP-D1', 3.20, h.id::text, 'wallet-d');
  if h.status <> 'paid' or h.purchase_id is null or h.needs_refund then
    raise exception 'late paid after zero attempts did not book: %', row_to_json(h); end if;
  if pg_temp.bags() <> 2 then raise exception 'late paid stock wrong: %', pg_temp.bags(); end if;
end $$;

-- Zero attempts on a paid report: books normally.
do $$ declare h public.payment_holds; begin
  h := public.elias_hold_bag('e4100000-0000-0000-0000-000000000003', 'e4000000-0000-0000-0000-000000000001');
  perform public.elias_attach_reference(h.id, 'PAY-D2', 'otp_sent');
  h := public.elias_settle('PAY-D2', 'paid', 'JP-D2', 3.20, h.id::text, 'wallet-d', 0);
  if h.status <> 'paid' or h.purchase_id is null then
    raise exception 'paid with zero attempts did not book: %', row_to_json(h); end if;
  if pg_temp.bags() <> 1 then raise exception 'paid stock wrong: %', pg_temp.bags(); end if;
end $$;
rollback;
