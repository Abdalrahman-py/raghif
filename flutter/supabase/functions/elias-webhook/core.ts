// Logic of the elias-webhook edge function (injected deps, testable offline).
//
// Elias POSTs payment events here. We check the signature, then re-read the
// payment from Elias and settle from that reply, never from the webhook body:
// the body's JSON re-encoding is PHP's, and the status endpoint is the one
// source the guide tells us to trust. elias_settle is idempotent, so a
// webhook racing the app's own confirm books once.
//
// Any verified delivery gets 2xx, even for a reference we do not know (a
// webhook.test, or another integration on the same merchant), or Elias keeps
// retrying it. A failure we can recover from (Elias unreachable) gets 503 so
// their worker retries (up to five attempts in total).

import { type EliasPayment, type EliasReply, eliasTime, verifyWebhook } from "../_shared/elias.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export interface Deps {
  secret: string;
  elias(method: "GET", path: string): Promise<EliasReply>;
  /** elias_settle; resolves false when no hold has this reference. */
  settle(reference: string, payment: EliasPayment): Promise<boolean>;
  /** elias_attach_reference: link a reference (and its code deadline) to a hold whose create timed out. */
  attach(holdId: string, reference: string, status: string, expiresAt: string | null): Promise<boolean>;
  /** elias_sweep_abandoned: abandon holds whose code ran out, at every bakery. */
  sweep(): Promise<unknown>;
  now?: () => number;
}

export async function handleWebhook(
  rawBody: string,
  headers: Headers,
  deps: Deps,
): Promise<number> {
  const ok = await verifyWebhook(
    rawBody,
    headers.get("x-payment-webhook-timestamp"),
    headers.get("x-payment-webhook-signature"),
    deps.secret,
    deps.now,
  );
  if (!ok) return 401;

  let ref: unknown;
  try {
    ref = JSON.parse(rawBody)?.payment_reference;
  } catch {
    return 400;
  }
  if (typeof ref !== "string" || ref === "") return 200; // e.g. webhook.test

  const r = await deps.elias("GET", `/api/v2/payments/${encodeURIComponent(ref)}`);
  if (r.http === 404) return 200;
  if (r.http !== 200 || !r.body.status) return 503;
  // Own request before the settle; a failure is logged and never blocks it.
  try {
    await deps.sweep();
  } catch (e) {
    console.error("elias_sweep_abandoned failed", e instanceof Error ? e.message : e);
  }
  if (await deps.settle(ref, r.body)) return 200;
  // Unknown reference: our create may have timed out before we stored it. The
  // external_reference we sent is the hold id; take it from Elias's own record
  // (not the webhook body) with its code deadline, link it, then settle.
  const holdId = r.body.external_reference;
  if (typeof holdId === "string" && UUID.test(holdId) && await deps.attach(holdId, ref, r.body.status, eliasTime(r.body.expires_at))) {
    await deps.settle(ref, r.body);
  }
  return 200;
}
