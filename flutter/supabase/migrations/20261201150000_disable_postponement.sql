-- Postponement is switched off (owner's decision, 2026-12-01). The app no
-- longer offers it; this closes the server path too, so no client can call
-- postpone_purchase directly. The function and its rules stay as they are.
-- To switch it back on: a new migration that runs
--   grant execute on function public.postpone_purchase(uuid) to authenticated;
-- together with an entry point in the app.
revoke execute on function public.postpone_purchase(uuid) from public, anon, authenticated;
