// Logic of the elias-pay edge function, every outside thing injected so it can
// be tested without Deno, a network or a database. index.ts wires the real ones.
//
// The buyer's app calls three actions with its own session JWT:
//   start   {store_id}  hold a bag (DB), create the Elias payment, SMS goes out
//   confirm {otp}       send the code; on `paid` the booking is created
//   status  {}          re-read the payment (after a timeout or `processing`)
//
// Rules this keeps (AGENTS.md, owner's decisions 2026-12-05):
//  * Charge only the buyer's own account phone, read from profiles here; the
//    app never sends a number or an amount.
//  * The bag is held before the OTP is sent, so with one bag left the second
//    buyer is told "sold out" before any SMS or charge.
//  * The booking exists only after Elias says `paid` (elias_settle).
//  * A hold is released only on a final unpaid status, or when the create was
//    refused outright (no payment exists). A timeout keeps the hold: the next
//    start retries the create with the same Idempotency-Key (the hold id).
//    A hold whose code ran out is abandoned by the database (#105): the
//    sweep before each start and settle, or the buyer's own retry.
//  * Never trust a status the app sends; only what Elias returns.

import { type EliasPayment, type EliasReply, eliasTime, FINAL_UNPAID, walletMobile } from "../_shared/elias.ts";

export interface Hold {
  id: string;
  store_id: string;
  amount: string | number;
  status: "pending" | "paid" | "released" | "abandoned";
  payment_reference: string | null;
  elias_status: string | null;
  purchase_id: string | null;
  needs_refund: boolean;
  refund_reason: string | null;
  /** Bakery wallet and buyer phone copied at hold time (null on holds before 20261209130000). */
  provider_account_username: string | null;
  mobile: string | null;
  /** Code deadline Elias gave when the reference was linked (null if none). */
  expires_at: string | null;
}

export interface Deps {
  /** Supabase user id for the caller's JWT, or null if it is not valid. */
  userId(jwt: string): Promise<string | null>;
  /** The caller's account phone (also their Jawwal Pay wallet). */
  phone(userId: string): Promise<string | null>;
  /** The caller's most recent hold, any status. */
  latestHold(userId: string): Promise<Hold | null>;
  /** Service-role RPC; throws an Error carrying the Postgres message. */
  rpc(name: string, args: Record<string, unknown>): Promise<Hold>;
  /** elias_sweep_abandoned: abandon holds whose code ran out, at every bakery. */
  sweep(): Promise<unknown>;
  elias(
    method: "GET" | "POST",
    path: string,
    body?: Record<string, unknown>,
    idempotencyKey?: string,
  ): Promise<EliasReply>;
  now?: () => number;
}

export interface Reply {
  status: number;
  body: Record<string, unknown>;
}

const KNOWN_STATUS = new Set([
  "created", "otp_sent", "requires_action", "processing", "paid",
  "failed", "expired", "cancelled", "refunded",
]);

// Postgres exception text -> what the app shows.
const DB_ERRORS: [string, number, string][] = [
  ["sold out", 409, "sold_out"],
  ["already reserved a bag today", 409, "already_booked"],
  ["another bakery", 409, "payment_in_progress"],
  ["account disabled", 403, "account_disabled"],
  ["bakery has no wallet", 409, "bakery_not_ready"],
  // Two starts at two bakeries at the same moment: the partial unique index wins.
  ["payment_holds_one_pending_per_day", 409, "payment_in_progress"],
];

function dbError(e: unknown): Reply {
  const msg = e instanceof Error ? e.message : String(e);
  for (const [needle, status, code] of DB_ERRORS) {
    if (msg.includes(needle)) return { status, body: { error: code } };
  }
  return { status: 500, body: { error: "server_error" } };
}

function view(hold: Hold, p: EliasPayment = {}): Reply {
  return {
    status: 200,
    body: {
      hold_id: hold.id,
      booking: hold.status, // pending | paid | released | abandoned
      purchase_id: hold.purchase_id,
      needs_refund: hold.needs_refund,
      refund_reason: hold.refund_reason,
      payment_status: p.status ?? hold.elias_status,
      next_action: p.next_action ?? null,
      otp_attempts_remaining: p.otp_attempts_remaining ?? null,
      expires_at: p.expires_at ?? hold.expires_at ?? null,
      failure_reason: p.failure_reason ?? null,
    },
  };
}

const retryLater: Reply = { status: 503, body: { error: "payment_unconfirmed_retry" } };

/** Own request before the main RPC; a failure is logged and never blocks the payment. */
async function sweep(deps: Deps): Promise<void> {
  try {
    await deps.sweep();
  } catch (e) {
    console.error("elias_sweep_abandoned failed", e instanceof Error ? e.message : e);
  }
}

/** Push an Elias status into the DB (idempotent) and reply with the result. */
async function settle(deps: Deps, hold: Hold, p: EliasPayment): Promise<Reply> {
  if (!hold.payment_reference || !p.status || !KNOWN_STATUS.has(p.status)) return view(hold, p);
  await sweep(deps);
  try {
    const settled = await deps.rpc("elias_settle", {
      p_reference: hold.payment_reference,
      p_status: p.status,
      p_provider_transaction_id: p.provider_transaction_id ?? null,
      p_amount: p.amount != null ? Number(p.amount) : null,
      p_external_reference: p.external_reference ?? null,
      p_provider_account_username: p.provider_account_username ?? null,
      p_otp_attempts_remaining: p.otp_attempts_remaining ?? null,
      p_merchant_commission: p.merchant_commission_amount != null ? Number(p.merchant_commission_amount) : null,
    });
    return view(settled, p);
  } catch (e) {
    return dbError(e);
  }
}

async function refresh(deps: Deps, hold: Hold): Promise<Reply> {
  const r = await deps.elias("GET", `/api/v2/payments/${encodeURIComponent(hold.payment_reference!)}`);
  if (r.http !== 200) return retryLater;
  return settle(deps, hold, r.body);
}

async function start(deps: Deps, userId: string, storeId: unknown): Promise<Reply> {
  if (typeof storeId !== "string" || !/^[0-9a-f-]{36}$/i.test(storeId)) {
    return { status: 400, body: { error: "invalid_store" } };
  }
  const mobile = walletMobile(await deps.phone(userId));
  if (!mobile) return { status: 400, body: { error: "invalid_wallet_number" } };

  await sweep(deps);
  let hold: Hold;
  try {
    hold = await deps.rpc("elias_hold_bag", { p_user_id: userId, p_store_id: storeId });
  } catch (e) {
    return dbError(e);
  }
  if (hold.payment_reference) return refresh(deps, hold);

  // Same body on every retry: Elias matches the Idempotency-Key with the data,
  // so wallet and phone come from the hold's copy, not from today's values.
  const r = await deps.elias("POST", "/api/v2/payments", {
    amount: Number(hold.amount),
    currency: "ILS",
    mobile: hold.mobile ?? mobile,
    provider_account_username: hold.provider_account_username,
    external_reference: hold.id,
    description: "Raghif bread bag",
    provider: "jawwal_pay",
  }, hold.id);

  if ((r.http === 200 || r.http === 201) && r.body.payment_reference) {
    try {
      hold = await deps.rpc("elias_attach_reference", {
        p_hold_id: hold.id,
        p_reference: r.body.payment_reference,
        p_status: r.body.status ?? null,
        p_expires_at: eliasTime(r.body.expires_at),
      });
    } catch (e) {
      return dbError(e);
    }
    if (r.body.status === "paid" || FINAL_UNPAID.has(r.body.status ?? "")) return settle(deps, hold, r.body);
    return view(hold, r.body);
  }

  // No answer, or Elias says try again: a payment may exist, keep the hold.
  const code = r.body.error_code ?? "";
  if (r.http === 0 || r.http >= 500 || r.http === 429 ||
      code === "idempotency_in_progress" || code === "otp_send_attempts_exceeded") {
    return retryLater;
  }

  // Refused outright (401 key/IP, 422 provider_unavailable, limits, validation):
  // no payment was created, so the bag goes back on sale.
  try {
    await deps.rpc("elias_release_unsent", { p_hold_id: hold.id });
  } catch (e) {
    return dbError(e);
  }
  return { status: 502, body: { error: "payment_refused", error_code: code || null } };
}

async function confirm(deps: Deps, userId: string, otp: unknown): Promise<Reply> {
  if (typeof otp !== "string" || !/^[0-9]{4,8}$/.test(otp)) {
    return { status: 400, body: { error: "invalid_otp_format" } };
  }
  const hold = await deps.latestHold(userId);
  if (!hold || hold.status !== "pending" || !hold.payment_reference) {
    return { status: 404, body: { error: "no_open_payment" } };
  }
  // Elias says never to submit a code after its deadline; the app offers a new payment.
  if (hold.expires_at && Date.parse(hold.expires_at) <= (deps.now ?? Date.now)()) {
    return { status: 410, body: { error: "otp_expired" } };
  }
  const ref = encodeURIComponent(hold.payment_reference);
  const r = await deps.elias("POST", `/api/v2/payments/${ref}/confirm`, { otp });
  if (r.http === 200 && r.body.status) return settle(deps, hold, r.body);
  // Rate-limited before the code was checked: the app keeps the code screen and resends it.
  if (r.http === 429) return { status: 429, body: { error: "otp_not_submitted", retry_after: r.retryAfter ?? null } };
  // Too many codes, or not confirmable (processing/closed): the stored status
  // decides. Network failure: same, if Elias is reachable on the re-read.
  return refresh(deps, hold);
}

async function status(deps: Deps, userId: string): Promise<Reply> {
  const hold = await deps.latestHold(userId);
  if (!hold) return { status: 404, body: { error: "no_payment" } };
  // An abandoned hold can still turn paid at Elias: re-read it like a pending one.
  if ((hold.status !== "pending" && hold.status !== "abandoned") || !hold.payment_reference) return view(hold);
  return refresh(deps, hold);
}

export async function handle(
  headers: Headers,
  // deno-lint-ignore no-explicit-any
  body: any,
  deps: Deps,
): Promise<Reply> {
  const jwt = (headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
  const userId = jwt ? await deps.userId(jwt) : null;
  if (!userId) return { status: 401, body: { error: "not_authenticated" } };

  switch (body?.action) {
    case "start":
      return start(deps, userId, body.store_id);
    case "confirm":
      return confirm(deps, userId, body.otp);
    case "status":
      return status(deps, userId);
    default:
      return { status: 400, body: { error: "unknown_action" } };
  }
}
