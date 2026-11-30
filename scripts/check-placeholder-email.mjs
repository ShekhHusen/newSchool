// Checks on the linked hosted dev project that Supabase Auth accepts the placeholder
// login address for users without an email (D-074) and that such a user can sign in.
// Run with `pnpm check:auth-placeholder` (it loads .env.local). It creates one
// temporary login, signs in, and deletes it again. Prints no keys or passwords.

import { randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { createClient } from "@supabase/supabase-js";
import { checkSeedEnv } from "./demo-users.mjs";
import { placeholderEmail } from "./placeholder-email.mjs";

function readLinkedRef() {
  try {
    return readFileSync("supabase/.temp/project-ref", "utf8").trim() || null;
  } catch {
    return null;
  }
}

async function main() {
  // The seed's checks: dev project only, linked ref matches .env.local, never production.
  const env = {
    ...process.env,
    SEED_DEMO_PASSWORD: process.env.SEED_DEMO_PASSWORD ?? "x".repeat(12),
  };
  const { url, serviceKey } = checkSeedEnv(env, readLinkedRef());
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!anonKey) throw new Error("NEXT_PUBLIC_SUPABASE_ANON_KEY is missing in .env.local.");

  const options = { auth: { persistSession: false, autoRefreshToken: false } };
  const admin = createClient(url, serviceKey, options);
  const anon = createClient(url, anonKey, options);

  const username = `zz-check-${randomBytes(3).toString("hex")}`;
  const email = placeholderEmail(username, "d0000000-0000-4000-8000-000000000001");
  const password = `${randomBytes(12).toString("base64url")}-Aa9`;
  console.log(`Login address under test: ${email}`);

  const created = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (created.error || !created.data.user) {
    console.log(`RESULT: REFUSED. Supabase did not accept the .invalid address.`);
    console.log(
      `Supabase said: ${created.error?.code ?? "?"} - ${created.error?.message ?? "no user"}`,
    );
    process.exitCode = 2;
    return;
  }
  const userId = created.data.user.id;
  try {
    const signIn = await anon.auth.signInWithPassword({ email, password });
    if (signIn.error) {
      console.log("RESULT: CREATED BUT SIGN-IN FAILED.");
      console.log(`Supabase said: ${signIn.error.code ?? "?"} - ${signIn.error.message}`);
      process.exitCode = 3;
      return;
    }
    console.log(
      "RESULT: PASS. Supabase accepted the .invalid login address and the user signed in.",
    );
  } finally {
    const removed = await admin.auth.admin.deleteUser(userId);
    console.log(
      removed.error
        ? `Cleanup failed, delete ${email} in the dashboard.`
        : "Temporary login deleted.",
    );
  }
}

main().catch((cause) => {
  console.error(`Check failed: ${cause instanceof Error ? cause.message : String(cause)}`);
  process.exit(1);
});
