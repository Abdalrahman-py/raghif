// Proof that the caller just typed a code texted to their phone: a session
// Supabase Auth issued for that code. Used by `register` and `pin-reset`.

export interface AuthUser {
  id: string;
  email?: string;
  phone?: string;
  phone_confirmed_at?: string;
}

/** The account's number as the app writes it (05XXXXXXXX), or null. */
function localPhone(user: AuthUser): string | null {
  const m = /^\+?970(5[69][0-9]{7})$/.exec(user.phone ?? "");
  return m && user.phone_confirmed_at ? "0" + m[1] : null;
}

/** When this session's one-time code was entered, in seconds, or 0. */
function otpTime(jwt: string): number {
  try {
    const part = jwt.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    // deno-lint-ignore no-explicit-any
    const amr: any[] = JSON.parse(atob(part)).amr ?? [];
    return Math.max(0, ...amr.filter((a) => a?.method === "otp").map((a) => Number(a.timestamp) || 0));
  } catch {
    return 0;
  }
}

/**
 * Who the caller proved to be, or null. `getUser` must validate the token with
 * Auth; only then are its claims trusted. The code must be at most 10 minutes
 * old, so an old open session cannot replace the PIN. (A PIN sign-in also counts
 * for 10 minutes: whoever has that session typed the PIN moments ago.)
 */
export async function phoneProof(
  authorization: string | null,
  getUser: (jwt: string) => Promise<AuthUser | null>,
  nowMs = Date.now(),
): Promise<{ user: AuthUser; phone: string } | null> {
  const jwt = authorization?.replace(/^Bearer /i, "") ?? "";
  if (!jwt || nowMs / 1000 - otpTime(jwt) > 600) return null;
  const user = await getUser(jwt);
  const phone = user && localPhone(user);
  return phone ? { user, phone } : null;
}
