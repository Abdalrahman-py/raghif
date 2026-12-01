-- Booking is closed: no client role may execute reserve_bag.
-- Runs after the suites that re-grant it inside their own rollback.
begin;
reset role;
do $$
begin
  if has_function_privilege('authenticated', 'public.reserve_bag(uuid, date)', 'execute') then
    raise exception 'authenticated can still book';
  end if;
  if has_function_privilege('anon', 'public.reserve_bag(uuid, date)', 'execute') then
    raise exception 'anon can still book';
  end if;
end $$;
rollback;
