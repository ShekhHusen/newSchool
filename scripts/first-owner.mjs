#!/usr/bin/env node
// T7.7 production bootstrap (D-145, docs/GO-LIVE.md §1). The maintainer runs it ONCE on an
// EMPTY production project to make the school and its first Owner:
//   node scripts/first-owner.mjs --school "<school name>" --username <owner> --name "<full name>" \
//     --email <owner email> [--address "..."] [--phone "..."] [--school-email ...]          # shows the plan
//   ... --yes                                                                                # does it
// Env (maintainer's computer only, never committed): FIRST_OWNER_SUPABASE_URL,
// FIRST_OWNER_SERVICE_ROLE_KEY. The database refuses when any school exists, so the
// development project (demo school) or a second run cannot be touched. Prints the temporary
// password once: give it to the Owner in person; at sign-in they set their own and enrol
// two-factor. The second Owner is then added in Account Access.
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { temporaryPassword } from "./break-glass.mjs";

export function parseArgs(argv) {
  const value = (name) => {
    const index = argv.indexOf(name);
    return index >= 0 ? argv[index + 1]?.trim() : undefined;
  };
  const args = {
    school: value("--school"),
    username: value("--username")?.toLowerCase(),
    name: value("--name"),
    email: value("--email")?.toLowerCase(),
    address: value("--address"),
    phone: value("--phone"),
    schoolEmail: value("--school-email")?.toLowerCase(),
    yes: argv.includes("--yes"),
  };
  const problems = [];
  if (!args.school || args.school.length < 3) problems.push("--school (the school's real name) is required");
  if (!args.username || !/^[a-z0-9][a-z0-9._-]{1,49}$/.test(args.username)) problems.push("--username (a-z, 0-9, . _ -) is required");
  if (!args.name) problems.push("--name (the Owner's full name) is required");
  if (!args.email || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(args.email) || args.email.endsWith("@demo.school")) {
    problems.push("--email (the Owner's real email) is required");
  }
  return { args, problems };
}

/**
 * deps: { createLogin({email, password, username, name}) → userId, deleteLogin(userId),
 *         bootstrap(args, userId) → {schoolId}, password() → string }
 */
export async function runFirstOwner(deps, args) {
  if (!args.yes) return { done: false };
  const password = deps.password();
  const userId = await deps.createLogin({ email: args.email, password, username: args.username, name: args.name });
  try {
    const result = await deps.bootstrap(args, userId);
    return { done: true, userId, schoolId: result.schoolId, password };
  } catch (cause) {
    await deps.deleteLogin(userId); // leave nothing behind when the database refuses
    throw cause;
  }
}

async function supabaseDeps(env) {
  const { createClient } = await import("@supabase/supabase-js");
  const admin = createClient(env.FIRST_OWNER_SUPABASE_URL, env.FIRST_OWNER_SERVICE_ROLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  return {
    async createLogin({ email, password, username, name }) {
      const { data, error } = await admin.auth.admin.createUser({
        email,
        password,
        email_confirm: true,
        user_metadata: { username, display_name: name },
      });
      if (error || !data.user) throw new Error(`create login: ${error?.message ?? "no user"}`);
      return data.user.id;
    },
    async deleteLogin(userId) {
      await admin.auth.admin.deleteUser(userId);
    },
    async bootstrap(args, userId) {
      const { data, error } = await admin.rpc("bootstrap_school", {
        p_owner_user: userId,
        p_owner_username: args.username,
        p_owner_full_name: args.name,
        p_owner_email: args.email,
        p_school_name: args.school,
        p_address: args.address ?? null,
        p_phone: args.phone ?? null,
        p_school_email: args.schoolEmail ?? null,
      });
      if (error) throw new Error(error.message);
      return data;
    },
    password: () => temporaryPassword(),
  };
}

async function main() {
  const { args, problems } = parseArgs(process.argv.slice(2));
  if (!process.env.FIRST_OWNER_SUPABASE_URL || !process.env.FIRST_OWNER_SERVICE_ROLE_KEY) {
    problems.push("FIRST_OWNER_SUPABASE_URL and FIRST_OWNER_SERVICE_ROLE_KEY must be set");
  }
  if (problems.length) {
    console.error(`Not started:\n- ${problems.join("\n- ")}`);
    process.exit(2);
  }
  if (!args.yes) {
    console.info(
      `Plan: school "${args.school}", Owner ${args.username} (${args.name}, ${args.email}). ` +
        "Nothing changed. Add --yes on the EMPTY production project.",
    );
    return;
  }
  const result = await runFirstOwner(await supabaseDeps(process.env), args);
  console.info(
    `Done: school ${result.schoolId}, Owner ${args.username}.\n` +
      `Temporary password (give it in person, then forget it): ${result.password}\n` +
      "At the first sign-in the Owner sets a new password and scans the two-factor QR code.",
  );
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((cause) => {
    console.error(`First Owner failed: ${cause instanceof Error ? cause.message : cause}`);
    process.exit(1);
  });
}
