# Agent notes — Raghif

Read this before changing anything. It records how the backend is wired, which
invariants the queue depends on, and what is deliberately still open. The
README covers running the app; `constitution.md`, `spec.md` and `UI_SPEC.md`
cover product intent.

## Layout

- `flutter/` — the app. Screens in `lib/features/<feature>`, Supabase access in
  `lib/data/repositories`, tokens in `lib/core/theme`, DI in `lib/core/di`.
- `flutter/supabase/migrations/` — the only source of truth for schema.
- `flutter/supabase/tests/` — rollback-only SQL suites (`bash tests/run.sh`).
- `docs/superpowers/` — redesign plans and specs.
- The admin panel's frontend is **not** in this repo: it lives in and is
  published (GitHub Pages) from ObaidaAlaff/raghif-admin. Only its backend is
  here (`admin_*` migrations, `flutter/supabase/functions/admin-api`); do not
  re-add a copy of the panel or a Pages workflow.

## The database is the only data source

- The only on-device copy is `OfflineCache` (bakery list, receipts, an owner's
  bakery and queue): a read-only fallback shown when the server cannot be
  reached, cleared on sign-out, never a source of truth. Every screen reads
  Supabase. There is no on-device database and no
  `USE_SUPABASE` switch; do not reintroduce a local database or cache as truth.
- Schema changes go in a new migration under `flutter/supabase/migrations/`.
  Never change live objects without a matching file.
- If you apply a migration out of band (MCP / SQL editor), also insert its repo
  version into `supabase_migrations.schema_migrations`, or `supabase db push`
  will try to re-apply it and fail. Current versions:
  `20261027140000` store_governorates, `20261027141000` notification_inbox,
  `20261027142000` update_my_profile, `20261027143000` postpone_purchase,
  `20261029120000` harden_table_privileges, `20261108120000` drop_national_id,
  `20261108150000` drop_realtime, `20261201120000` delete_my_account,
  `20261201150000` disable_postponement, `20261201155000`
  drop_simulated_payment_and_verification, `20261201160000`
  close_booking_until_jawwal_pay, `20261205120000` elias_payment_holds.
- The hosted Supabase MCP server is scoped to project `mgmerkaokkffsypnkryj` by
  its URL. Do not pass a `project_id` argument; the tool schema has no such
  field.

## RLS and grants

- Every table in `public`: RLS enabled, then explicit
  `revoke ... from anon, authenticated` followed by the minimum grant.
  Supabase's default privileges are wider than this app needs.
- `anon` may read `stores` and nothing else. It has no write privilege on any
  table; keep it that way.
- `profiles` uses column-level grants. `role` and `pin_hash` must never be
  readable by the client.
- `security definer` functions must check `auth.uid()` and scope every write by
  the caller. Newer functions use `set search_path = ''`; the queue RPCs still
  use `public` — convert them to `''` when you touch them.
- Never grant `TRUNCATE`, `REFERENCES` or `TRIGGER` to `anon`/`authenticated`.
  TRUNCATE ignores RLS.

## Queue invariants — do not regress

- "Today" is the server date in `Asia/Hebron`. Every queue RPC rejects any other
  date, including `reserve_bag` and `save_store_allocation`.
- Lock order is always **stores row first, then purchase row**. Keep it in every
  RPC, or the queue deadlocks under load.
- `stores.daily_bag_limit` is standing capacity, not a per-date quota.
  `stores.bags_remaining` is today's stock and is recomputed by
  `save_store_allocation`.
- `unique (user_id, purchase_date)` means one booking per person per day across
  all bakeries. Postponement keeps the same row and identity; it never inserts
  a second reservation or payment.
- Postponement: today only, `waiting`/`notified` only, once
  (`postponement_count` is `0..1`), consumes tomorrow's quota and capacity,
  resets the booking to `waiting`, returns the bag to today's `bags_remaining`,
  and makes the old-date QR stale (`receipt.purchase_date` no longer matches).
- `notification_inbox` rows are written only by the `purchase_inbox_event`
  trigger. Clients may read their own rows and mark them read through the two
  RPCs; they have no insert/update/delete privilege.
- `record_scan` accepts a closed list of outcomes. Adding an outcome means
  changing the function and the Dart enum together.

## Sign-in (read before touching auth-gateway)

- Sign-in is phone number + PIN. The phone is also the Jawwal Pay wallet number and the only uniqueness key; there is no national ID anywhere. `login-pin` goes through `login_attempt(phone, pin)` (service role only): 5 wrong PINs lock the account for 15 minutes (429 `login_locked`). The old `verify_pin_and_get_profile` (no limit) was dropped; never add a sign-in path that skips `login_attempt`.
- Texted codes are Supabase Auth's own phone OTP: the app calls `signInWithOtp` / `verifyOTP` on a separate in-memory client, and Auth makes, stores and checks the code. Auth's Send SMS hook (`functions/send-sms`, `verify_jwt = false`, Standard Webhooks signature) delivers it through TweetSMS (`functions/_shared/tweetsms.ts`, docs at `https://www.tweetsms.ps/new_dashboard/docs.html`).
  - `/auth/v1/otp` is public, so the hook is the only gate nobody can go around: 05[69] numbers only, no number changes, no blocked accounts or administrators, 3 texts a day per phone and 100 a day in all (`sms_send_allowed`). Refusals are HTTP 200 with `{error}`; never answer 429/503 with `retry-after`, Auth would retry and text twice. The hook must answer within 5 seconds.
  - Sign-up: `register` needs the session of a code entered in the last 10 minutes (`auth-gateway/phone_proof.ts`), takes the number from it, and creates the account as `verified`. It must replace the auth user's email and password first: anyone can start a sign-up on someone else's number with their own password.
  - Forgotten PIN: `pin-reset` needs the same proof, sets the PIN and ends every session; the app then uses `login-pin`. Support can still reset a PIN in the admin panel.
  - `auth.users.phone` follows `profiles.phone` through the `profiles_sync_auth_phone` trigger. Change the number in `profiles` only.
  - The app offers no code sign-in, but Auth itself accepts one: whoever receives a number's texts can open its account (the same power as a PIN reset). `otp-request`/`otp-confirm` return 410 so old builds fail closed. Never return or log a code.
  - Auth does not count wrong guesses per code. Protection is 8 digits (the hook refuses any other length), 10 minutes, and Auth's per-IP verify limit. Do not shorten the code.
  - Dashboard (not in the repo): "Allow new users to sign up" on, Phone provider on, phone confirmations on, OTP length 8, OTP expiry 600 s, Send SMS hook on. Do not `supabase config push`; `config.toml` does not hold these.
  - Secrets: `TWEETSMS_API_KEY`, `TWEETSMS_SENDER` (an Active sender name), `SEND_SMS_HOOK_SECRET`. Every send costs a credit: never retry one automatically, and test with a fake fetch.
  - Deploy order: migration, TweetSMS secrets, `send-sms` and `auth-gateway`, the hook (its secret comes from the dashboard, then goes into `SEND_SMS_HOOK_SECRET`), OTP length and expiry, the Phone provider last so `/otp` is never open without the hook, then the app. **Not live yet** (2026-12-26).

## Known open issues — decide explicitly, do not drift into them

- The phone number is support-only: `update_my_profile(name)` takes no phone.
  Because the phone is the login name and the wallet, a number change must stay
  a support action until it is confirmed by an SMS code to the new number.
- `register` answers `phone already registered` (409) and `check-availability`
  tells anyone whether a number has an account. Both are rate-limited in
  `auth-gateway` through `auth_rate_hit` (fixed windows in
  `auth_rate_limits`, keyed by the first `x-forwarded-for` hop). The IP key is spoofable if the edge proxy appends to
  that header; limits are loose because carrier NAT shares addresses.
- Buyer verification is the sign-up code (see Sign-in). Accounts from before it
  stay `verification_status = 'pending'`, and nothing checks the status yet.
  `admin_set_verification` sets it by hand. Do not reintroduce a client-side or
  fixed-code check (`verify_my_wallet`, code `1234`, removed in
  `20261201155000`).
- Booking is closed until the Jawwal Pay API is connected (owner's decision,
  2026-12-01): a receipt exists only for a booking prepaid through Jawwal Pay,
  and there is no cash at pickup. The app's buy button only says booking opens
  with Jawwal Pay; `20261201160000` revokes `reserve_bag` from clients (SQL
  suites re-grant it inside their rollback). The simulated Jawwal Pay screens
  and `record_wallet_payment` were removed in `20261201155000`. When the
  merchant manual arrives: charge the buyer's own account phone only (never a
  typed number), record the payment from the server after the provider
  confirms it, and create the booking only then. The successor is `elias-pay`
  (below). Keep `reserve_bag` revoked forever: it skips payment and ignores
  open holds, so granting it again would oversell. Never show a charge that
  did not happen.
- Jawwal Pay goes through ELIAS PRO API v2 (`https://merchant.elias-pro.com/guide`).
  Backend is live but **booking stays closed** (no checkout UI, no store
  priced for it). Live since 2026-12-08: migration
  `20261205120000_elias_payment_holds` (`db push`) and `elias-pay` v1
  (`--use-api`; Docker bundling stalls). `elias-webhook` deployed 2026-12-05
  (`--no-verify-jwt --use-api`); all five secrets set 2026-12-06. Pieces:
  edge functions `elias-pay` (start / confirm / status) and `elias-webhook`
  (`verify_jwt = false`, HMAC-checked), shared client in
  `functions/_shared/elias.ts`. The app has no checkout UI yet.
  - A bag is held in `payment_holds` before the OTP is sent; a `purchases` row
    is created only by `elias_settle` on `paid`. A pending hold gives its bag
    back on exactly these paths, never on a plain timer: (1) **released** on a
    final unpaid status from Elias (`failed`/`expired`/`cancelled`) or a
    create Elias refused outright; (2) **released** when Elias reports
    `otp_attempts_remaining = 0` and the status is not `paid`/`processing`
    (`20261209160000`); (3) **abandoned** when its code deadline (or creation
    + 10 min) passed more than 5 minutes ago and its stored `elias_status` is
    not `processing` (`20261209170000`): lazily, through
    `elias_sweep_abandoned` (called by `elias-pay` start/settle and
    `elias-webhook` as a separate request, errors logged, never blocking),
    the allocation and admin edit (own bakery), the buyer's own retry (no
    5-minute wait) and account deletion. Elias's record is never changed. A
    late `paid` on a released or abandoned hold is still booked even if that
    oversells by one; a stale stored `processing` status can likewise
    oversell by one (accepted). A `paid` that cannot book is still recorded
    in `payments` (no booking), its hold flagged `needs_refund` with a
    `refund_reason`, and a pending hold's bag goes back on sale (manual refund;
    `20261209120000`). `20261205120000` is live: put every
    further Elias change in a new migration. Deploy order: apply the migration
    first, then redeploy `elias-webhook` and `elias-pay`; new functions pass
    `p_merchant_commission`, which the live `elias_settle` does not accept.
    (Both live since 2026-12-09.)
  - Bakery wallets (`20261209130000`): `store_payment_accounts` (service role
    only) holds each bakery's Elias `provider_account_username`. No wallet, no
    sale (`bakery_not_ready`). Set only through `admin-api` `set-store-wallet`
    (checks `GET /api/v2/merchant` first) and `admin_set_store_wallet`
    (`20261209140000`); never through `admin_update_store`. The hold copies wallet and phone; a `paid` into
    another wallet or naming none is `wallet_mismatch` (refund). Before a real
    bakery sells, confirm in the 1.00 ILS test that Elias's confirm/status reply
    carries `provider_account_username`; if it does not, every paid is flagged.
  - Amount = `elias_charge_amount(bag_price)`: grossed up for a ~6% fee
    (owner's call, fee rate unconfirmed by Elias).
  - Elias allowlists one IP per key and Supabase has no static egress, so calls
    go through a Caddy proxy on a shared VPS: `ELIAS_BASE_URL` =
    `https://43-156-53-131.sslip.io`, header `X-Proxy-Token`. The VPS also
    hosts an unrelated live site; touch only `/etc/caddy/elias-proxy.caddy`.
  - Secrets (dashboard only): `ELIAS_BASE_URL`, `ELIAS_API_KEY`,
    `ELIAS_API_SECRET`, `ELIAS_PROXY_TOKEN`, `ELIAS_WEBHOOK_SECRET`.
  - Never test with a real `POST /payments` casually: it sends an SMS and
    charges a real wallet.
- There is no Realtime. Do not re-add a channel or a polling timer: it costs
  server RAM per connection and mobile data on weak networks. Freshness comes
  from reading on open, pull-to-refresh, own actions, pushes and app resume.
- Postponement is hidden in the app (owner's call, 2026-12-01): nothing links
  to `PostponeBookingScreen`, the terms do not mention it, and migration
  `20261201150000_disable_postponement` revokes `execute` on
  `postpone_purchase` from every client role (applied live 2026-12-01). The
  SQL suites re-grant it inside their own rollback. Do not re-enable it until
  the owner asks.
- Postponement does push: it writes an inbox row (`persist_purchase_notification`)
  and the `notification_inbox_push` trigger sends a push for every inbox insert
  (checked 2026-11-06; this note used to say it did not).
- `purchases.original_purchase_date` is shown on a postponed booking ("تم تأجيله من يوم …").
- Nothing sets `stores.governorate` for future stores, and there is no owner UI
  for it. New bakeries will be invisible in the governorate screen until
  classified.
- Notification title/body copy is hardcoded Arabic inside the trigger (migration `20261105150000_notification_copy`, dates DD/MM/YYYY); changing it needs a migration.
- The inbox fetch is capped at 100 rows; add pagination before it grows past that.
- Account deletion is self-serve: `delete_my_account()` deletes the auth user
  (profile, bookings, inbox, tokens cascade) and keeps `payments` detached
  (`user_id`/`purchase_id` set null) for legal retention. It refuses owners,
  admins and buyers with a `waiting`/`notified` booking today or later
  or a pending payment hold for today; support handles those. Holds survive
  with no buyer; a later `paid` on one is flagged `account_deleted`. Nothing purges detached payments yet.

## Backend hardening (from the old review branch)

Remote branch `chore/backend-hardening-and-spec-rewrite` predates the Stitch
redesign; do not merge it. Its ideas are now in `master`: the PIN lockout
(`login_attempt`), 4-digit PIN checks, RPC-only writes to `stores` and an
idempotent `reserve_bag` (`20261121120000_publish_hardening`). Its spec rewrite
(`ARCHITECTURE.md`, `docs/BACKEND-REVIEW-2026-10.md`) was not carried over.

## CI and builds

- `ci.yml` runs on pull requests: `flutter analyze` + `flutter test`, the
  edge-function Node tests, and the SQL suites (`tests/run.sh`, Docker).
- `release.yml` runs on a push to `master`: builds the release APK and app
  bundle (`.aab`, for Play) with the real Supabase project and replaces the
  rolling `latest` release (now with `dart-symbols.zip`, without which Play
  crash traces are unreadable).
- `play.yml` is **manual only** (`workflow_dispatch`): it takes the AAB from
  the `latest` release, checks it is signed with the production certificate
  fingerprint, and uploads it to a chosen Play track through the
  `PLAY_SERVICE_ACCOUNT_JSON` secret. Never publish by hand if this can do it.
  Signing key facts, the Play first-upload flow and the backup procedure are in
  `docs/release.md` — read it before touching anything signing-related.
- `ios.yml` (manual, `workflow_dispatch`) builds the iOS app on `macos-26`,
  signs it with Apple cloud signing and uploads it to App Store Connect /
  TestFlight. Secrets: `APPLE_TEAM_ID`, `APP_STORE_CONNECT_KEY_ID`,
  `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_P8_BASE64` (an Admin
  API key, base64 of the `.p8`). It refuses to run until
  `lib/firebase_options.dart` has iOS options: add an iOS app with bundle ID
  `com.raghif.raghif` in Firebase, run `flutterfire configure
  --platforms=android,ios`, and upload an APNs key in Firebase → Cloud
  Messaging, or iOS gets no pushes. The app is iPhone-only
  (`TARGETED_DEVICE_FAMILY = 1`) and Arabic-only (`CFBundleLocalizations`).
- `apk.yml` builds both a debug and a release APK and uploads them as one
  artifact; it never touches `latest`.
- `SUPABASE_URL` / `SUPABASE_ANON_KEY` live in repo variables (they ship inside
  the APK, so they are not secrets). The workflows overwrite the dummy `.env`
  from `.env.example`; a build without them fails on purpose.
- Release signing needs `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`,
  `KEY_PASSWORD`. Never let a release build fall back to the debug key.
- Runners raise the Gradle heap to 4 GB: the checked-in 1536 MB is tuned for a
  6 GB laptop and OOMs Jetifier on the Flutter engine jar.
- APKs are `android-arm64` only, so they install on phones but not on x86_64
  emulators.
- There are no golden tests. `test/visual/*` only writes PNGs when
  `STITCH_SCREENSHOT_DIR` is set; it never compares pixels.

## House rules

- Add a `CHANGELOG.md` entry before committing a change.
- Work on a branch, open a PR, let CI go green, then merge to `master`.
- Never commit `.env`, keystores, tokens or service keys.

## Agent skills

### Issue tracker

GitHub Issues on Abdalrahman-py/raghif, through the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default labels (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
