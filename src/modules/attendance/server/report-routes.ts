import { NextResponse } from "next/server";
import { toCsv } from "@/lib/csv";
import { MAX_PAGE_SIZE } from "@/lib/paging";
import { NO_STORE, read } from "./db";

/** Export cap: 50 pages of 100 rows, read in chunks (D-047: never one unbounded query). */
const EXPORT_PAGES = 50;

type Paged<Row> = { total: number; rows: Row[] };

/** Reads every page of a paged report function (for CSV export). */
export async function readAllPages<Row>(fn: string, args: Record<string, unknown>): Promise<Row[]> {
  const rows: Row[] = [];
  for (let page = 0; page < EXPORT_PAGES; page += 1) {
    const data = await read<Paged<Row>>(fn, {
      ...args,
      p_limit: MAX_PAGE_SIZE,
      p_offset: page * MAX_PAGE_SIZE,
    });
    rows.push(...data.rows);
    if (data.rows.length < MAX_PAGE_SIZE || rows.length >= data.total) break;
  }
  return rows;
}

export function csvResponse(name: string, lines: (string | number | null | undefined)[][]) {
  return new NextResponse(toCsv(lines), {
    headers: {
      ...NO_STORE,
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="${name}.csv"`,
    },
  });
}
