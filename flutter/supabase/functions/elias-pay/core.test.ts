// Run:  node --experimental-strip-types --test "supabase/functions/**/*.test.ts"
// No network, no Supabase: the database and Elias are recording fakes.
import test from "node:test";
import assert from "node:assert/strict";
import { type Deps, handle, type Hold } from "./core.ts";
import type { EliasReply } from "../_shared/elias.ts";

const USER = "33333333-3333-3333-3333-333333333333";
const STORE = "22222222-2222-2222-2222-222222222222";
const NOW = Date.parse("2026-12-09T10:00:00Z");
const auth = new Headers({ authorization: "Bearer good-jwt" });

function hold(over: Partial<Hold> = {}): Hold {
  return {
    id: "h-1", store_id: STORE, amount: "3.20", status: "pending", payment_reference: null,
    elias_status: null, purchase_id: null, needs_refund: false, refund_reason: null,
    provider_account_username: "wallet-a", mobile: "0591234567", expires_at: null, ...over,
  };
}

type EliasCall = { method: string; path: string; body?: Record<string, unknown>; key?: string };

function harness(opts: {
  phone?: string | null;
  holdResult?: Hold | Error;
  latest?: Hold | null;
  elias?: (c: EliasCall) => EliasReply;
  failSweep?: boolean;
} = {}) {
  const rpcs: { name: string; args: Record<string, unknown> }[] = [];
  /** For each sweep, the RPCs already made when it ran. */
  const sweeps: string[][] = [];
  const calls: EliasCall[] = [];
  let current = opts.holdResult instanceof Error ? hold() : opts.holdResult ?? hold();
  const deps: Deps = {
    userId: async (jwt) => (jwt === "good-jwt" ? USER : null),
    phone: async () => (opts.phone === undefined ? "0591234567" : opts.phone),
    latestHold: async () => (opts.latest === undefined ? current : opts.latest),
    rpc: async (name, args) => {
      rpcs.push({ name, args });
      if (name === "elias_hold_bag") {
        if (opts.holdResult instanceof Error) throw opts.holdResult;
        return current;
      }
      if (name === "elias_attach_reference") {
        current = { ...current, payment_reference: args.p_reference as string, elias_status: args.p_status as string,
                    expires_at: (args.p_expires_at as string | null) ?? current.expires_at };
      }
      if (name === "elias_release_unsent") current = { ...current, status: "released" };
      if (name === "elias_settle") {
        const st = args.p_status as string;
        if (st === "paid") current = { ...current, status: "paid", purchase_id: "p-1" };
        else if (["failed", "expired", "cancelled"].includes(st)) current = { ...current, status: "released" };
        current = { ...current, elias_status: st };
      }
      return current;
    },
    now: () => NOW,
    sweep: async () => {
      sweeps.push(rpcs.map((r) => r.name));
      if (opts.failSweep) throw new Error("connection reset");
    },
    elias: async (method, path, body, key) => {
      const c = { method, path, body, key };
      calls.push(c);
      return opts.elias ? opts.elias(c) : { http: 0, body: {} };
    },
  };
  return { deps, rpcs, calls, sweeps };
}

const created: EliasReply = {
  http: 201,
  body: { success: true, payment_reference: "PAY-1", status: "otp_sent", next_action: "confirm_otp", otp_attempts_remaining: 3 },
};

test("no or bad session is refused before anything else", async () => {
  const h = harness();
  assert.equal((await handle(new Headers(), { action: "start", store_id: STORE }, h.deps)).status, 401);
  assert.equal((await handle(new Headers({ authorization: "Bearer bad" }), { action: "status" }, h.deps)).status, 401);
  assert.equal(h.rpcs.length + h.calls.length, 0);
});

test("start holds the bag, then creates the payment for the account phone and server amount", async () => {
  const h = harness({ elias: () => created });
  const out = await handle(auth, { action: "start", store_id: STORE, amount: 0.01, mobile: "0560000000" }, h.deps);
  assert.equal(out.status, 200);
  assert.equal(out.body.payment_status, "otp_sent");
  assert.equal(out.body.next_action, "confirm_otp");
  assert.deepEqual(h.rpcs.map((r) => r.name), ["elias_hold_bag", "elias_attach_reference"]);
  assert.deepEqual(h.rpcs[0].args, { p_user_id: USER, p_store_id: STORE });
  const c = h.calls[0];
  assert.equal(c.path, "/api/v2/payments");
  assert.equal(c.key, "h-1"); // Idempotency-Key is the hold id
  assert.equal(c.body!.amount, 3.2); // from the hold, never from the app
  assert.equal(c.body!.mobile, "0591234567"); // account phone, never from the app
  assert.equal(c.body!.external_reference, "h-1");
  assert.equal(c.body!.provider, "jawwal_pay");
  assert.equal(c.body!.provider_account_username, "wallet-a"); // the hold's bakery wallet
});

test("sold out is reported before any SMS is sent", async () => {
  const h = harness({ holdResult: new Error("store closed or sold out") });
  const out = await handle(auth, { action: "start", store_id: STORE }, h.deps);
  assert.deepEqual(out, { status: 409, body: { error: "sold_out" } });
  assert.equal(h.calls.length, 0);
});

test("a phone Elias cannot charge is refused before holding a bag", async () => {
  const h = harness({ phone: "0571234567" });
  const out = await handle(auth, { action: "start", store_id: STORE }, h.deps);
  assert.equal(out.status, 400);
  assert.equal(h.rpcs.length, 0);
});

test("timeout on create keeps the hold; the retry reuses the same key and body", async () => {
  const h = harness({ elias: () => ({ http: 0, body: {} }) });
  assert.equal((await handle(auth, { action: "start", store_id: STORE }, h.deps)).status, 503);
  assert.equal((await handle(auth, { action: "start", store_id: STORE }, h.deps)).status, 503);
  assert.ok(!h.rpcs.some((r) => r.name === "elias_release_unsent"));
  assert.equal(h.calls[0].key, h.calls[1].key);
  assert.deepEqual(h.calls[0].body, h.calls[1].body);
});

test("a create Elias refuses outright gives the bag back", async () => {
  const h = harness({ elias: () => ({ http: 422, body: { success: false, error_code: "provider_unavailable" } }) });
  const out = await handle(auth, { action: "start", store_id: STORE }, h.deps);
  assert.deepEqual(out, { status: 502, body: { error: "payment_refused", error_code: "provider_unavailable" } });
  assert.ok(h.rpcs.some((r) => r.name === "elias_release_unsent"));
});

test("idempotency_in_progress is not a refusal: hold kept", async () => {
  const h = harness({ elias: () => ({ http: 422, body: { error_code: "idempotency_in_progress" } }) });
  assert.equal((await handle(auth, { action: "start", store_id: STORE }, h.deps)).status, 503);
  assert.ok(!h.rpcs.some((r) => r.name === "elias_release_unsent"));
});

test("start on a hold that already has a payment re-reads it instead of creating another", async () => {
  const h = harness({
    holdResult: hold({ payment_reference: "PAY-1" }),
    elias: () => ({ http: 200, body: { payment_reference: "PAY-1", status: "otp_sent" } }),
  });
  const out = await handle(auth, { action: "start", store_id: STORE }, h.deps);
  assert.equal(out.status, 200);
  assert.equal(h.calls.length, 1);
  assert.equal(h.calls[0].method, "GET");
  assert.equal(h.calls[0].path, "/api/v2/payments/PAY-1");
});

test("confirm uses the caller's own payment reference and books on paid", async () => {
  const h = harness({
    latest: hold({ payment_reference: "PAY-1" }),
    elias: () => ({ http: 200, body: { status: "paid", provider_transaction_id: "JP-9", amount: "3.20", external_reference: "h-1", merchant_commission_amount: "0.19", provider_account_username: "wallet-a" } }),
  });
  const out = await handle(auth, { action: "confirm", otp: "12345", payment_reference: "SOMEONE-ELSE" }, h.deps);
  assert.equal(out.status, 200);
  assert.equal(out.body.booking, "paid");
  assert.equal(out.body.purchase_id, "p-1");
  assert.equal(h.calls[0].path, "/api/v2/payments/PAY-1/confirm");
  assert.deepEqual(h.calls[0].body, { otp: "12345" });
  const settle = h.rpcs.find((r) => r.name === "elias_settle")!;
  assert.deepEqual(settle.args, {
    p_reference: "PAY-1", p_status: "paid", p_provider_transaction_id: "JP-9",
    p_amount: 3.2, p_external_reference: "h-1", p_provider_account_username: "wallet-a",
    p_otp_attempts_remaining: null, p_merchant_commission: 0.19,
  });
  assert.equal(out.body.needs_refund, false);
  assert.equal(out.body.refund_reason, null);
});

test("a wrong code (200, still otp_sent) keeps the hold and shows attempts left", async () => {
  const h = harness({
    latest: hold({ payment_reference: "PAY-1" }),
    elias: () => ({ http: 200, body: { status: "otp_sent", otp_attempts_remaining: 2, failure_reason: "wrong otp" } }),
  });
  const out = await handle(auth, { action: "confirm", otp: "11111" }, h.deps);
  assert.equal(out.body.booking, "pending");
  assert.equal(out.body.otp_attempts_remaining, 2);
});

test("otp_attempts_exceeded falls back to the stored status, which releases the bag", async () => {
  const h = harness({
    latest: hold({ payment_reference: "PAY-1" }),
    elias: (c) => c.method === "POST"
      ? { http: 422, body: { error_code: "otp_attempts_exceeded" } }
      : { http: 200, body: { status: "failed" } },
  });
  const out = await handle(auth, { action: "confirm", otp: "11111" }, h.deps);
  assert.equal(out.body.booking, "released");
  assert.equal(h.calls[1].method, "GET");
});

test("confirm without an open payment, or with a malformed code, does not call Elias", async () => {
  const none = harness({ latest: null });
  assert.equal((await handle(auth, { action: "confirm", otp: "12345" }, none.deps)).status, 404);
  const bad = harness({ latest: hold({ payment_reference: "PAY-1" }) });
  assert.equal((await handle(auth, { action: "confirm", otp: "12a45" }, bad.deps)).status, 400);
  assert.equal(none.calls.length + bad.calls.length, 0);
});

test("status ignores unknown statuses from Elias and never settles them", async () => {
  const h = harness({
    latest: hold({ payment_reference: "PAY-1" }),
    elias: () => ({ http: 200, body: { status: "weird" } }),
  });
  await handle(auth, { action: "status" }, h.deps);
  assert.ok(!h.rpcs.some((r) => r.name === "elias_settle"));
});

test("status on a finished hold answers from the database without calling Elias", async () => {
  const h = harness({ latest: hold({ status: "paid", payment_reference: "PAY-1", purchase_id: "p-1" }) });
  const out = await handle(auth, { action: "status" }, h.deps);
  assert.equal(out.body.booking, "paid");
  assert.equal(h.calls.length, 0);
});

test("two simultaneous starts at two bakeries: the loser gets payment_in_progress, not a 500", async () => {
  const h = harness({
    holdResult: new Error('duplicate key value violates unique constraint "payment_holds_one_pending_per_day"'),
  });
  assert.deepEqual(await handle(auth, { action: "start", store_id: STORE }, h.deps), {
    status: 409, body: { error: "payment_in_progress" },
  });
});

test("a paid that could not book is reported with its refund reason, not as an error", async () => {
  const h = harness({
    latest: hold({ payment_reference: "PAY-1" }),
    elias: () => ({ http: 200, body: { status: "paid", amount: "0.01", external_reference: "h-1" } }),
  });
  // The DB records the payment and flags it; the reply passes that through.
  h.deps.rpc = async (name, args) => {
    h.rpcs.push({ name, args });
    return hold({ payment_reference: "PAY-1", status: "paid", needs_refund: true, refund_reason: "amount_mismatch" });
  };
  const out = await handle(auth, { action: "confirm", otp: "12345" }, h.deps);
  assert.equal(out.status, 200);
  assert.equal(out.body.booking, "paid");
  assert.equal(out.body.purchase_id, null);
  assert.equal(out.body.needs_refund, true);
  assert.equal(out.body.refund_reason, "amount_mismatch");
  assert.equal(h.rpcs.find((r) => r.name === "elias_settle")!.args.p_merchant_commission, null);
});

test("a bakery with no wallet: bakery_not_ready before any Elias call", async () => {
  const h = harness({ holdResult: new Error("bakery has no wallet") });
  assert.deepEqual(await handle(auth, { action: "start", store_id: STORE }, h.deps), {
    status: 409, body: { error: "bakery_not_ready" },
  });
  assert.equal(h.calls.length, 0);
});

test("the create sends the hold's wallet and phone copy, even if the account changed since", async () => {
  const h = harness({
    phone: "0599999999",
    holdResult: hold({ provider_account_username: "wallet-at-hold", mobile: "0591234567" }),
    elias: () => created,
  });
  await handle(auth, { action: "start", store_id: STORE }, h.deps);
  assert.equal(h.calls[0].body!.provider_account_username, "wallet-at-hold");
  assert.equal(h.calls[0].body!.mobile, "0591234567");
});

test("linking the reference stores Elias's code deadline", async () => {
  const h = harness({ elias: () => ({ ...created, body: { ...created.body, expires_at: "2026-12-09T10:05:00Z" } }) });
  const out = await handle(auth, { action: "start", store_id: STORE }, h.deps);
  assert.equal(h.rpcs.find((r) => r.name === "elias_attach_reference")!.args.p_expires_at, "2026-12-09T10:05:00.000Z");
  assert.equal(out.body.expires_at, "2026-12-09T10:05:00Z");
});

test("an unparsable deadline still links the reference, with no deadline", async () => {
  const h = harness({ elias: () => ({ ...created, body: { ...created.body, expires_at: "" } }) });
  assert.equal((await handle(auth, { action: "start", store_id: STORE }, h.deps)).status, 200);
  assert.equal(h.rpcs.find((r) => r.name === "elias_attach_reference")!.args.p_expires_at, null);
});

test("a code after its deadline is refused with otp_expired and never sent to Elias", async () => {
  const h = harness({ latest: hold({ payment_reference: "PAY-1", expires_at: "2026-12-09T09:59:59Z" }) });
  assert.deepEqual(await handle(auth, { action: "confirm", otp: "12345" }, h.deps), {
    status: 410, body: { error: "otp_expired" },
  });
  assert.equal(h.calls.length + h.rpcs.length, 0);
});

test("a code before its deadline is sent", async () => {
  const h = harness({
    latest: hold({ payment_reference: "PAY-1", expires_at: "2026-12-09T10:00:30Z" }),
    elias: () => ({ http: 200, body: { status: "otp_sent", otp_attempts_remaining: 2 } }),
  });
  assert.equal((await handle(auth, { action: "confirm", otp: "12345" }, h.deps)).status, 200);
  assert.equal(h.calls[0].path, "/api/v2/payments/PAY-1/confirm");
});

test("a rate-limited confirm (429) returns otp_not_submitted with retry_after, not payment_unconfirmed_retry", async () => {
  const h = harness({
    latest: hold({ payment_reference: "PAY-1" }),
    elias: () => ({ http: 429, body: { error_code: "rate_limited" }, retryAfter: 12 }),
  });
  assert.deepEqual(await handle(auth, { action: "confirm", otp: "12345" }, h.deps), {
    status: 429, body: { error: "otp_not_submitted", retry_after: 12 },
  });
  assert.equal(h.calls.length, 1); // no re-read, no settle: the code was never checked
  assert.equal(h.rpcs.length, 0);
});

test("settle passes the attempts left, so zero attempts can release the hold", async () => {
  const h = harness({
    latest: hold({ payment_reference: "PAY-1" }),
    elias: () => ({ http: 200, body: { status: "otp_sent", otp_attempts_remaining: 0 } }),
  });
  await handle(auth, { action: "confirm", otp: "11111" }, h.deps);
  assert.equal(h.rpcs.find((r) => r.name === "elias_settle")!.args.p_otp_attempts_remaining, 0);
});

test("start sweeps abandoned holds before holding a bag; settle sweeps before settling", async () => {
  const h = harness({ elias: () => created });
  await handle(auth, { action: "start", store_id: STORE }, h.deps);
  assert.deepEqual(h.sweeps, [[]]);
  const c = harness({
    latest: hold({ payment_reference: "PAY-1" }),
    elias: () => ({ http: 200, body: { status: "paid", amount: "3.20", external_reference: "h-1" } }),
  });
  await handle(auth, { action: "confirm", otp: "123456" }, c.deps);
  assert.deepEqual(c.sweeps, [[]]);
  assert.deepEqual(c.rpcs.map((r) => r.name), ["elias_settle"]);
});

test("a cleanup error still lets start and settle through", async () => {
  const h = harness({ elias: () => created, failSweep: true });
  const out = await handle(auth, { action: "start", store_id: STORE }, h.deps);
  assert.equal(out.status, 200);
  assert.deepEqual(h.rpcs.map((r) => r.name), ["elias_hold_bag", "elias_attach_reference"]);
  const c = harness({
    latest: hold({ payment_reference: "PAY-1" }),
    elias: () => ({ http: 200, body: { status: "paid", amount: "3.20", external_reference: "h-1" } }),
    failSweep: true,
  });
  const done = await handle(auth, { action: "confirm", otp: "123456" }, c.deps);
  assert.equal(done.status, 200);
  assert.equal(done.body.booking, "paid");
});

test("status re-reads Elias for an abandoned hold with a payment reference", async () => {
  const h = harness({
    latest: hold({ status: "abandoned", payment_reference: "PAY-1" }),
    elias: () => ({ http: 200, body: { status: "paid", amount: "3.20", external_reference: "h-1" } }),
  });
  const out = await handle(auth, { action: "status" }, h.deps);
  assert.deepEqual(h.calls.map((c) => c.path), ["/api/v2/payments/PAY-1"]);
  assert.equal(out.body.booking, "paid");
});

test("status on an abandoned hold with no payment reference answers from the database", async () => {
  const h = harness({ latest: hold({ status: "abandoned" }) });
  const out = await handle(auth, { action: "status" }, h.deps);
  assert.equal(h.calls.length, 0);
  assert.equal(out.body.booking, "abandoned");
});
