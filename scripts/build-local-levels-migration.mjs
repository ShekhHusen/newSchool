// Usage: pnpm db:local-levels  (reads supabase/data/local-levels.csv)
// Checks the approved list against the official totals, then writes a new migration
// that loads it. Nothing is written when a check fails. Plain Node, no database access.

import { readFileSync, readdirSync, writeFileSync } from "node:fs";
import { checkLocalLevels, localLevelsSql, parseCsv } from "./local-levels.mjs";

const CSV = "supabase/data/local-levels.csv";
const T16 = "supabase/migrations/20261126080000_academic_structure.sql";

const districts = Object.fromEntries(
  [...readFileSync(T16, "utf8").matchAll(/\((\d+), (\d), '([^']+)'\)/g)].map(
    ([, id, province, name]) => [name, { id: Number(id), provinceId: Number(province) }],
  ),
);
let text;
try {
  text = readFileSync(CSV, "utf8");
} catch {
  console.error(`No ${CSV}. Review supabase/data/local-levels.draft.csv, keep only correct rows`);
  console.error("(columns district,name,kind) and save it as local-levels.csv.");
  process.exit(1);
}
const rows = parseCsv(text).map(({ district, name, kind }) => ({ district, name, kind }));
const problems = checkLocalLevels(rows, districts);
if (problems.length > 0) {
  console.error(`The list is not ready (${problems.length} problems):`);
  for (const problem of problems.slice(0, 40)) console.error(`- ${problem}`);
  process.exit(2);
}
if (readdirSync("supabase/migrations").some((name) => name.endsWith("_local_levels_data.sql"))) {
  console.error(
    "A local levels data migration already exists. Add corrections as a new migration.",
  );
  process.exit(3);
}
const stamp = new Date().toISOString().replace(/\D/g, "").slice(0, 14);
const file = `supabase/migrations/${stamp}_local_levels_data.sql`;
writeFileSync(
  file,
  `-- 753 local levels approved by the owner from ${CSV} (D-080).\n${localLevelsSql(rows, districts)}`,
);
console.log(`Wrote ${file}. Run pnpm db:push to load it.`);
