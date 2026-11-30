import { createAdminSupabase } from "@/lib/supabase/admin";
import { decodeCursor, encodeCursor, LOOKUP_LIMIT, offsetFor } from "@/lib/paging";
import { demoRpcResultSchema, type DemoListQuery, type DemoRow } from "../schemas";

// Demo window: the generated rows span fiscal year 2083 (D-066).
const DEMO_FROM = "2026-04-14";
const DEMO_TO = "2027-04-13";

export type DemoListResult = {
  rows: DemoRow[];
  total: number;
  totalPaisa: string;
  nextCursor: string | null;
};

type DemoArgs = {
  from: string;
  to: string;
  q?: string;
  limit: number;
  offset?: number;
  after?: { date: string; id: number } | null;
};

async function callDemo(args: DemoArgs) {
  // Service role: the function is not granted to anon or authenticated users.
  const supabase = createAdminSupabase();
  const { data, error } = await supabase.rpc("dev_demo_entries", {
    p_from: args.from,
    p_to: args.to,
    p_q: args.q || undefined,
    p_limit: args.limit,
    p_offset: args.offset ?? 0,
    p_after_date: args.after?.date,
    p_after_id: args.after?.id,
  });
  if (error) throw new Error(error.message);
  return demoRpcResultSchema.parse(data);
}

/** One page of the demo list plus totals over the whole filter (D-047). */
export async function listDemoEntries(query: DemoListQuery): Promise<DemoListResult> {
  const keyset = query.mode === "keyset";
  const after = keyset && query.cursor ? decodeCursor(query.cursor) : null;
  if (keyset && query.cursor && !after) throw new RangeError("Invalid cursor.");
  const limit = keyset ? query.limit : query.pageSize;

  const result = await callDemo({
    from: query.from,
    to: query.to,
    q: query.q,
    limit,
    offset: keyset ? 0 : offsetFor(query.page, query.pageSize),
    after,
  });
  const rows = result.rows.map((row) => ({
    id: row.id,
    entryDate: row.entry_date,
    party: row.party,
    amountPaisa: row.amount_paisa,
  }));
  const last = rows[rows.length - 1];
  const hasMore = keyset && last !== undefined && rows.length === limit;
  return {
    rows,
    total: result.total,
    totalPaisa: result.total_paisa,
    nextCursor: hasMore ? encodeCursor({ date: last.entryDate, id: last.id }) : null,
  };
}

/** At most 20 parties matching q, for AsyncSelect (D-047). */
export async function lookupDemoParties(q: string) {
  const result = await callDemo({ from: DEMO_FROM, to: DEMO_TO, q, limit: LOOKUP_LIMIT });
  return result.rows.map((row) => ({ value: String(row.id), label: row.party }));
}
