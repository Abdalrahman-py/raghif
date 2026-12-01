-- Booking is closed until the Jawwal Pay API is connected (owner's decision,
-- 2026-12-01). A receipt must only exist for a booking prepaid through Jawwal
-- Pay, and there is no cash at pickup, so no client may reserve a bag yet.
-- The app no longer calls reserve_bag; this closes the server path too, the
-- same way 20261201150000 switched postponement off. The function and its
-- rules stay as they are.
-- To open booking again: a new migration that runs
--   grant execute on function public.reserve_bag(uuid, date) to authenticated;
-- together with the paid booking flow in the app.
revoke execute on function public.reserve_bag(uuid, date) from public, anon, authenticated;
