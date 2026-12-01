-- Production removes the two stand-ins that pretended to check something.
--
-- 1. record_wallet_payment(uuid): the client RPC behind the simulated Jawwal
--    Pay screens. It wrote `method = 'jawwal_pay', provider = 'simulated'`
--    rows although no money moved. Until the Jawwal Pay merchant integration
--    exists, payment is cash at pickup only. The real integration will write
--    `provider = 'jawwal_pay'` from the server after the provider confirms the
--    charge, never from a client call. Existing simulated rows stay: the app
--    shows them as cash due, and collect_purchase turns them into the cash row
--    (20261109120000).
--
-- 2. verify_my_wallet(text): marked a buyer 'verified' for the fixed code
--    '1234', which proved nothing about owning the number. Buyers now book
--    while 'pending' (reserve_bag never checked the status). Verification
--    will be a manual admin step; admin_set_verification already exists.

drop function if exists public.record_wallet_payment(uuid);
drop function if exists public.verify_my_wallet(text);
