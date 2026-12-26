-- Phone codes come from Supabase Auth (signInWithOtp / verifyOtp). Two things
-- are needed here:
--
-- 1. auth.users.phone follows profiles.phone, so Auth can find an account by
--    its number. profiles stays the source of truth: when support changes a
--    number there, the old number can no longer receive a code for the account.
-- 2. sms_send_allowed: asked by the send-sms hook before every text. It is the
--    one gate no caller can go around, because /auth/v1/otp is public.
--
-- Rollback: drop the trigger and both functions.

create function public.sync_auth_phone()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  -- Auth stores international digits without "+": 0599123456 -> 970599123456.
  v_phone text := case when new.phone ~ '^05[69][0-9]{7}$'
                       then '970' || substr(new.phone, 2) end;
begin
  -- Someone who asked for a code but never finished signing up may hold it.
  update auth.users set phone = null, phone_confirmed_at = null
   where phone = v_phone and id <> new.id;
  update auth.users
     set phone = v_phone,
         phone_confirmed_at = case when v_phone is not null then now() end
   where id = new.id and phone is distinct from v_phone;
  return new;
end;
$$;
revoke all on function public.sync_auth_phone() from public, anon, authenticated;

create trigger profiles_sync_auth_phone
  after insert or update of phone on public.profiles
  for each row execute function public.sync_auth_phone();

-- Existing accounts.
update public.profiles set phone = phone;

-- 'ok', 'rate_limited', or why this account gets no code. 3 texts a day per
-- phone (the first and two resends) and 100 a day in all. Auth itself adds the
-- 60 seconds between texts.
create function public.sms_send_allowed(p_user uuid, p_phone text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_block text := public.account_login_block(p_user);
begin
  -- A code signs in, so whoever may not sign in gets none.
  if v_block is not null then return v_block; end if;
  -- An administrator signs in with email and password.
  if exists (select 1 from public.admins where user_id = p_user) then
    return 'account_disabled';
  end if;
  if not public.auth_rate_hit('sms:phone:' || p_phone, 3, 86400)
     or not public.auth_rate_hit('sms:all', 100, 86400) then
    return 'rate_limited';
  end if;
  return 'ok';
end;
$$;
revoke all on function public.sms_send_allowed(uuid, text) from public, anon, authenticated;
grant execute on function public.sms_send_allowed(uuid, text) to service_role;
