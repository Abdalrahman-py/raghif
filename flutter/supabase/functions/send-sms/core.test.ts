// Run:  node --experimental-strip-types --test "supabase/functions/**/*.test.ts"
import test from "node:test";
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { type Deps, handle, smsText } from "./core.ts";
import { sendSms, type SmsResult } from "../_shared/tweetsms.ts";

const KEY = Buffer.from("test-only-hook-key-not-a-secret!");
const SECRET = "v1,whsec_" + KEY.toString("base64");
const NOW = 1798275600;

function signed(payload: unknown, ts = NOW, key = KEY) {
  const raw = JSON.stringify(payload);
  const sig = createHmac("sha256", key).update(`msg_1.${ts}.${raw}`).digest("base64");
  return {
    raw,
    headers: new Headers({
      "webhook-id": "msg_1",
      "webhook-timestamp": String(ts),
      "webhook-signature": "v1," + sig,
    }),
  };
}
const event = (phone = "970599111111", otp = "12345678", target = phone) => ({
  user: { id: "u1", phone },
  sms: { otp, phone: target },
});

function deps(over: { allowed?: string; sms?: SmsResult } = {}) {
  const texts: string[][] = [];
  const asked: string[][] = [];
  const d: Deps = {
    secret: SECRET,
    now: () => NOW * 1000,
    allowed: async (...a) => { asked.push(a); return over.allowed ?? "ok"; },
    sms: async (...a) => { texts.push(a); return over.sms ?? "accepted"; },
  };
  return { d, texts, asked };
}
const run = (payload: unknown, d: Deps) => {
  const s = signed(payload);
  return handle(s.headers, s.raw, d);
};

test("Auth's code is texted once to the account's own number", async () => {
  const t = deps();
  assert.deepEqual(await run(event(), t.d), { status: 200, body: {} });
  assert.deepEqual(t.asked, [["u1", "0599111111"]]);
  assert.deepEqual(t.texts, [["0599111111", smsText("12345678")]]);
  assert.ok(smsText("12345678").length <= 70, "one Arabic SMS part");
});

test("anything not signed by Auth is refused before it is read", async () => {
  const t = deps();
  const good = signed(event());
  const forged = signed(event(), NOW, Buffer.from("another key"));
  const old = signed(event(), NOW - 301);
  assert.equal((await handle(new Headers(), good.raw, t.d)).status, 401);
  assert.equal((await handle(forged.headers, forged.raw, t.d)).status, 401);
  assert.equal((await handle(old.headers, old.raw, t.d)).status, 401);
  assert.equal((await handle(good.headers, good.raw + " ", t.d)).status, 401);
  assert.equal((await handle(good.headers, good.raw, { ...t.d, secret: undefined })).status, 401);
  assert.equal(t.texts.length + t.asked.length, 0);
});

test("foreign numbers, number changes and short codes are never texted", async () => {
  const t = deps();
  for (const e of [
    event("15551234567"),
    event("972599111111"),
    event("970599111111", "12345678", "970599222222"),
    event("970599111111", "123456"),
  ]) {
    const r = await run(e, t.d);
    assert.equal(r.status, 200);
    assert.ok(r.body.error);
  }
  assert.equal(t.texts.length + t.asked.length, 0);
});

test("the database's refusal reaches the app and nothing is texted", async () => {
  for (const [allowed, http_code] of [["rate_limited", 429], ["account_disabled", 403]] as const) {
    const t = deps({ allowed });
    assert.deepEqual((await run(event(), t.d)).body, { error: { http_code, message: allowed } });
    assert.equal(t.texts.length, 0);
  }
});

test("a rejected text is an error; no reply in time counts as sent", async () => {
  const rejected = await run(event(), deps({ sms: "rejected" }).d);
  assert.deepEqual(rejected.body, { error: { http_code: 422, message: "sms_failed" } });
  assert.deepEqual((await run(event(), deps({ sms: "unknown" }).d)).body, {});
});

test("sendSms sends the documented request and reads code, not HTTP status", async () => {
  const cfg = { apiKey: "k", sender: "Raghif" };
  const calls: [string, RequestInit][] = [];
  const answering = (body: unknown) =>
    (async (url: string, init: RequestInit) => {
      calls.push([url, init]);
      return new Response(JSON.stringify(body));
    }) as unknown as typeof fetch;

  assert.equal(await sendSms(cfg, answering({ code: 999, message_id: 7 }), "0599111111", "hi"), "accepted");
  assert.equal(calls[0][0], "https://tweetsms.ps/api.php/office/sendsms");
  assert.deepEqual(JSON.parse(calls[0][1].body as string), {
    api_key: "k", sender: "Raghif", to: "970599111111", message: "hi",
  });
  assert.equal(await sendSms(cfg, answering({ code: "-124" }), "0599111111", "hi"), "rejected");

  const throwing = (name: string) =>
    (async () => { throw Object.assign(new Error("x"), { name }); }) as unknown as typeof fetch;
  assert.equal(await sendSms(cfg, throwing("TimeoutError"), "0599111111", "hi"), "unknown");
  assert.equal(await sendSms(cfg, throwing("TypeError"), "0599111111", "hi"), "rejected");
});
