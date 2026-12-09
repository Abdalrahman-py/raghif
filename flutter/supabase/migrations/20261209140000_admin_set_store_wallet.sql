-- An admin links a bakery's Jawwal Pay wallet (#101).
--
-- Only admin-api calls this (service role), after it has checked with Elias
-- (GET /api/v2/merchant) that the wallet is listed for jawwal_pay, active and
-- can accept payments. So clients get no privilege, and the function checks
-- the caller id admin-api passes is an admin too. admin_update_store never
-- takes a wallet. A null or blank username removes the wallet: the bakery
-- stops selling. Two bakeries may share one wallet. Open holds keep their own
-- copy, so a change here never redirects a payment already started.

create function public.admin_set_store_wallet(p_admin uuid, p_store uuid, p_username text)
returns public.store_payment_accounts
language plpgsql security definer
set search_path = ''
as $$
declare v_row public.store_payment_accounts;
begin
  if p_admin is null or not exists (select 1 from public.admins where user_id = p_admin) then
    raise exception 'not authorized';
  end if;
  if not exists (select 1 from public.stores where id = p_store) then
    raise exception 'store not found';
  end if;
  if nullif(btrim(p_username), '') is null then
    delete from public.store_payment_accounts where store_id = p_store;
    return null;
  end if;
  insert into public.store_payment_accounts (store_id, provider_account_username, verified_at, verified_by)
  values (p_store, btrim(p_username), now(), p_admin)
  on conflict (store_id) do update
    set provider_account_username = excluded.provider_account_username,
        verified_at = excluded.verified_at, verified_by = excluded.verified_by
  returning * into v_row;
  return v_row;
end;
$$;

revoke execute on function public.admin_set_store_wallet(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.admin_set_store_wallet(uuid, uuid, text) to service_role;
