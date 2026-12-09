import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import { eliasCall, type EliasConfig } from "../_shared/elias.ts";
import { type Deps, handle, type Hold } from "./core.ts";

// Jawwal Pay checkout for a bread bag, through ELIAS PRO. See core.ts for the
// rules. verify_jwt stays ON (the default): the caller must hold a session.
//
// Secrets (Dashboard > Edge Functions > Secrets), never in the repo:
//   ELIAS_BASE_URL     fixed-IP proxy origin, https://43-156-53-131.sslip.io
//   ELIAS_API_KEY      ELIAS-LIVE-...
//   ELIAS_API_SECRET   elias_live_secret_...
//   ELIAS_PROXY_TOKEN  shared token the proxy requires

const cfg: EliasConfig = {
  baseUrl: Deno.env.get("ELIAS_BASE_URL")!,
  apiKey: Deno.env.get("ELIAS_API_KEY")!,
  apiSecret: Deno.env.get("ELIAS_API_SECRET")!,
  proxyToken: Deno.env.get("ELIAS_PROXY_TOKEN")!,
};

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { autoRefreshToken: false, persistSession: false } },
);

const deps: Deps = {
  userId: async (jwt) => {
    const { data, error } = await admin.auth.getUser(jwt);
    return error ? null : data.user?.id ?? null;
  },
  phone: async (userId) => {
    const { data } = await admin.from("profiles").select("phone").eq("id", userId).maybeSingle();
    return data?.phone ?? null;
  },
  latestHold: async (userId) => {
    const { data } = await admin.from("payment_holds").select("*").eq("user_id", userId)
      .order("created_at", { ascending: false }).limit(1).maybeSingle();
    return (data as Hold | null) ?? null;
  },
  rpc: async (name, args) => {
    const { data, error } = await admin.rpc(name, args);
    if (error) throw new Error(error.message);
    return data as Hold;
  },
  sweep: async () => {
    const { error } = await admin.rpc("elias_sweep_abandoned", {});
    if (error) throw new Error(error.message);
  },
  elias: (method, path, body, key) => eliasCall(cfg, fetch, method, path, body, key),
};

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return new Response(null, { status: 405, headers: CORS });
  // deno-lint-ignore no-explicit-any
  let body: any;
  try {
    body = await req.json();
  } catch {
    body = null;
  }
  const out = await handle(req.headers, body, deps);
  return new Response(JSON.stringify(out.body), {
    status: out.status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...CORS },
  });
});
