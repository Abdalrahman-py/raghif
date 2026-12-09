// Run:  node --experimental-strip-types --test supabase/functions/_shared/
// Dummy secrets only: never put the live Elias key or secret in a test.
import test from "node:test";
import assert from "node:assert/strict";
import { createHash, createHmac } from "node:crypto";
import { eliasCall, phpJson, signRequest, verifyWebhook, walletMobile, walletReady } from "./elias.ts";

const SECRET = "test_secret_not_real";

// The guide's own Node.js signRequest, verbatim in behaviour.
function guideSign(method: string, path: string, body: unknown, timestamp: string, apiSecret: string) {
  const rawBody = body ? JSON.stringify(body) : "";
  const bodyHash = createHash("sha256").update(rawBody).digest("hex");
  const payload = [method.toUpperCase(), path, timestamp, bodyHash].join("\n");
  return createHmac("sha256", apiSecret).update(payload).digest("hex");
}

test("signRequest matches the guide's Node example (GET and POST)", async () => {
  const body = { amount: 3.2, currency: "ILS", mobile: "0591234567", external_reference: "h-1" };
  assert.equal(
    await signRequest("post", "/api/v2/payments", JSON.stringify(body), "1796466000", SECRET),
    guideSign("POST", "/api/v2/payments", body, "1796466000", SECRET),
  );
  assert.equal(
    await signRequest("GET", "/api/v2/merchant", "", "1796466000", SECRET),
    guideSign("GET", "/api/v2/merchant", null, "1796466000", SECRET),
  );
});

test("walletMobile accepts only 059/056 ten-digit numbers", () => {
  assert.equal(walletMobile("0591234567"), "0591234567");
  assert.equal(walletMobile("0561234567"), "0561234567");
  for (const bad of ["0571234567", "+970591234567", "059123456", "05912345678", "", null, 591234567]) {
    assert.equal(walletMobile(bad), null, String(bad));
  }
});

test("eliasCall signs the exact bytes it sends, adds proxy token and idempotency key", async () => {
  let seen: { url: string; init: RequestInit } | null = null;
  const fetchFn = async (url: string, init: RequestInit) => {
    seen = { url, init };
    return new Response(JSON.stringify({ success: true, status: "otp_sent" }), { status: 201 });
  };
  const cfg = { baseUrl: "https://proxy.test", apiKey: "K", apiSecret: SECRET, proxyToken: "T" };
  const r = await eliasCall(cfg, fetchFn, "POST", "/api/v2/payments", { amount: 3.2 }, "hold-1", () => 1796466000_000);
  assert.equal(r.http, 201);
  assert.equal(r.body.status, "otp_sent");
  const h = seen!.init.headers as Record<string, string>;
  assert.equal(seen!.url, "https://proxy.test/api/v2/payments");
  assert.equal(h["X-Proxy-Token"], "T");
  assert.equal(h["Idempotency-Key"], "hold-1");
  assert.equal(h["X-Timestamp"], "1796466000");
  assert.equal(h["X-Signature"], guideSign("POST", "/api/v2/payments", { amount: 3.2 }, "1796466000", SECRET));
  assert.equal(seen!.init.body, JSON.stringify({ amount: 3.2 }));
});

test("eliasCall reports a network failure as http 0", async () => {
  const cfg = { baseUrl: "https://proxy.test", apiKey: "K", apiSecret: SECRET, proxyToken: "T" };
  const r = await eliasCall(cfg, async () => { throw new Error("down"); }, "GET", "/api/v2/merchant");
  assert.equal(r.http, 0);
});

test("phpJson escapes slashes like PHP json_encode with JSON_UNESCAPED_UNICODE", () => {
  assert.equal(
    phpJson('{"a": "x/y", "n": "مخبز", "z": null}'),
    '{"a":"x\\/y","n":"مخبز","z":null}',
  );
});

const NOW = 1796466000;
async function phpSign(raw: string, ts: string) {
  return createHmac("sha256", SECRET).update(`${ts}.${phpJson(raw)}`).digest("hex");
}

test("verifyWebhook accepts the documented PHP signature and the raw-body one", async () => {
  const raw = '{"event":"payment.paid","payment_reference":"PAY-1","paid_at":"2026-06-20T15:33:15+03:00","x":"a/b"}';
  const ts = String(NOW);
  assert.ok(await verifyWebhook(raw, ts, await phpSign(raw, ts), SECRET, () => NOW * 1000));
  const rawSig = createHmac("sha256", SECRET).update(`${ts}.${raw}`).digest("hex");
  assert.ok(await verifyWebhook(raw, ts, rawSig, SECRET, () => NOW * 1000));
});

test("verifyWebhook rejects bad signature, stale timestamp, missing headers", async () => {
  const raw = '{"event":"payment.paid","payment_reference":"PAY-1"}';
  const ts = String(NOW);
  const good = await phpSign(raw, ts);
  const bad = good.slice(0, -1) + (good.endsWith("0") ? "1" : "0");
  assert.equal(await verifyWebhook(raw, ts, bad, SECRET, () => NOW * 1000), false);
  assert.equal(await verifyWebhook(raw, ts, good, SECRET, () => (NOW + 301) * 1000), false);
  assert.equal(await verifyWebhook(raw, null, good, SECRET, () => NOW * 1000), false);
  assert.equal(await verifyWebhook(raw, ts, null, SECRET, () => NOW * 1000), false);
  assert.equal(await verifyWebhook("not json", ts, good, SECRET, () => NOW * 1000), false);
  assert.equal(await verifyWebhook(raw, ts, good, "other_secret", () => NOW * 1000), false);
});

test("walletReady reads the merchant reply", () => {
  const reply = (acc: Record<string, unknown> = {}, prov: Record<string, unknown> = {}) => ({
    success: true,
    providers: [{ provider: "jawwal_pay", can_accept_payments: true, ...prov }],
    provider_accounts: [{ provider: "jawwal_pay", provider_account_username: "bakery_1", status: "active", can_accept_payments: true, ...acc }],
  });
  assert.equal(walletReady(reply(), "bakery_1"), null);
  assert.equal(walletReady(reply(), "bakery_2"), "wallet_not_listed");
  assert.equal(walletReady(reply({ provider: "other" }), "bakery_1"), "wallet_not_listed");
  assert.equal(walletReady(reply({ status: "inactive" }), "bakery_1"), "wallet_inactive");
  assert.equal(walletReady(reply({ can_accept_payments: false }), "bakery_1"), "wallet_cannot_accept");
  assert.equal(walletReady(reply({}, { can_accept_payments: false }), "bakery_1"), "provider_unavailable");
  assert.equal(walletReady({}, "bakery_1"), "wallet_not_listed");
  assert.equal(walletReady(null, "bakery_1"), "wallet_not_listed");
});

test("eliasCall exposes retry-after in seconds (number or HTTP date), null when absent", async () => {
  const cfg = { baseUrl: "https://proxy.test", apiKey: "K", apiSecret: SECRET, proxyToken: "T" };
  const reply = (h?: string) => async () => new Response("{}", { status: 429, headers: h ? { "retry-after": h } : {} });
  const now = () => 1796466000_000;
  assert.equal((await eliasCall(cfg, reply("7"), "GET", "/api/v2/x", undefined, undefined, now)).retryAfter, 7);
  const date = new Date(1796466030_000).toUTCString();
  assert.equal((await eliasCall(cfg, reply(date), "GET", "/api/v2/x", undefined, undefined, now)).retryAfter, 30);
  assert.equal((await eliasCall(cfg, reply(), "GET", "/api/v2/x", undefined, undefined, now)).retryAfter, null);
});
