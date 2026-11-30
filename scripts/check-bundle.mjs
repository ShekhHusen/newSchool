#!/usr/bin/env node
// T7.2 (D-140, AGENT.md "keep JS per route small"): after `pnpm build`, the first-load
// JavaScript of every page (its chunks plus its layouts', gzip) must stay under the budget,
// so old PCs and slow phones open pages quickly. Prints the heaviest pages.
//   pnpm build && pnpm check:bundle
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { gzipSync } from "node:zlib";

export const BUDGET_KB = 200;

export function pageFiles(pages, page) {
  const parts = page.replace(/\/page$/, "").split("/").filter(Boolean);
  const keys = ["/layout"];
  for (let index = 1; index <= parts.length; index += 1) keys.push(`/${parts.slice(0, index).join("/")}/layout`);
  keys.push(page);
  return [...new Set(keys.flatMap((key) => pages[key] ?? []).filter((file) => file.endsWith(".js")))];
}

function main() {
  const manifest = JSON.parse(readFileSync(".next/app-build-manifest.json", "utf8"));
  const sizes = new Map();
  const gz = (file) => {
    if (!sizes.has(file)) sizes.set(file, gzipSync(readFileSync(join(".next", file))).length);
    return sizes.get(file);
  };
  const rows = Object.keys(manifest.pages)
    .filter((key) => key.endsWith("/page"))
    .map((page) => ({ page, kb: pageFiles(manifest.pages, page).reduce((sum, file) => sum + gz(file), 0) / 1024 }))
    .sort((a, b) => b.kb - a.kb);
  const over = rows.filter((row) => row.kb > BUDGET_KB);
  console.info(`First-load JS (gzip) of ${rows.length} pages; budget ${BUDGET_KB} kB. Heaviest:`);
  for (const row of rows.slice(0, 8)) console.info(`  ${row.kb.toFixed(1).padStart(6)} kB  ${row.page}`);
  if (over.length) {
    console.error(`Over the budget: ${over.map((row) => `${row.page} ${row.kb.toFixed(1)} kB`).join(", ")}`);
    process.exit(1);
  }
}

if (process.argv[1] && process.argv[1].endsWith("check-bundle.mjs")) main();
