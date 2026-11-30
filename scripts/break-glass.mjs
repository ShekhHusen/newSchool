#!/usr/bin/env node
// T7.4 break-glass (D-142, SECURITY §2, docs/BREAK-GLASS.md). Run by the maintainer ONLY
// after the identity check in the runbook, when no Owner of the school can sign in.
//   node scripts/break-glass.mjs --username <owner> --reference <ticket> --reason "<why>"         # check only
//   node scripts/break-glass.mjs --username <owner> --reference <ticket> --reason "<why>" --yes   # do it
// Env (maintainer's machine only, never committed, never on the school's server):
//   BREAK_GLASS_SUPABASE_URL, BREAK_GLASS_SERVICE_ROLE_KEY.
// Does: checks the account is an active Owner (nothing changed yet), removes its
// authenticators, sets a temporary password, and records it (must change the password at
// the next sign-in, login lock lifted, audit "break_glass" with the reference and reason).
// Prints the temporary password once; give it to the Owner by phone, never by SMS or chat.
import { randomInt } from "node:crypto";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789"; // no 0/O, 1/l/I

/** 16 characters in four groups, e.g. "Kp7x-Qm2c-Hr9t-Wd4n" (19 with dashes). */
export function temporaryPassword(pick = randomInt) {
  const groups = [];
  for (let group = 0; group < 4; group += 1) {
    let text = "";
    for (let index = 0; index < 4; index += 1) text += ALPHABET[pick(ALPHABET.length)];
    groups.push(text);
  }
  return groups.join("-");
}

export function parseArgs(argv) {
  const value = (name) => {
    const index = argv.indexOf(name);
    return index >= 0 ? argv[index + 1] : undefined;
  };
  const args = {
    username: value("--username")?.trim().toLowerCase(),
    reference: value("--reference")?.trim(),
    reason: value("--reason")?.trim(),
    yes: argv.includes("--yes"),
  };
  const problems = [];
  if (!args.username) problems.push("--username is required");
  if (!args.reference || args.reference.length < 3) problems.push("--reference (3+ characters) is required");
  if (!args.reason || args.reason.length < 10) problems.push("--reason (10+ characters) is required");
  return { args, problems };
}

/**
 * deps: { check(args) → {userId, username}, listFactors(userId) → [{id}], deleteFactor(userId, id),
 *         setPassword(userId, password), record(args, removedFactors) → {unlocked}, password() → string }
 */
export async function runBreakGlass(deps, args) {
  const account = await deps.check(args); // throws when not an active Owner: nothing touched
  if (!args.yes) return { done: false, account };
  const factors = await deps.listFactors(account.userId);
  for (const factor of factors) await deps.deleteFactor(account.userId, factor.id);
  const password = deps.password();
  await deps.setPassword(account.userId, password);
  const recorded = await deps.record(args, factors.length);
  return { done: true, account, removedFactors: factors.length, password, unlocked: Boolean(recorded?.unlocked) };
}

async function supabaseDeps(env) {
  const { createClient } = await import("@supabase/supabase-js");
  const admin = createClient(env.BREAK_GLASS_SUPABASE_URL, env.BREAK_GLASS_SERVICE_ROLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const rpc = async (args, removed, checkOnly) => {
    const { data, error } = await admin.rpc("break_glass_record", {
      p_username: args.username,
      p_reference: args.reference,
      p_reason: args.reason,
      p_removed_factors: removed,
      p_check_only: checkOnly,
    });
    if (error) throw new Error(error.message);
    return data;
  };
  return {
    check: (args) => rpc(args, 0, true),
    async listFactors(userId) {
      const { data, error } = await admin.auth.admin.mfa.listFactors({ userId });
      if (error) throw new Error(`list factors: ${error.message}`);
      return data?.factors ?? [];
    },
    async deleteFactor(userId, id) {
      const { error } = await admin.auth.admin.mfa.deleteFactor({ userId, id });
      if (error) throw new Error(`delete factor: ${error.message}`);
    },
    async setPassword(userId, password) {
      const { error } = await admin.auth.admin.updateUserById(userId, { password });
      if (error) throw new Error(`set password: ${error.message}`);
    },
    record: (args, removed) => rpc(args, removed, false),
    password: () => temporaryPassword(),
  };
}

async function main() {
  const { args, problems } = parseArgs(process.argv.slice(2));
  const env = process.env;
  if (!env.BREAK_GLASS_SUPABASE_URL || !env.BREAK_GLASS_SERVICE_ROLE_KEY) {
    problems.push("BREAK_GLASS_SUPABASE_URL and BREAK_GLASS_SERVICE_ROLE_KEY must be set");
  }
  if (problems.length) {
    console.error(`Break-glass not started:\n- ${problems.join("\n- ")}`);
    process.exit(2);
  }
  const result = await runBreakGlass(await supabaseDeps(env), args);
  if (!result.done) {
    console.info(`Checked: ${result.account.username} is an active Owner. Nothing changed. Add --yes to reset.`);
    return;
  }
  console.info(
    `Done for ${result.account.username}: ${result.removedFactors} authenticator(s) removed, ` +
      `login lock ${result.unlocked ? "lifted" : "none"}, audited as break_glass (${args.reference}).\n` +
      `Temporary password (tell the Owner by phone, then forget it): ${result.password}\n` +
      `At sign-in they set a new password and a new authenticator.`,
  );
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((cause) => {
    console.error(`Break-glass failed: ${cause instanceof Error ? cause.message : cause}`);
    process.exit(1);
  });
}
