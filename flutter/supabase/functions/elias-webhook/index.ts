import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import { eliasCall, type EliasConfig } from "../_shared/elias.ts";
import { handleWebhook } from "./core.ts";

// Receives ELIAS PRO payment webhooks. verify_jwt is OFF for this function
// (config.toml): Elias sends no Supabase JWT; the HMAC signature is the check.
// Webhook URL to give Elias: https://<project>.supabase.co/functions/v1/elias-webhook

const cfg: EliasConfig = {
  baseUrl: Deno.env.get("ELIAS_BASE_URL")!,
  apiKey: Deno.env.get("ELIAS_API_KEY")!,
  apiSecret: Deno.env.get("ELIAS_API_SECRET")!,
  proxyToken: Deno.env.get("ELIAS_PROXY_TOKEN")!,
};
const SECRET = Deno.env.get("ELIAS_WEBHOOK_SECRET") ?? "";

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { autoRefreshToken: false, persistSession: false } },
);

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return new Response(null, { status: 405 });
  // No secret configured yet (Elias issues it with the webhook URL): refuse all.
  if (!SECRET) return new Response(null, { status: 503 });
  const raw = await req.text();
  const status = await handleWebhook(raw, req.headers, {
    secret: SECRET,
    elias: (method, path) => eliasCall(cfg, fetch, method, path),
    settle: async (reference, p) => {
      const { error } = await admin.rpc("elias_settle", {
        p_reference: reference,
        p_status: p.status,
        p_provider_transaction_id: p.provider_transaction_id ?? null,
        p_amount: p.amount != null ? Number(p.amount) : null,
        p_external_reference: p.external_reference ?? null,
        p_provider_account_username: p.provider_account_username ?? null,
        p_otp_attempts_remaining: p.otp_attempts_remaining ?? null,
        p_merchant_commission: p.merchant_commission_amount != null ? Number(p.merchant_commission_amount) : null,
      });
      if (error && !error.message.includes("unknown payment_reference")) throw new Error(error.message);
      return !error;
    },
    sweep: async () => {
      const { error } = await admin.rpc("elias_sweep_abandoned", {});
      if (error) throw new Error(error.message);
    },
    attach: async (holdId, reference, st, expiresAt) => {
      const { error } = await admin.rpc("elias_attach_reference", {
        p_hold_id: holdId,
        p_reference: reference,
        p_status: st,
        p_expires_at: expiresAt,
      });
      return !error;
    },
  });
  return new Response(null, { status });
});
