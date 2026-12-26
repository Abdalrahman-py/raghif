// Supabase Auth's "Send SMS" hook: Auth makes the code and checks it, this only
// decides whether to text it and hands it to TweetSMS. Everything outside is
// injected so it runs under Node in tests.
//
// Refusals are HTTP 200 with {error}: Auth passes the message on to the app, and
// never retries (a retry would text twice). The code is never logged.
import type { SmsResult } from "../_shared/tweetsms.ts";

export interface Deps {
  /** SEND_SMS_HOOK_SECRET, "v1,whsec_<base64>"; undefined refuses everything. */
  secret: string | undefined;
  now?: () => number;
  /** sms_send_allowed: 'ok' or the reason not to. */
  allowed(userId: string, phone: string): Promise<string>;
  sms(phone: string, message: string): Promise<SmsResult>;
}

export interface Reply {
  status: number;
  body: Record<string, unknown>;
}

/** Standard Webhooks: base64 HMAC-SHA256 over "id.timestamp.body". */
export async function verifySignature(
  headers: Headers,
  raw: string,
  secret: string,
  nowMs: number,
): Promise<boolean> {
  const id = headers.get("webhook-id");
  const ts = headers.get("webhook-timestamp");
  const given = headers.get("webhook-signature");
  if (!id || !ts || !given || !/^[0-9]+$/.test(ts)) return false;
  if (Math.abs(nowMs / 1000 - Number(ts)) > 300) return false;
  const bytes = (b64: string) => Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
  try {
    const key = await crypto.subtle.importKey(
      "raw",
      bytes(secret.replace(/^v1,whsec_/, "")),
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["verify"],
    );
    const signed = new TextEncoder().encode(`${id}.${ts}.${raw}`);
    for (const m of given.matchAll(/v1,([A-Za-z0-9+/=]+)/g)) {
      if (await crypto.subtle.verify("HMAC", key, bytes(m[1]), signed)) return true;
    }
  } catch { /* malformed secret or signature */ }
  return false;
}

/** One Arabic SMS part holds 70 characters; one part is one credit. */
export const smsText = (code: string) =>
  `رمز التحقق في رغيف: ${code}\nصالح 10 دقائق. لا تشاركه مع أحد.`;

const refuse = (http_code: number, message: string): Reply => ({
  status: 200,
  body: { error: { http_code, message } },
});

export async function handle(headers: Headers, raw: string, deps: Deps): Promise<Reply> {
  const now = (deps.now ?? Date.now)();
  if (!deps.secret || !await verifySignature(headers, raw, deps.secret, now)) {
    return { status: 401, body: { error: "bad signature" } };
  }
  const { user, sms } = JSON.parse(raw);
  const digits = (v: unknown) => String(v ?? "").replace(/^\+/, "");
  const phone = digits(user?.phone);
  // Jawwal and Ooredoo only: no paid texts abroad. A different target means
  // someone is changing their number, which only support may do.
  if (!/^9705[69][0-9]{7}$/.test(phone) || (sms?.phone && digits(sms.phone) !== phone)) {
    return refuse(422, "invalid_phone");
  }
  // Auth does not count wrong guesses, so a short code would be guessable. This
  // fails closed if the dashboard's OTP length is ever lowered.
  if (!/^[0-9]{8}$/.test(String(sms?.otp ?? ""))) {
    console.error("send-sms: set the phone OTP length to 8 in the dashboard");
    return refuse(422, "sms_failed");
  }
  const local = "0" + phone.slice(3);
  const allowed = await deps.allowed(user.id, local);
  if (allowed !== "ok") return refuse(allowed === "rate_limited" ? 429 : 403, allowed);
  // "unknown" (no reply in time) counts as sent: the text may still arrive.
  if (await deps.sms(local, smsText(sms.otp)) === "rejected") return refuse(422, "sms_failed");
  return { status: 200, body: {} };
}
