// D-156: asks before anything wipes or seeds the linked project with demo data.
// Used by `pnpm db:reset` (before `supabase db reset --remote`) and by `pnpm db:seed`.
// Shows the linked project ref and the database's answer, then asks the person to type
// the ref. Prints no key or password. Non-interactive runs set SEED_CONFIRM_REF to the ref.

import { readFileSync } from "node:fs";
import { createInterface } from "node:readline/promises";
import { pathToFileURL } from "node:url";
import { createClient } from "@supabase/supabase-js";
import { DEMO_SCHOOL_ID, seedRefusal } from "./demo-users.mjs";

export function readLinkedRef() {
  try {
    return readFileSync("supabase/.temp/project-ref", "utf8").trim() || null;
  } catch {
    return null;
  }
}

async function askDatabase(url, serviceKey) {
  if (!url || !serviceKey) return null;
  const db = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await db.rpc("dev_seed_guard", { p_demo_school: DEMO_SCHOOL_ID });
  return error || !data ? null : data;
}

async function askRef(linkedRef) {
  if (process.env.SEED_CONFIRM_REF) return process.env.SEED_CONFIRM_REF;
  if (!process.stdin.isTTY) return null;
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  try {
    return await rl.question(
      `This writes DEMO data into project ${linkedRef}. Type the project ref to continue: `,
    );
  } finally {
    rl.close();
  }
}

/** Throws with the refusal; returns when the demo seed may run. */
export async function confirmDevProject(env = process.env) {
  const linkedRef = readLinkedRef();
  if (env.NODE_ENV === "production" || !linkedRef) {
    const refusal = seedRefusal({ nodeEnv: env.NODE_ENV, guard: null, linkedRef, typedRef: null });
    throw new Error(refusal ?? "Refused.");
  }
  const guard = await askDatabase(env.NEXT_PUBLIC_SUPABASE_URL, env.SUPABASE_SERVICE_ROLE_KEY);
  console.log(
    `Linked project: ${linkedRef}. Other schools: ${guard ? guard.otherSchools : "?"}. Production flag: ${
      guard ? guard.isProduction : "?"
    }.`,
  );
  const precheck = seedRefusal({ nodeEnv: env.NODE_ENV, guard, linkedRef, typedRef: linkedRef });
  if (precheck) throw new Error(precheck);
  const refusal = seedRefusal({
    nodeEnv: env.NODE_ENV,
    guard,
    linkedRef,
    typedRef: await askRef(linkedRef),
  });
  if (refusal) throw new Error(refusal);
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  confirmDevProject().then(
    () => console.log("Confirmed: development project."),
    (cause) => {
      console.error(cause instanceof Error ? cause.message : String(cause));
      process.exit(1);
    },
  );
}
