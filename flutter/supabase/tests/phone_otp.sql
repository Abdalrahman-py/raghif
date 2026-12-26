-- Rollback-only checks for 20261226120000_supabase_phone_otp.
begin;

create function pg_temp.ok(ok boolean, msg text) returns void
  language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'check failed: %', msg; end if;
end $$;
create function pg_temp.auth_phone(n int) returns text language sql as
  $$ select phone from auth.users where id = ('d0000000-0000-0000-0000-00000000000' || n)::uuid $$;

-- 4 asked for a code on the number 1 later registers, and never finished.
insert into auth.users (id, phone) values
  ('d0000000-0000-0000-0000-000000000001', null),
  ('d0000000-0000-0000-0000-000000000002', null),
  ('d0000000-0000-0000-0000-000000000003', null),
  ('d0000000-0000-0000-0000-000000000004', '970598000001');
insert into public.profiles (id, phone, pin_hash, name, role, account_status) values
  ('d0000000-0000-0000-0000-000000000001', '0598000001', extensions.crypt('5921', extensions.gen_salt('bf', 4)), 'a', 'buyer', 'active'),
  ('d0000000-0000-0000-0000-000000000002', '0598000002', 'x', 'b', 'buyer', 'disabled'),
  ('d0000000-0000-0000-0000-000000000003', 'odd-phone', 'x', 'c', 'buyer', 'active');
insert into public.admins (user_id) values ('d0000000-0000-0000-0000-000000000003');

do $$
begin
  perform pg_temp.ok(pg_temp.auth_phone(1) = '970598000001', 'sign-up sets the auth phone');
  perform pg_temp.ok((select phone_confirmed_at is not null from auth.users
    where id = 'd0000000-0000-0000-0000-000000000001'), 'and confirms it');
  perform pg_temp.ok(pg_temp.auth_phone(4) is null, 'an unfinished sign-up loses the number');
  perform pg_temp.ok(pg_temp.auth_phone(3) is null, 'an unusable number is not copied');

  update public.profiles set phone = '0598000009' where id = 'd0000000-0000-0000-0000-000000000001';
  perform pg_temp.ok(pg_temp.auth_phone(1) = '970598000009', 'a changed number moves');
  perform pg_temp.ok(not exists (select 1 from auth.users where phone = '970598000001'), 'the old number is free');
end $$;

do $$
declare a uuid := 'd0000000-0000-0000-0000-000000000001';
begin
  perform pg_temp.ok(public.sms_send_allowed('d0000000-0000-0000-0000-000000000002', '0598000002') = 'account_disabled', 'disabled');
  perform pg_temp.ok(public.sms_send_allowed('d0000000-0000-0000-0000-000000000003', '0598000003') = 'account_disabled', 'administrator');
  -- Locked by wrong PINs is exactly who needs a reset.
  for i in 1..5 loop perform public.login_attempt('0598000009', '0000'); end loop;
  for i in 1..3 loop
    perform pg_temp.ok(public.sms_send_allowed(a, '0598000009') = 'ok', 'text ' || i);
  end loop;
  perform pg_temp.ok(public.sms_send_allowed(a, '0598000009') = 'rate_limited', 'fourth refused');
  -- someone signing up has no profile yet
  perform pg_temp.ok(public.sms_send_allowed('d0000000-0000-0000-0000-000000000004', '0598000004') = 'ok', 'new number');
  update public.auth_rate_limits set hits = 100 where bucket = 'sms:all';
  perform pg_temp.ok(public.sms_send_allowed('d0000000-0000-0000-0000-000000000004', '0598000004') = 'rate_limited', 'daily total');
end $$;

do $$
declare r text;
begin
  foreach r in array array['anon', 'authenticated'] loop
    perform pg_temp.ok(not has_function_privilege(r, 'public.sms_send_allowed(uuid,text)', 'execute'), r || ' allowed');
    perform pg_temp.ok(not has_function_privilege(r, 'public.sync_auth_phone()', 'execute'), r || ' sync');
  end loop;
end $$;

rollback;
