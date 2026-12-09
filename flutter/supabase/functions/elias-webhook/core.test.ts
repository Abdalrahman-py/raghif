// Run:  node --experimental-strip-types --test "supabase/functions/**/*.test.ts"
import test from "node:test";
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { handleWebhook } from "./core.ts";
import { type EliasPayment, phpJson, type EliasReply } from "../_shared/elias.ts";

const SECRET = "whsec_test_not_real";
const NOW = 1796466000;

function signed(payload: Record<string, unknown>, ts = NOW) {
  const raw = JSON.stringify(payload);
  const sig = createHmac("sha256", SECRET).update(`${ts}.${phpJson(raw)}`).digest("hex");
  return {
    raw,
    headers: new Headers({ "x-payment-webhook-timestamp": String(ts), "x-payment-webhook-signature": sig }),
  };
}

function deps(reply: EliasReply, known = new Set(["PAY-1"])) {
  const settled: unknown[][] = [];
  const attached: unknown[][] = [];
  const gets: string[] = [];
  /** For each sweep, how many settles had already run. */
  const sweeps: number[] = [];
  const failSweep = { on: false };
  return {
    settled,
    attached,
    gets,
    sweeps,
    failSweep,
    d: {
      secret: SECRET,
      now: () => NOW * 1000,
      elias: async (_m: "GET", path: string) => { gets.push(path); return reply; },
      sweep: async () => {
        sweeps.push(settled.length);
        if (failSweep.on) throw new Error("connection reset");
      },
      settle: async (ref: string, p: EliasPayment) => {
        if (!known.has(ref)) return false;
        settled.push([ref, p.status]);
        return true;
      },
      attach: async (hold: string, ref: string, st: string, expiresAt: string | null) => {
        attached.push([hold, ref, st, expiresAt]);
        known.add(ref);
        return true;
      },
    },
  };
}

test("settles from Elias's status reply, not from the webhook body", async () => {
  // Body claims paid; Elias's own record says still processing.
  const { raw, headers } = signed({ event: "payment.paid", payment_reference: "PAY-1", status: "paid" });
  const t = deps({ http: 200, body: { status: "processing" } });
  assert.equal(await handleWebhook(raw, headers, t.d), 200);
  assert.deepEqual(t.gets, ["/api/v2/payments/PAY-1"]);
  assert.deepEqual(t.settled, [["PAY-1", "processing"]]);
});

test("bad signature or replayed timestamp: 401, nothing read or settled", async () => {
  const { raw, headers } = signed({ event: "payment.paid", payment_reference: "PAY-1" });
  const forged = new Headers(headers);
  forged.set("x-payment-webhook-signature", "0".repeat(64));
  const t = deps({ http: 200, body: { status: "paid" } });
  assert.equal(await handleWebhook(raw, forged, t.d), 401);
  const old = signed({ event: "payment.paid", payment_reference: "PAY-1" }, NOW - 600);
  assert.equal(await handleWebhook(old.raw, old.headers, t.d), 401);
  assert.equal(t.gets.length + t.settled.length, 0);
});

test("webhook.test without a reference is acknowledged", async () => {
  const { raw, headers } = signed({ event: "webhook.test" });
  const t = deps({ http: 200, body: {} });
  assert.equal(await handleWebhook(raw, headers, t.d), 200);
  assert.equal(t.gets.length, 0);
});

test("Elias unreachable on the re-read: 503 so their worker retries", async () => {
  const { raw, headers } = signed({ event: "payment.paid", payment_reference: "PAY-1" });
  const t = deps({ http: 0, body: {} });
  assert.equal(await handleWebhook(raw, headers, t.d), 503);
  assert.equal(t.settled.length, 0);
});

test("unknown reference from a timed-out create is linked via Elias's external_reference", async () => {
  const HOLD = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee";
  const { raw, headers } = signed({ event: "payment.paid", payment_reference: "PAY-LOST", external_reference: "forged" });
  const t = deps({ http: 200, body: { status: "paid", external_reference: HOLD, amount: "3.20", expires_at: "2026-12-09T10:05:00Z" } }, new Set());
  assert.equal(await handleWebhook(raw, headers, t.d), 200);
  // Hold id and code deadline come from Elias's record, not the body.
  assert.deepEqual(t.attached, [[HOLD, "PAY-LOST", "paid", "2026-12-09T10:05:00.000Z"]]);
  assert.deepEqual(t.settled, [["PAY-LOST", "paid"]]);
});

test("an unparsable deadline still links and settles, with no deadline", async () => {
  const HOLD = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee";
  const { raw, headers } = signed({ event: "payment.paid", payment_reference: "PAY-LOST" });
  const t = deps({ http: 200, body: { status: "paid", external_reference: HOLD, expires_at: "garbage" } }, new Set());
  assert.equal(await handleWebhook(raw, headers, t.d), 200);
  assert.deepEqual(t.attached, [[HOLD, "PAY-LOST", "paid", null]]);
  assert.deepEqual(t.settled, [["PAY-LOST", "paid"]]);
});

test("unknown reference with no usable external_reference is acknowledged, nothing linked", async () => {
  const { raw, headers } = signed({ event: "payment.paid", payment_reference: "PAY-OTHER" });
  const t = deps({ http: 200, body: { status: "paid", external_reference: "INV-1001" } }, new Set());
  assert.equal(await handleWebhook(raw, headers, t.d), 200);
  assert.equal(t.attached.length + t.settled.length, 0);
});

test("the sweep runs before the settle, and its error never blocks it", async () => {
  const { raw, headers } = signed({ event: "payment.paid", payment_reference: "PAY-1" });
  const t = deps({ http: 200, body: { status: "paid" } });
  assert.equal(await handleWebhook(raw, headers, t.d), 200);
  assert.deepEqual(t.sweeps, [0]);
  const f = deps({ http: 200, body: { status: "paid" } });
  f.failSweep.on = true;
  assert.equal(await handleWebhook(raw, headers, f.d), 200);
  assert.deepEqual(f.settled, [["PAY-1", "paid"]]);
});
