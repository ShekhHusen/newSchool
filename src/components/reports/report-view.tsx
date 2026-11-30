"use client";

import { useCallback, useEffect, useState } from "react";
import { useSearchParams } from "next/navigation";
import { DataTable } from "@/components/ui/data-table";
import { EmptyState } from "@/components/ui/empty-state";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { showBs } from "@/app/(app)/people/students/student-labels";
import { reportByName, type Row } from "@/modules/reports/registry";
import { formatCell } from "./format-cell";
import { ReportFilters } from "./report-filters";

type Bank = { name: string; opening_paisa: number; closing_paisa: number };
type Data = {
  total: number;
  totals: Record<string, number>;
  rows: Row[];
  meta?: { banks?: Bank[]; as_of?: string } & Record<string, unknown>;
  from?: string;
  to?: string;
  csvParts?: number;
  needs?: string;
};

/**
 * One report of PRD §8 (D-125): opens on Today with BS presets (fiscal quarters and a
 * custom range), its own filters, server paging, totals over the whole filter, CSV parts
 * and an A4 print of the same filter.
 */
export function ReportView({ name }: { name: string }) {
  const report = reportByName(name);
  const search = useSearchParams();
  const { params, update } = useListParams();
  const [data, setData] = useState<Data | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const query = new URLSearchParams(search.toString());
  query.set("from", params.from);
  query.set("to", params.to);
  query.set("page", String(params.page));
  query.set("pageSize", String(params.pageSize));
  const queryText = query.toString();

  const load = useCallback(() => {
    if (!report) return;
    setStatus("loading");
    apiFetch<{ data: Data }>(`/api/v1/reports/${report.name}?${queryText}`)
      .then((body) => {
        setData(body.data);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [report, queryText]);
  useEffect(load, [load]);

  if (!report) return <EmptyState message="This report was not found." />;
  const exportQuery = new URLSearchParams(queryText);
  exportQuery.delete("page");
  exportQuery.delete("pageSize");
  const parts = data?.csvParts ?? 1;
  const csvHref = (part: number) =>
    `/api/v1/reports/${report.name}?${exportQuery.toString()}&format=csv&part=${part}`;

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">{report.title}</h1>
        {!data?.needs && (
          <div className="flex flex-wrap items-center gap-3 text-sm">
            <a className="text-primary underline" href={csvHref(1)}>
              Export CSV{parts > 1 ? ` (part 1 of ${parts})` : ""}
            </a>
            {parts > 1 &&
              Array.from({ length: parts - 1 }, (_, index) => (
                <a key={index} className="text-primary underline" href={csvHref(index + 2)}>
                  Next part {index + 2}
                </a>
              ))}
            <a
              className="text-primary underline"
              href={`/reports/print/${report.name}?${exportQuery.toString()}`}
              target="_blank"
              rel="noreferrer"
            >
              Print A4
            </a>
          </div>
        )}
      </div>
      <p className="text-sm text-ink-muted">{report.description}</p>
      <ReportToolbar search={report.search} searchPlaceholder="Search number or name" />
      <ReportFilters filters={report.filters} />
      {report.dateMode === "as_of" && (
        <p className="text-sm text-ink-muted">
          Balances as of {showBs(params.to)} (end of the range).
        </p>
      )}
      {data?.needs ? (
        <EmptyState
          message={`Choose the ${data.needs === "studentId" ? "student" : "employee"} to see the ledger.`}
        />
      ) : (
        <DataTable
          caption={report.title}
          rows={data?.rows ?? []}
          rowKey={(row) =>
            String(row.id ?? row.doc_no ?? row.section_id ?? row.month_label ?? JSON.stringify(row))
          }
          status={status}
          onRetry={load}
          emptyMessage="Nothing in this range."
          columns={report.columns.map((column) => ({
            key: column.key,
            header: column.header,
            primary: column.primary,
            lowPriority: column.lowPriority,
            numeric: column.kind === "money" || column.kind === "count" || column.kind === "pct",
            cell: (row: Row) => formatCell(column.kind, column.get(row)),
          }))}
          footer={
            <div className="flex flex-col gap-2">
              <dl className="grid gap-x-4 gap-y-1 px-3 pt-2 text-sm sm:grid-cols-2 lg:grid-cols-3">
                {report.totals.map((total) => (
                  <div key={total.key} className="flex justify-between gap-2">
                    <dt className="text-ink-muted">{total.label}</dt>
                    <dd
                      className={
                        total.kind === "money" ? "font-semibold tabular-nums" : "tabular-nums"
                      }
                    >
                      {formatCell(total.kind, data?.totals[total.key] ?? 0)}
                    </dd>
                  </div>
                ))}
              </dl>
              {data?.meta?.banks && data.meta.banks.length > 0 && (
                <ul className="px-3 text-sm">
                  {data.meta.banks.map((bank) => (
                    <li key={bank.name}>
                      {bank.name}: opening {formatRs(bank.opening_paisa)} · closing{" "}
                      <span className="font-semibold">{formatRs(bank.closing_paisa)}</span>
                    </li>
                  ))}
                </ul>
              )}
              <Pager
                mode="offset"
                total={data?.total ?? 0}
                page={params.page}
                pageSize={params.pageSize}
                onPageChange={(page) => update({ page })}
                onPageSizeChange={(pageSize) => update({ pageSize })}
              />
            </div>
          }
        />
      )}
    </div>
  );
}
