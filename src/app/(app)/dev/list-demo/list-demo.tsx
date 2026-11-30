"use client";

import { useEffect, useState } from "react";
import { useSearchParams } from "next/navigation";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { adToBs, formatBs } from "@/lib/dates-bs";
import { formatCount } from "@/lib/format";
import { formatRs } from "@/lib/money";
import { cn } from "@/lib/cn";

type Row = { id: number; entryDate: string; party: string; amountPaisa: string };
type ListBody = {
  data: { rows: Row[]; total: number; totals: { amountPaisa: string }; nextCursor: string | null };
};
type Mode = "offset" | "keyset";

const COLUMNS: Column<Row>[] = [
  { key: "id", header: "No.", numeric: true, cell: (row) => row.id },
  { key: "date", header: "Date (BS)", cell: (row) => formatBs(adToBs(row.entryDate)) },
  { key: "party", header: "Party", primary: true, cell: (row) => row.party },
  {
    key: "amount",
    header: "Amount",
    numeric: true,
    cell: (row) => formatRs(BigInt(row.amountPaisa)),
  },
];

export function ListDemo() {
  const { params, update } = useListParams();
  const mode: Mode = useSearchParams().get("mode") === "keyset" ? "keyset" : "offset";
  const [body, setBody] = useState<ListBody | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [elapsedMs, setElapsedMs] = useState<number | null>(null);
  const [retry, setRetry] = useState(0);
  const [party, setParty] = useState<AsyncOption | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ from: params.from, to: params.to, mode });
    if (params.q) query.set("q", params.q);
    if (mode === "offset") {
      query.set("page", String(params.page));
      query.set("pageSize", String(params.pageSize));
    } else {
      query.set("limit", String(params.pageSize));
      if (params.cursor) query.set("cursor", params.cursor);
    }
    const started = performance.now();
    setStatus("loading");
    fetch(`/api/dev/demo-entries?${query.toString()}`, { signal: controller.signal })
      .then(async (response) => {
        if (!response.ok) throw new Error(String(response.status));
        setBody((await response.json()) as ListBody);
        setElapsedMs(Math.round(performance.now() - started));
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [params.from, params.to, params.q, params.page, params.pageSize, params.cursor, mode, retry]);

  const data = body?.data;
  return (
    <div>
      <h1 className="mb-3 text-xl font-semibold">List demo</h1>
      <div className="mb-3 flex flex-wrap items-end gap-3">
        <div className="w-full sm:w-72">
          <AsyncSelect
            label="Find party (async select)"
            endpoint="/api/dev/demo-parties"
            value={party}
            onChange={setParty}
          />
        </div>
        <div role="group" aria-label="Paging mode" className="flex gap-1">
          {(["offset", "keyset"] as const).map((option) => (
            <button
              key={option}
              type="button"
              aria-pressed={mode === option}
              onClick={() => update({ mode: option })}
              className={cn(
                "h-8 rounded border px-2 text-sm",
                mode === option
                  ? "border-primary bg-primary-soft text-primary"
                  : "border-line bg-surface hover:bg-bg",
              )}
            >
              {option === "offset" ? "Pages" : "Keyset"}
            </button>
          ))}
        </div>
      </div>

      <ReportToolbar searchPlaceholder="Search party" />

      <DataTable
        caption="Demo entries"
        columns={COLUMNS}
        rows={data?.rows ?? []}
        rowKey={(row) => String(row.id)}
        status={status === "loading" && !data ? "loading" : status === "error" ? "error" : "ready"}
        onRetry={() => setRetry((count) => count + 1)}
        emptyMessage="No entries in this range."
        footer={
          data && (
            <div className="flex flex-col gap-2">
              <div className="flex flex-wrap justify-between gap-2 text-sm">
                <span className="text-ink-muted">
                  {formatCount(data.total)} {data.total === 1 ? "entry" : "entries"} in range
                  {elapsedMs !== null && ` · loaded in ${elapsedMs} ms`}
                </span>
                <span className="font-semibold tabular-nums">
                  Total {formatRs(BigInt(data.totals.amountPaisa))}
                </span>
              </div>
              {mode === "offset" ? (
                <Pager
                  mode="offset"
                  page={params.page}
                  pageSize={params.pageSize}
                  total={data.total}
                  onPageChange={(page) => update({ page })}
                  onPageSizeChange={(pageSize) => update({ pageSize })}
                />
              ) : (
                <Pager
                  mode="keyset"
                  shown={data.rows.length}
                  total={data.total}
                  pageSize={params.pageSize}
                  isFirst={!params.cursor}
                  hasNext={Boolean(data.nextCursor)}
                  onNext={() => update({ cursor: data.nextCursor })}
                  onFirst={() => update({ cursor: null })}
                  onPageSizeChange={(pageSize) => update({ pageSize })}
                />
              )}
            </div>
          )
        }
      />
    </div>
  );
}
