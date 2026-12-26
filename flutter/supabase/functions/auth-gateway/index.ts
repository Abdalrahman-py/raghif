import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import { phoneProof } from "./phone_proof.ts";

// Custom phone-number + PIN auth on top of Supabase Auth. PIN verification
// and profile creation happen in Postgres (service-role-only RPCs — see
// migration `auth_gateway_rpcs`). A session is minted by generating a
// magic-link token for a synthetic, never-emailed address and immediately
// redeeming it server-side (`generateLink` + `verifyOtp`), so a PIN sign-in
// needs no email or SMS and still gives a real session with a genuine
// `auth.uid()` for RLS. See docs/supabase-migration-plan.md.

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
  auth: { autoRefreshToken: false, persistSession: false },
});

// Texted codes are made and checked by Supabase Auth, not here (the send-sms
// hook delivers them). `register` and `pin-reset` require the session Auth
// issues for a code entered in the last 10 minutes (phone_proof.ts).
// `otp-request` / `otp-confirm` answer 410 so an old app build fails closed.

// PINs that are trivial to guess are refused at registration, the same list
// `change_my_pin` uses in the database.
const WEAK_PINS = new Set([
  "0123", "1234", "2345", "3456", "4567", "5678", "6789",
  "3210", "4321", "5432", "6543", "7654", "8765", "9876",
]);
function pinProblem(pin: unknown): "invalid_pin" | "weak_pin" | null {
  if (typeof pin !== "string" || !/^[0-9]{4}$/.test(pin)) return "invalid_pin";
  if (/^(\d)\1{3}$/.test(pin) || WEAK_PINS.has(pin)) return "weak_pin";
  return null;
}

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...CORS_HEADERS },
  });
}

// The sign-in address is never emailed. New accounts get a random one (not
// derived from the phone number, which support may change).
// Read it back from the auth user rather than recomputing it.
async function emailOf(userId: string): Promise<string> {
  const { data, error } = await admin.auth.admin.getUserById(userId);
  if (error || !data?.user?.email) {
    throw new Error(error?.message ?? "account has no sign-in address");
  }
  return data.user.email;
}

async function mintSession(email: string) {
  const { data: linkData, error: linkError } = await admin.auth.admin
    .generateLink({ type: "magiclink", email });
  if (linkError || !linkData?.properties?.hashed_token) {
    throw new Error(linkError?.message ?? "failed to generate session token");
  }
  const tokenHash = linkData.properties.hashed_token;

  // A throwaway client: verifyOtp stores the resulting session on the client
  // it is called on, and a service-role client that holds a user session starts
  // sending that user's token, so every later call in this warm instance would
  // run as `authenticated` and be refused ("permission denied for function").
  const redeemer = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: verifyData, error: verifyError } = await redeemer.auth.verifyOtp({
    type: "magiclink",
    token_hash: tokenHash,
  });
  if (verifyError || !verifyData.session) {
    throw new Error(verifyError?.message ?? "failed to verify session token");
  }
  return verifyData.session;
}

// deno-lint-ignore no-explicit-any
function profileResponse(profile: any) {
  return {
    remoteId: profile.id,
    phone: profile.phone,
    name: profile.name,
    role: profile.role,
    verificationStatus: profile.verification_status,
  };
}

// deno-lint-ignore no-explicit-any
function hasId(profile: any): boolean {
  return !!profile && profile.id != null;
}

// Why this identity may not sign in right now, or null when it may. The PIN
// (or code) has already checked out by the time we ask, so telling the caller
// the account is disabled reveals nothing to someone who does not hold it.
// Fails closed on a real error; only a missing function (the migration that
// adds it is not applied yet) is treated as "no block", so deploying this file
// before the database cannot lock everybody out.
async function loginBlock(profileId: string): Promise<string | null> {
  const { data, error } = await admin.rpc("account_login_block", {
    p_user: profileId,
  });
  if (error) {
    if (error.code === "PGRST202" || /could not find the function/i.test(error.message)) {
      return null;
    }
    throw new Error(error.message);
  }
  return typeof data === "string" ? data : null;
}

// Slows phone-number enumeration through check-availability / register.
// Fixed windows counted in Postgres (auth_rate_hit, service role only).
// shortcut: keyed on the first x-forwarded-for hop, which a client can
// prepend to if the edge proxy appends rather than replaces; move to a
// verified client-IP header or a CAPTCHA if abuse shows up in the logs.
// Limits are generous because many phones share one carrier-NAT address.
function clientIp(req: Request): string | null {
  const fwd = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim();
  return fwd || req.headers.get("x-real-ip") || null;
}

// True when the caller is over the limit. A missing function (the migration
// is not applied yet) is treated as "not limited", so deploying this file
// before the database cannot block registration; any other error fails closed.
async function overLimit(bucket: string, max: number, windowSeconds: number): Promise<boolean> {
  const { data, error } = await admin.rpc("auth_rate_hit", {
    p_bucket: bucket,
    p_max: max,
    p_window_seconds: windowSeconds,
  });
  if (error) {
    if (error.code === "PGRST202" || /could not find the function/i.test(error.message)) {
      return false;
    }
    throw new Error(error.message);
  }
  return data === false;
}

/** Nobody signs in with a password; long and mixed enough for any policy. */
const unusablePassword = () => `${crypto.randomUUID()}Aa1!`;

async function proofOf(req: Request) {
  return await phoneProof(req.headers.get("authorization"), async (jwt) => {
    const { data, error } = await admin.auth.getUser(jwt);
    return error ? null : data.user;
  });
}

function rateLimited(retryAfter: number) {
  return json({ error: "rate_limited", retryAfter }, 429);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405, headers: CORS_HEADERS });
  }

  // deno-lint-ignore no-explicit-any
  let body: any;
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid JSON body" }, 400);
  }

  const action = body.action as string;
  const ip = clientIp(req);

  try {
    switch (action) {
      case "check-availability": {
        const { phone } = body;
        if (ip && await overLimit(`avail:ip:${ip}`, 60, 600)) return rateLimited(600);
        const { data, error } = await admin.rpc("check_availability", {
          p_phone: phone ?? "",
        });
        if (error) throw error;
        const row = Array.isArray(data) ? data[0] : data;
        return json({ phoneExists: !!row?.phone_exists });
      }

      case "register": {
        // The number comes from the proven session, never from the body.
        const proof = await proofOf(req);
        if (!proof) return json({ error: "code_expired" }, 401);
        const { user, phone } = proof;
        const { pin, name } = body;
        if (!pin || !name) return json({ error: "missing required fields" }, 400);
        const problem = pinProblem(pin);
        if (problem) return json({ error: problem }, 400);
        if (ip && await overLimit(`reg:ip:${ip}`, 20, 3600)) return rateLimited(3600);
        const { data: taken, error: takenError } = await admin.rpc(
          "check_availability",
          { p_phone: phone },
        );
        // Never treat "could not ask" as "not taken".
        if (takenError) throw new Error(takenError.message);
        const takenRow = Array.isArray(taken) ? taken[0] : taken;
        if (takenRow?.phone_exists) {
          return json({ error: "phone already registered" }, 409);
        }
        // PIN sign-in mints its session through this address (mintSession).
        // Anyone may have started a sign-up on this number at Auth's public
        // endpoint with a password of their own. Replacing email and password
        // before the profile exists shuts them out; Auth also ends every
        // session of the user, so a failure after this needs a new code.
        const email = `u-${crypto.randomUUID()}@raghif.internal`;
        const { error: claimError } = await admin.auth.admin.updateUserById(
          user.id,
          { email, email_confirm: true, password: unusablePassword() },
        );
        if (claimError) throw new Error(claimError.message);
        // Role is never taken from client input: self-registration is always
        // 'buyer'.
        const { data: profile, error: profileError } = await admin.rpc(
          "create_profile",
          {
            p_id: user.id,
            p_phone: phone,
            p_pin: pin,
            p_name: name,
            p_verification_status: "verified",
          },
        );
        if (profileError || !hasId(profile)) {
          throw new Error(profileError?.message ?? "failed to create profile");
        }
        const session = await mintSession(email);
        return json({
          accessToken: session.access_token,
          refreshToken: session.refresh_token,
          profile: profileResponse(profile),
        });
      }

      // Sets a new PIN and ends every session, this one included; the app then
      // signs in with it through login-pin.
      case "pin-reset": {
        const proof = await proofOf(req);
        if (!proof) return json({ error: "code_expired" }, 401);
        const problem = pinProblem(body.pin);
        if (problem) return json({ error: problem }, 400);
        const blocked = await loginBlock(proof.user.id);
        if (blocked) return json({ error: blocked }, 403);
        const { error } = await admin.rpc("admin_set_pin", {
          p_user: proof.user.id,
          p_pin: body.pin,
        });
        if (error) {
          if (/user not found/.test(error.message)) return json({ error: "phone_not_found" }, 404);
          throw new Error(error.message);
        }
        // Whoever held an open session could have set a password through Auth.
        // Replacing it also ends every session.
        const { error: closeError } = await admin.auth.admin.updateUserById(
          proof.user.id,
          { password: unusablePassword() },
        );
        if (closeError) throw new Error(closeError.message);
        return json({ ok: true });
      }

      case "login-pin": {
        const { phone, pin } = body;
        if (!phone || !pin) {
          return json({ error: "missing required fields" }, 400);
        }
        const { data: attempt, error } = await admin.rpc("login_attempt", {
          p_phone: phone,
          p_pin: pin,
        });
        if (error) throw new Error(error.message);
        if (attempt?.result === "locked") {
          return json(
            { error: "login_locked", retryAfter: attempt.retry_after ?? 900 },
            429,
          );
        }
        const profile = attempt?.profile;
        if (attempt?.result !== "ok" || !hasId(profile)) {
          return json({ error: "invalid credentials" }, 401);
        }
        const blocked = await loginBlock(profile.id);
        if (blocked) return json({ error: blocked }, 403);
        const email = await emailOf(profile.id);
        const session = await mintSession(email);
        return json({
          accessToken: session.access_token,
          refreshToken: session.refresh_token,
          profile: profileResponse(profile),
        });
      }

      case "otp-request":
      case "otp-confirm":
        return json({ error: "code sign-in is disabled" }, 410);

      default:
        return json({ error: `unknown action: ${action}` }, 400);
    }
  } catch (err) {
    // Details go to the function log, never to the caller.
    console.error(err);
    return json({ error: "internal error" }, 500);
  }
});
