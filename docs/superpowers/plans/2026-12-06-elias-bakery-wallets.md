# Elias per-bakery wallets and hold lifecycle: implementation plan

Status: agreed in a grilling session on 2026-12-06. Tracked as #99 (tickets
#100–#106). #100 done in `20261209120000_elias_record_unbookable_paid`.
`20261205120000` went live on 2026-12-08 (PR #107), so every step below goes
in a **new** migration, never an edit of `20261205120000`. Booking stays closed.
Vocabulary: see `GLOSSARY.md` (Hold, Booking, Released hold, Abandoned hold,
Bakery wallet, Needs refund).

## Decisions

1. Every bakery has one bakery wallet (Elias `provider_account_username`).
   `elias-pay` always sends it on create. A bakery without one cannot sell:
   start refuses before any bag is held.
2. The wallet is stored in a new table `store_payment_accounts`, readable only
   by the service role (`anon` can read every column of `stores`).
3. Only `admin-api` sets a wallet, through a service-role-only RPC, after
   `is_admin` and `GET /api/v2/merchant` show the account exists for
   `jawwal_pay`, is `active` and `can_accept_payments`, and the `jawwal_pay`
   provider `can_accept_payments`. `admin_update_store` never takes it. An
   admin may clear a wallet (the bakery stops selling). Two bakeries may share
   one wallet.
4. Each hold keeps a copy of the wallet name and of the buyer's phone.
   Create and its retries send the copy. A `paid` is checked against the copy;
   a missing `provider_account_username` in the reply is a mismatch.
5. A `paid` that cannot become a booking records the payment with no booking,
   moves the hold out of `pending`, sets `needs_refund` with `refund_reason`
   (`amount_mismatch`, `wallet_mismatch`, `already_booked`,
   `account_deleted`, `day_passed`), and puts the bag back on sale.
   `day_passed`: a `paid` on a hold from an earlier day never books (the day
   is over) and touches no stock; the payment is recorded for refund. This replaces today's
   rollback on amount mismatch and fixes the `already_booked` stock leak.
6. Abandoned hold: a `pending` hold whose code deadline passed more than
   5 minutes ago stops counting (new hold status `abandoned`). Set lazily, no
   timer. Never while `elias_status = 'processing'`. Elias's record is never
   changed. A late `paid` on it books like a late `paid` on a released hold
   (may oversell by one). Known limit, accepted: the `processing` guard reads
   our stored `elias_status`, which can be out of date, so a hold Elias
   moved to `processing` without telling us can be abandoned and a late
   `paid` then oversells by one. Written in the migration header so nobody
   "fixes" it.
7. The buyer's own retry abandons their own hold as soon as its code deadline
   has passed (no 5-minute wait).
8. Lazy cleanup of abandoned holds runs on: every payment start and every
   settle from Elias (all bakeries, as its own call before the main RPC), the
   owner's allocation save and the admin bakery edit (that bakery only).
   Holds from earlier days are abandoned too; only today's give stock back.
9. No `expires_at` from Elias: use hold creation time plus 10 minutes.
10. Release a hold when Elias shows `otp_attempts_remaining = 0` and the
    status is not `paid`/`processing`. This goes beyond the guide (Elias keeps
    `otp_sent` until one more confirm turns it `failed`); we send no extra
    confirm. A late `paid` still books.
11. `elias-pay` refuses an OTP locally once `expires_at` has passed
    (`otp_expired`); the app then offers a new payment (new hold, new
    Idempotency-Key).
12. A 429 on confirm returns `otp_not_submitted` with `retry_after`; the app
    keeps the code screen and resends the same code.
13. No extra whole-cent check (Q14 dropped, pending owner's confirmation):
    the amount always comes from a `numeric(8,2)` column filled by
    `elias_charge_amount`, which rounds up to cents, so neither a DB check
    nor an `elias-pay` check could ever fail.
14. Commission stays a fixed 0.06 for every bakery; each `payments` row keeps
    Elias's `merchant_commission_amount` for audit.
15. Account deletion: `payment_holds.user_id` becomes `on delete set null`;
    a `paid` on a hold with no user records the payment, `needs_refund`,
    reason `account_deleted`. Deletion is blocked only by today's `pending`
    holds (including `processing`). Older stuck holds go to support.
16. `20261205120000` is live (2026-12-08), so each ticket adds its own new
    migration. New `elias_settle` parameters all have defaults; the deployed
    `elias-webhook` is redeployed in the same release as the migration.

## Steps, in order

### 1. Migrations: new files after `20261205120000_elias_payment_holds.sql` (live; do not edit)

- `payment_holds`:
  - `user_id` nullable, `on delete set null`;
  - `status` check adds `abandoned`;
  - new columns `provider_account_username text not null`,
    `mobile text not null`, `expires_at timestamptz`,
    `refund_reason text` (check: the four reasons, or null);
  - partial indexes unchanged (they key on `status = 'pending'`).
- `payments`: add `merchant_commission_amount numeric(8,2)`.
- New table `store_payment_accounts (store_id pk references stores,
  provider_account_username text not null, verified_at timestamptz not null,
  verified_by uuid not null)`: RLS on, `revoke all` from
  public/anon/authenticated, `select` to service_role only.
- New `admin_set_store_wallet(p_admin uuid, p_store uuid, p_username text)`:
  service_role only, also checks `is_admin(p_admin)` itself; null username
  deletes the row.
- Lock order (AGENTS.md: stores row first, then purchase/hold row). Each
  transaction locks one store, or several only in store id order, then holds.
  So the cross-bakery sweep is never called inside another RPC.
- New `elias_sweep_abandoned(p_store_id uuid default null)`: service-role RPC.
  `pending` holds (any date up to today) with
  `coalesce(expires_at, created_at + 10 min) + 5 min < now()` and
  `elias_status is distinct from 'processing'`: lock their stores in id
  order with `for update skip locked` (a busy bakery is swept next time),
  then the holds; check the condition again under the hold lock (a hold can
  turn `paid`/`processing`/`released` in between); set `abandoned`; for today's holds give the bag back
  with the same `least(...)` formula as release. Null store = all bakeries.
  `elias-pay` (start) and `elias-webhook`/`elias-pay` (settle) call it as a
  separate request before the main RPC. If the sweep fails, log it and
  continue: it never blocks a start or a settle.
- `elias_hold_bag`: abandon the caller's own `pending` hold if its deadline
  passed (no +5 min) and `elias_status` is not `processing`; if that hold is
  at another bakery, lock both stores in id order first. Refuse a bakery with
  no wallet (`bakery has no wallet`); copy wallet name and the profile phone
  onto the new hold.
- `elias_attach_reference`: add `p_expires_at timestamptz default null`.
- `refund_reason` check lists five reasons, including `day_passed`.
- `elias_settle`: add `p_provider_account_username`, `p_otp_attempts_remaining`,
  `p_merchant_commission` (all `default null`).
  - `paid` on a hold whose `hold_date` is not today: record the payment,
    `day_passed`, no booking, no stock change.
  - `paid`: no user, amount mismatch, external-reference mismatch or wallet
    mismatch (including null) record the payment with no booking and the
    matching `refund_reason`; unique violation gives `already_booked`. Bag
    back on sale whenever a `pending` hold ends paid without a booking. A
    `released`/`abandoned` hold that books takes a bag again.
  - `otp_attempts_remaining = 0` with a non-`paid`/`processing` status
    releases a `pending` hold.
  - Final unpaid status on an `abandoned` hold: record `elias_status` only
    (its bag is already back).
- `save_store_allocation`, `admin_update_store`: sweep that bakery only,
  under the store lock they already take.
- `delete_my_account`: abandon the caller's own eligible holds (stores locked
  in id order), then block only on today's remaining `pending` holds.
- `payment_holds.refunded_at timestamptz`. New `admin_list_needs_refund()`
  (`is_admin`, read-only, rows with `needs_refund` and `refunded_at is null`)
  and `admin_mark_refunded(p_hold uuid)` (`is_admin`, sets `refunded_at`)
  for the panel (added after review; not asked in the grilling).
- Header comment and grants updated (decision 10 written down there).

### 2. SQL suite: `flutter/supabase/tests/elias_payment_holds.sql`

Add cases: bakery with no wallet refused before a hold; wallet table and setter
closed to clients; hold copies wallet and phone; wallet mismatch and null
wallet record a payment with `wallet_mismatch` and return the bag; amount
mismatch now records (replaces the two `must_fail` cases); `already_booked`
returns the bag; attempts = 0 releases; abandoned after deadline + 5 min
returns the bag, not while `processing`, not before; own retry after deadline
gets a new hold; null `expires_at` uses created + 10 min; late `paid` on an
abandoned hold books; own retry while `processing` keeps the old hold and
refuses; a hold from an earlier day is abandoned without touching today's
stock; late `paid` on an earlier day's hold records `day_passed` and leaves
today's stock alone; `admin_mark_refunded` hides the row from the list and
is closed to non-admins; sweep re-checks under lock (hold turned `paid`
between select and lock is not abandoned); deleted account then `paid` records `account_deleted`;
deletion allowed with an abandoned hold or an earlier day's `pending` hold,
refused with today's `pending` one.

### 3. Shared client: `flutter/supabase/functions/_shared/elias.ts` (+ `elias.test.ts`)

- `EliasPayment` gains `provider_account_username`,
  `merchant_commission_amount`.
- `EliasReply` gains `retryAfter` (from the `retry-after` header).
- New `walletReady(merchantReply, username)` for the admin check, with tests.

### 4. `elias-pay`: `core.ts`, `index.ts`, `core.test.ts`

- Create body sends `provider_account_username` from the hold.
- `Hold` type and the `view()` comment include `abandoned`.
- `status` also re-reads Elias for an `abandoned` hold with a
  `payment_reference` (a late `paid` can still book it).
- Start and settle call the sweep RPC first, as a separate request; a sweep
  error is logged and the main RPC still runs.
- Attach passes `expires_at`; settle passes wallet, attempts left, commission.
- Confirm refuses after `expires_at` (`otp_expired`); 429 gives
  `otp_not_submitted` + `retry_after`.
- DB error map: `bakery has no wallet` gives 409 `bakery_not_ready`; drop
  `payment_mismatch`.
- Reply adds `refund_reason`.
- Tests for each of the above, including a sweep error that still lets the
  payment through and `status` on an abandoned hold.

### 5. `elias-webhook`: `core.ts`, `index.ts`, `core.test.ts`

Call the sweep (errors logged, never block), then settle with the three new fields. `attach` also passes
`expires_at` from Elias's GET reply (else a webhook-attached hold falls back
to created + 10 min). Tests for both.

### 6. `admin-api`: `core.ts`, `index.ts`, `core.test.ts`

- New action `set-store-wallet {storeId, username}` (empty username clears).
  After `is_admin`: `GET /api/v2/merchant`, `walletReady`, then
  `admin_set_store_wallet` with the caller's id. Elias unreachable or
  account not ready: clear 4xx/503 error, nothing saved.
- `Deps` gains `elias` and the caller's user id; `index.ts` wires the four
  Elias secrets (already set project-wide).
- Tests: not admin, account missing, inactive, cannot accept, provider down,
  Elias unreachable, success, clear.

### 7. Docs

`AGENTS.md` Elias section (wallet table, abandoned holds, decision 10, the
redeploy rule), `CHANGELOG.md` entry, `GLOSSARY.md` (done).

## Out of scope (where it plugs in)

- Bag credit instead of refund: reads `payment_holds` where `needs_refund`,
  keyed by `refund_reason`. Own design later.
- Flutter checkout UI: consumes the `elias-pay` reply (`booking`,
  `payment_status`, `next_action`, `expires_at`, `otp_attempts_remaining`,
  `needs_refund`, `refund_reason`, errors `otp_expired`, `otp_not_submitted`,
  `bakery_not_ready`).
- Admin panel (ObaidaAlaff/raghif-admin): wallet field calling
  `set-store-wallet`, needs-refund list calling `admin_list_needs_refund`.

## Deploy order (owner's go only)

Migration plus `elias-webhook` redeploy together, then `elias-pay`, then
`admin-api`. Then the 1.00 ILS live test into the test wallet. In that test,
confirm the status reply (`GET /payments/{ref}`) carries
`provider_account_username` and `merchant_commission_amount` (the guide says
status uses the same fields as create/confirm and lists the commission
fields; not yet seen live), before any real bakery sells. The merchant
reply's per-account `status` / `can_accept_payments` is already confirmed
live (dashboard, 2026-12-06).

## Launch checklist (not code)

Where the money lands (ask Hasan; check after the 1.00 ILS test); Elias links
each real bakery wallet (never the test wallet for buyers); raise daily limits
(50 payments / 100.00 ILS today); rotate the API secret; merchant legal name;
VPS auto-renew before 2027-06-07; confirm 056 numbers can hold Jawwal Pay.
