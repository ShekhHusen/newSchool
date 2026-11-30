import type { SupabaseClient } from "@supabase/supabase-js";
import { MAX_PAGE_SIZE } from "@/lib/paging";
import { todayAd } from "@/lib/dates-bs";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { ruleError } from "@/lib/supabase/rule-error";
import { reader } from "@/modules/money/server/money";
import type { Actor } from "@/modules/auth/server/require-role";
import type { ReportDef, Row } from "../registry";
import { CSV_PART_ROWS } from "../schemas";

export type ReportPage = {
  total: number;
  totals: Record<string, unknown>;
  rows: Row[];
  meta?: Record<string, unknown>;
};

const words = {
  notFound: "Choose the student or employee of this report.",
  forbidden: "You do not have permission to see this report.",
};

/** One page of a report through the signed-in user's client (school and role checked inside). */
export async function readReport(
  report: ReportDef,
  range: { from: string; to: string },
  filter: Record<string, string>,
  limit: number,
  offset: number,
): Promise<ReportPage> {
  const client = (await reader()) as SupabaseClient;
  const { data, error } = await client.rpc(report.fn, {
    p_from: range.from,
    p_to: range.to,
    p_filter: filter,
    p_limit: limit,
    p_offset: offset,
  });
  if (error) throw ruleError(error, words);
  const page = (data ?? {}) as Partial<ReportPage>;
  return {
    total: page.total ?? 0,
    totals: page.totals ?? {},
    rows: page.rows ?? [],
    meta: page.meta,
  };
}

/** One CSV part (at most 1,000 rows) read 100 at a time; never one unbounded query. */
export async function readCsvPart(
  report: ReportDef,
  range: { from: string; to: string },
  filter: Record<string, string>,
  part: number,
): Promise<ReportPage> {
  const start = (part - 1) * CSV_PART_ROWS;
  const first = await readReport(report, range, filter, MAX_PAGE_SIZE, start);
  const rows = [...first.rows];
  while (rows.length < CSV_PART_ROWS && start + rows.length < first.total) {
    const next = await readReport(report, range, filter, MAX_PAGE_SIZE, start + rows.length);
    if (next.rows.length === 0) break;
    rows.push(...next.rows);
  }
  return { ...first, rows: rows.slice(0, CSV_PART_ROWS) };
}

/** Audit of every CSV part (who, report, filter, part, rows); the database checks the role. */
export async function logExport(
  actor: Actor,
  report: ReportDef,
  filter: Record<string, string>,
  part: number,
  rows: number,
): Promise<void> {
  const admin = createAdminSupabase() as unknown as SupabaseClient;
  const { error } = await admin.rpc("report_export_log", {
    p_actor: actor.userId,
    p_report: report.name,
    p_filter: filter,
    p_part: part,
    p_rows: rows,
    p_ip: actor.ip,
  });
  if (error) throw ruleError(error, words);
}

/** The range of a request: opens on Today (D-046). */
export function rangeOf(query: { from?: string; to?: string }) {
  const today = todayAd();
  return { from: query.from ?? today, to: query.to ?? today };
}
