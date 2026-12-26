// Run:  node --experimental-strip-types --test "supabase/functions/**/*.test.ts"
import test from "node:test";
import assert from "node:assert/strict";
import { type AuthUser, phoneProof } from "./phone_proof.ts";

const NOW = 1798275600;
const user: AuthUser = { id: "u1", phone: "970599111111", phone_confirmed_at: "2026-12-26T09:00:00Z" };
const bearer = (amr: unknown) =>
  "Bearer h." + Buffer.from(JSON.stringify({ sub: "u1", amr })).toString("base64url") + ".s";
const otp = (age: number) => bearer([{ method: "otp", timestamp: NOW - age }]);
const proof = (auth: string | null, u: AuthUser | null = user) => phoneProof(auth, async () => u, NOW * 1000);

test("a fresh code session proves the phone", async () => {
  assert.deepEqual(await proof(otp(30)), { user, phone: "0599111111" });
});

test("nothing else does", async () => {
  assert.equal(await proof(null), null);
  assert.equal(await proof("Bearer anon-key"), null);
  assert.equal(await proof(otp(601)), null, "old session");
  assert.equal(await proof(bearer([{ method: "password", timestamp: NOW }])), null, "no code entered");
  assert.equal(await proof(otp(30), null), null, "token Auth does not accept");
  assert.equal(await proof(otp(30), { ...user, phone_confirmed_at: undefined }), null, "unconfirmed");
  assert.equal(await proof(otp(30), { ...user, phone: "15551234567" }), null, "foreign number");
});
