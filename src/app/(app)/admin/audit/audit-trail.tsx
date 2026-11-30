"use client";

import { useEffect, useState } from "react";
import { useSearchParams } from "next/navigation";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Button } from "@/components/ui/button";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Modal } from "@/components/ui/modal";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { Select } from "@/components/ui/select";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { adToBs, formatBs, todayAd } from "@/lib/dates-bs";
import { formatCount } from "@/lib/format";
import { auditChanges, humanize, type AuditRow } from "@/modules/audit/diff";

type ListBody = { data: { rows: AuditRow[]; total: number; nextCursor: string | null } };

const nepalTime = (iso: string) => {
  const date = new Date(iso);
  const day = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Kathmandu" }).format(date);
  const time = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Kathmandu",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  }).format(date);
  return `${formatBs(adToBs(day), "D MMM YYYY")} ${time}`;
};

/** Audit trail (T1.5): who changed what and when, with before/after. Opens on Today. */
export function AuditTrail() {
  const { params, update } = useListParams();
  const search = useSearchParams();
  const [body, setBody] = useState<ListBody["data"] | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [retry, setRetry] = useState(0);
  const [options, setOptions] = useState<{ actions: string[]; tables: string[] }>({
    actions: [],
    tables: [],
  });
  const [user, setUser] = useState<AsyncOption | null>(null);
  const [open, setOpen] = useState<AuditRow | null>(null);
  const action = search.get("action") ?? "";
  const table = search.get("table") ?? "";
  const userId = search.get("user") ?? "";

  useEffect(() => {
    apiFetch<{ data: { actions: string[]; tables: string[] } }>("/api/v1/audit-logs/options")
      .then((result) => setOptions(result.data))
      .catch(() => undefined);
  }, []);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      limit: String(params.pageSize),
    });
    if (params.q) query.set("q", params.q);
    if (params.cursor) query.set("cursor", params.cursor);
    if (action) query.set("action", action);
    if (table) query.set("table", table);
    if (userId) query.set("user", userId);
    setStatus("loading");
    apiFetch<ListBody>(`/api/v1/audit-logs?${query.toString()}`, { signal: controller.signal })
      .then((result) => {
        setBody(result.data);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [
    params.from,
    params.to,
    params.q,
    params.cursor,
    params.pageSize,
    action,
    table,
    userId,
    retry,
  ]);

  const columns: Column<AuditRow>[] = [
    {
      key: "at",
      header: "Time",
      cell: (row) => <span className="tabular-nums">{nepalTime(row.at)}</span>,
    },
    { key: "user", header: "User", primary: true, cell: (row) => row.userName },
    { key: "action", header: "Action", cell: (row) => humanize(row.action) },
    { key: "table", header: "Table", lowPriority: true, cell: (row) => humanize(row.table) },
    {
      key: "record",
      header: "Record",
      lowPriority: true,
      cell: (row) => <span className="break-all">{row.recordId ?? "—"}</span>,
    },
    {
      key: "changes",
      header: "",
      cell: (row) => (
        <Button variant="ghost" size="sm" onClick={() => setOpen(row)}>
          Before / after
        </Button>
      ),
    },
  ];

  const changes = open ? auditChanges(open.before, open.after) : [];
  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Audit Trail</h1>
      <ReportToolbar searchPlaceholder="Search record or values" />
      <div className="flex flex-wrap items-end gap-3">
        <div className="w-full sm:w-64">
          <AsyncSelect
            label="User"
            endpoint="/api/v1/users/lookup"
            value={user ?? (userId ? { value: userId, label: "Selected user" } : null)}
            onChange={(option) => {
              setUser(option);
              update({ user: option?.value ?? null });
            }}
          />
        </div>
        <Select
          label="Action"
          className="w-44"
          value={action}
          onChange={(event) => update({ action: event.target.value })}
          options={[
            { value: "", label: "All" },
            ...options.actions.map((a) => ({ value: a, label: humanize(a) })),
          ]}
        />
        <Select
          label="Table"
          className="w-48"
          value={table}
          onChange={(event) => update({ table: event.target.value })}
          options={[
            { value: "", label: "All" },
            ...options.tables.map((t) => ({ value: t, label: humanize(t) })),
          ]}
        />
      </div>

      <DataTable
        caption="Audit entries"
        columns={columns}
        rows={body?.rows ?? []}
        rowKey={(row) => String(row.id)}
        status={status === "loading" && !body ? "loading" : status === "error" ? "error" : "ready"}
        onRetry={() => setRetry((value) => value + 1)}
        emptyMessage={
          params.to === todayAd() && params.from === params.to
            ? "Nothing changed today yet."
            : "No entries in this range."
        }
        footer={
          body && (
            <div className="flex flex-col gap-2">
              <span className="text-sm text-ink-muted">
                {formatCount(body.total)} {body.total === 1 ? "entry" : "entries"} in range
              </span>
              <Pager
                mode="keyset"
                shown={body.rows.length}
                total={body.total}
                pageSize={params.pageSize}
                isFirst={!params.cursor}
                hasNext={Boolean(body.nextCursor)}
                onNext={() => update({ cursor: body.nextCursor })}
                onFirst={() => update({ cursor: null })}
                onPageSizeChange={(pageSize) => update({ pageSize })}
              />
            </div>
          )
        }
      />

      <Modal open={open !== null} onClose={() => setOpen(null)} title="Before and after" size="lg">
        {open && (
          <div className="flex flex-col gap-3 text-sm">
            <p className="text-ink-muted">
              {nepalTime(open.at)} · {open.userName} · {humanize(open.action)} ·{" "}
              {humanize(open.table)}
              {open.recordId ? ` · ${open.recordId}` : ""}
              {open.ip ? ` · IP ${open.ip}` : ""}
            </p>
            {changes.length === 0 ? (
              <p>No field values were recorded for this action.</p>
            ) : (
              <table className="w-full">
                <thead>
                  <tr className="border-b border-line text-left text-ink-muted">
                    <th className="py-1 pr-2 font-medium">Field</th>
                    <th className="py-1 pr-2 font-medium">Before</th>
                    <th className="py-1 font-medium">After</th>
                  </tr>
                </thead>
                <tbody>
                  {changes.map((change) => (
                    <tr key={change.field} className="border-b border-line align-top">
                      <td className="py-1 pr-2 font-medium">{humanize(change.field)}</td>
                      <td className="break-all py-1 pr-2 text-ink-muted">{change.before}</td>
                      <td className="break-all py-1">{change.after}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>
        )}
      </Modal>
    </div>
  );
}
