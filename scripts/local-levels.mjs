// Local levels (municipalities and rural municipalities) for the address lookups (T1.6,
// D-080). The approved list lives in supabase/data/local-levels.csv (district, name,
// kind). `pnpm db:local-levels` checks it against the official totals and writes a data
// migration. A draft from three public packages is in supabase/data/local-levels.draft.csv.

export const KINDS = ["metropolitan", "sub_metropolitan", "municipality", "rural_municipality"];

/** Official totals (MoFAGA, 2017 restructuring): 753 local levels. */
export const OFFICIAL = {
  total: 753,
  byKind: { metropolitan: 6, sub_metropolitan: 11, municipality: 276, rural_municipality: 460 },
  /** Province id -> local levels. */
  byProvince: { 1: 137, 2: 136, 3: 119, 4: 85, 5: 109, 6: 79, 7: 88 },
};

/** Minimal CSV reader for our own files (comma-separated, optional double quotes). */
export function parseCsv(text) {
  const lines = text
    .replace(/\r/g, "")
    .split("\n")
    .filter((line) => line.trim() !== "");
  const split = (line) =>
    [...line.matchAll(/(?:^|,)(?:"((?:[^"]|"")*)"|([^,]*))/g)].map((m) =>
      (m[1] !== undefined ? m[1].replace(/""/g, '"') : m[2]).trim(),
    );
  const [header, ...rest] = lines.map(split);
  return rest.map((cells) => Object.fromEntries(header.map((key, i) => [key, cells[i] ?? ""])));
}

/**
 * Checks the approved rows. `districts` maps district name -> { id, provinceId } from the
 * seeded table. Returns a list of plain-English problems (empty = ready).
 */
export function checkLocalLevels(rows, districts, official = OFFICIAL) {
  const problems = [];
  const seen = new Set();
  const byKind = Object.fromEntries(KINDS.map((kind) => [kind, 0]));
  const byProvince = {};
  rows.forEach((row, index) => {
    const line = index + 2;
    const district = districts[row.district];
    if (!district) problems.push(`Line ${line}: unknown district "${row.district}".`);
    if (!row.name || /[^\x20-\x7e]/.test(row.name))
      problems.push(`Line ${line}: name must be English text.`);
    if (!KINDS.includes(row.kind))
      problems.push(`Line ${line}: kind "${row.kind}" is not one of ${KINDS.join(", ")}.`);
    const key = `${row.district}|${row.name.toLowerCase()}`;
    if (seen.has(key))
      problems.push(`Line ${line}: "${row.name}" appears twice in ${row.district}.`);
    seen.add(key);
    if (KINDS.includes(row.kind)) byKind[row.kind] += 1;
    if (district) byProvince[district.provinceId] = (byProvince[district.provinceId] ?? 0) + 1;
  });
  if (rows.length !== official.total)
    problems.push(`Found ${rows.length} rows; the official list has ${official.total}.`);
  for (const kind of KINDS) {
    if (byKind[kind] !== official.byKind[kind]) {
      problems.push(`${kind}: ${byKind[kind]} rows; official ${official.byKind[kind]}.`);
    }
  }
  for (const [province, count] of Object.entries(official.byProvince)) {
    if ((byProvince[province] ?? 0) !== count) {
      problems.push(`Province ${province}: ${byProvince[province] ?? 0} rows; official ${count}.`);
    }
  }
  return problems;
}

/** Insert statement for the data migration; ids follow district id, then name. */
export function localLevelsSql(rows, districts) {
  const sorted = [...rows].sort(
    (a, b) => districts[a.district].id - districts[b.district].id || a.name.localeCompare(b.name),
  );
  const quote = (text) => `'${text.replace(/'/g, "''")}'`;
  const values = sorted.map(
    (row, index) =>
      `  (${index + 1}, ${districts[row.district].id}, ${quote(row.name)}, '${row.kind}')`,
  );
  return `insert into public.municipalities (id, district_id, name, kind) values\n${values.join(",\n")};\n`;
}
