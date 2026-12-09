// ELIAS PRO API v2 client (Jawwal Pay), shared by elias-pay and elias-webhook.
// Docs: https://merchant.elias-pro.com/guide (same as the v2 PDF Elias sent).
//
// Calls go through our fixed-IP proxy (Elias allowlists one IP per key and
// Supabase has no static egress): ELIAS_BASE_URL is the proxy origin, and
// every request carries X-Proxy-Token. The proxy keeps the path unchanged, so
// the signature is over the real /api/v2/... path.
//
// No dependencies: Web Crypto only, so this runs under Deno and Node tests.

export interface EliasConfig {
  /** Proxy origin, e.g. https://43-156-53-131.sslip.io (no trailing slash). */
  baseUrl: string;
  apiKey: string;
  apiSecret: string;
  proxyToken: string;
}

export type Fetch = (url: string, init: RequestInit) => Promise<Response>;

/** Fields of a create / confirm / status reply that we use. */
export interface EliasPayment {
  success?: boolean;
  payment_reference?: string;
  status?: string;
  next_action?: string | null;
  otp_attempts_remaining?: number | null;
  expires_at?: string | null;
  failure_reason?: string | null;
  provider_transaction_id?: string | null;
  amount?: string | number;
  external_reference?: string | null;
  merchant_commission_amount?: string | number | null;
  /** The Jawwal Pay wallet the payment was made into. */
  provider_account_username?: string | null;
  error_code?: string;
  message?: string;
}

export interface EliasReply {
  /** HTTP status; 0 when the request never got an answer (network, timeout). */
  http: number;
  body: EliasPayment;
  /** Seconds from the retry-after header (sent with a 429), or null. */
  retryAfter?: number | null;
}

const enc = new TextEncoder();

function hex(buf: ArrayBuffer): string {
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export async function sha256Hex(text: string): Promise<string> {
  return hex(await crypto.subtle.digest("SHA-256", enc.encode(text)));
}

export async function hmacHex(secret: string, text: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  return hex(await crypto.subtle.sign("HMAC", key, enc.encode(text)));
}

/** X-Signature: HMAC-SHA256(secret, METHOD\n/api/v2/path\ntimestamp\nsha256(raw_body)). */
export async function signRequest(
  method: string, path: string, rawBody: string, timestamp: string, secret: string,
): Promise<string> {
  const payload = [method.toUpperCase(), path, timestamp, await sha256Hex(rawBody)].join("\n");
  return hmacHex(secret, payload);
}

/** Elias accepts only 059XXXXXXX / 056XXXXXXX, the same format our sign-up enforces. */
export function walletMobile(phone: unknown): string | null {
  return typeof phone === "string" && /^05[69][0-9]{7}$/.test(phone) ? phone : null;
}

/**
 * Reads a GET /api/v2/merchant reply: is `username` a Jawwal Pay wallet that
 * can take payments now? Returns null when ready, else why not.
 */
export function walletReady(
  merchant: unknown,
  username: string,
): null | "wallet_not_listed" | "wallet_inactive" | "wallet_cannot_accept" | "provider_unavailable" {
  // deno-lint-ignore no-explicit-any
  const m = (merchant ?? {}) as any;
  const accounts: any[] = Array.isArray(m.provider_accounts) ? m.provider_accounts : [];
  const providers: any[] = Array.isArray(m.providers) ? m.providers : [];
  const acc = accounts.find((a) => a?.provider === "jawwal_pay" && a?.provider_account_username === username);
  if (!acc) return "wallet_not_listed";
  if (acc.status !== "active") return "wallet_inactive";
  if (acc.can_accept_payments !== true) return "wallet_cannot_accept";
  if (providers.find((p) => p?.provider === "jawwal_pay")?.can_accept_payments !== true) return "provider_unavailable";
  return null;
}

/** Statuses after which a payment can never become paid (per the v2 guide). */
export const FINAL_UNPAID = new Set(["failed", "expired", "cancelled"]);

/**
 * One signed call. `body` is serialised once and the same bytes are hashed and
 * sent. A fresh timestamp/signature is made on every call, so a retry of a
 * create with the same Idempotency-Key is valid (the guide asks for exactly that).
 */
export async function eliasCall(
  cfg: EliasConfig,
  fetchFn: Fetch,
  method: "GET" | "POST",
  path: string,
  body?: Record<string, unknown>,
  idempotencyKey?: string,
  now: () => number = Date.now,
): Promise<EliasReply> {
  const raw = body ? JSON.stringify(body) : "";
  const ts = String(Math.floor(now() / 1000));
  const headers: Record<string, string> = {
    "Accept": "application/json",
    "Content-Type": "application/json",
    "X-Api-Key": cfg.apiKey,
    "X-Timestamp": ts,
    "X-Signature": await signRequest(method, path, raw, ts, cfg.apiSecret),
    "X-Proxy-Token": cfg.proxyToken,
  };
  if (idempotencyKey) headers["Idempotency-Key"] = idempotencyKey;
  let res: Response;
  try {
    res = await fetchFn(cfg.baseUrl + path, {
      method,
      headers,
      body: body ? raw : undefined,
      signal: AbortSignal.timeout(20_000),
    });
  } catch {
    return { http: 0, body: {} };
  }
  let parsed: EliasPayment = {};
  try {
    parsed = await res.json();
  } catch { /* non-JSON error page from the proxy or upstream */ }
  return { http: res.status, body: parsed, retryAfter: retryAfterSeconds(res.headers.get("retry-after"), now()) };
}

/** An Elias timestamp as ISO, or null if missing or unparsable, so a bad deadline never blocks linking a payment. */
export function eliasTime(v: unknown): string | null {
  const ms = typeof v === "string" ? Date.parse(v) : NaN;
  return Number.isNaN(ms) ? null : new Date(ms).toISOString();
}

/** retry-after is either delay-seconds or an HTTP date (RFC 9110). */
function retryAfterSeconds(h: string | null, nowMs: number): number | null {
  if (!h) return null;
  if (/^[0-9]+$/.test(h.trim())) return Number(h);
  const at = Date.parse(h);
  return Number.isNaN(at) ? null : Math.max(0, Math.ceil((at - nowMs) / 1000));
}

/**
 * PHP's json_encode($payload, JSON_UNESCAPED_UNICODE) of a decoded body:
 * compact, original key order, "/" escaped as "\/", U+2028/U+2029 escaped.
 * Elias signs webhooks over this re-encoding, not over the raw bytes.
 */
export function phpJson(rawBody: string): string {
  return JSON.stringify(JSON.parse(rawBody))
    .replaceAll("/", "\\/")
    .replaceAll("\u2028", "\\u2028")
    .replaceAll("\u2029", "\\u2029");
}

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/**
 * Checks X-Payment-Webhook-Signature = HMAC(secret, timestamp + "." + json)
 * and rejects timestamps more than 5 minutes off (replay). Accepts the PHP
 * re-encoding (what the guide documents) or the raw body as received.
 */
export async function verifyWebhook(
  rawBody: string,
  timestamp: string | null,
  signature: string | null,
  secret: string,
  now: () => number = Date.now,
): Promise<boolean> {
  if (!timestamp || !signature || !/^[0-9]+$/.test(timestamp)) return false;
  if (Math.abs(now() / 1000 - Number(timestamp)) > 300) return false;
  let php: string;
  try {
    php = phpJson(rawBody);
  } catch {
    return false;
  }
  const sig = signature.toLowerCase();
  for (const json of new Set([php, rawBody])) {
    if (safeEqual(await hmacHex(secret, `${timestamp}.${json}`), sig)) return true;
  }
  return false;
}
