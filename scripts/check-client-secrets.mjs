#!/usr/bin/env node
// T7.4 (SECURITY §5, §10 "No service-role key in client bundle"): after `pnpm build`, no
// file the browser downloads (.next/static) may contain a server-only secret value (when set
// in this shell), a service_role token, or the service-role key's variable name (a sign that
// the admin client src/lib/supabase/admin.ts was bundled; other names may appear in help text). Run with the real environment
// on the server after a production build:   pnpm build && pnpm check:secrets
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";

export const SERVER_ONLY = [
  "SUPABASE_SERVICE_ROLE_KEY",
  "SMS_ENCRYPTION_KEY",
  "SMS_CRON_SECRET",
  "MAINTENANCE_CRON_SECRET",
  "CRON_SECRET",
  "SEED_DEMO_PASSWORD",
  "BACKUP_DATABASE_URL",
  "BACKUP_S3_SECRET",
  "AWS_SECRET_ACCESS_KEY",
  "BREAK_GLASS_SERVICE_ROLE_KEY",
  "FIRST_OWNER_SERVICE_ROLE_KEY",
];

function files(dir) {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? files(path) : [path];
  });
}

/** Names and values (8+ characters) of server-only secrets found in the given texts. */
export function findSecrets(texts, env) {
  const needles = [
    ...["SUPABASE_SERVICE_ROLE_KEY", "BREAK_GLASS_SERVICE_ROLE_KEY", "FIRST_OWNER_SERVICE_ROLE_KEY"].map((name) => ({ label: name, text: name })),
    ...SERVER_ONLY.filter((name) => env[name] && env[name].length >= 8).map((name) => ({
      label: `value of ${name}`,
      text: env[name],
    })),
  ];
  needles.push({ label: "a service_role JWT", text: '"role":"service_role"' });
  const hits = [];
  for (const [file, text] of texts) {
    for (const needle of needles) if (text.includes(needle.text)) hits.push(`${needle.label} in ${file}`);
  }
  return hits;
}

function main() {
  const list = files(".next/static").filter((file) => /\.(js|css|json|map|html)$/.test(file));
  const texts = list.map((file) => [file, readFileSync(file, "utf8")]);
  // A JWT payload is base64: also look for the decoded service_role claim.
  const decoded = texts.flatMap(([file, text]) =>
    (text.match(/eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}/g) ?? []).map((token) => [
      `${file} (decoded token)`,
      Buffer.from(token.split(".")[1], "base64url").toString("utf8").replace(/\s/g, ""),
    ]),
  );
  const hits = findSecrets([...texts, ...decoded], process.env);
  if (hits.length) {
    console.error(`Server-only secrets in the browser bundle:\n- ${hits.join("\n- ")}`);
    process.exit(1);
  }
  console.info(`No server-only secret in ${list.length} browser files (.next/static).`);
}

if (process.argv[1] && process.argv[1].endsWith("check-client-secrets.mjs")) main();
