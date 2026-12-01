-- Postponement is off: no client role may execute postpone_purchase.
-- Runs after the suites that re-grant it inside their own rollback.
begin;
reset role;
do $$
begin
  if has_function_privilege('authenticated', 'public.postpone_purchase(uuid)', 'execute') then
    raise exception 'authenticated can still postpone';
  end if;
  if has_function_privilege('anon', 'public.postpone_purchase(uuid)', 'execute') then
    raise exception 'anon can still postpone';
  end if;
end $$;
rollback;
