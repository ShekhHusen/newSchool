"use client";

import { useCallback, useEffect, useState } from "react";
import { useSearchParams } from "next/navigation";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { SMS_DISABLED_MESSAGE } from "@/modules/sms/schemas";
import { classLabel, showBs } from "@/app/(app)/people/students/student-labels";
import { sectionsOf, useClassOptions } from "@/app/(app)/people/students/use-class-options";
import { MessageModal, type OutstandingRow } from "./message-modal";
import { SmsReminderButton, useSmsEnabled } from "./sms-reminder";

type Outstanding = {
  as_of: string;
  total: number;
  total_due_paisa: number;
  rows: OutstandingRow[];
};
type RouteOption = { id: string; name: string };

const FILTERS = ["classId", "sectionId", "routeId", "minRupees", "monthsOverdue"] as const;
const OVERDUE = [
  { value: "", label: "Any" },
  { value: "1", label: "1 month or more" },
  { value: "2", label: "2 months or more" },
  { value: "3", label: "3 months or more" },
  { value: "6", label: "6 months or more" },
];

/** Students who owe as of today (D-046 exception), filtered and server-paged. */
export function OutstandingTab() {
  const search = useSearchParams();
  const { params, update } = useListParams();
  const classes = useClassOptions();
  const [routes, setRoutes] = useState<RouteOption[]>([]);
  const [list, setList] = useState<Outstanding | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [text, setText] = useState(params.q);
  const [minText, setMinText] = useState(search.get("minRupees") ?? "");
  const [open, setOpen] = useState<OutstandingRow | null>(null);
  const smsEnabled = useSmsEnabled();
  const filter = Object.fromEntries(FILTERS.map((key) => [key, search.get(key) ?? ""]));
  const query = new URLSearchParams({
    ...filter,
    q: params.q,
    page: String(params.page),
    pageSize: String(params.pageSize),
  }).toString();

  const load = useCallback(() => {
    setStatus("loading");
    apiFetch<{ data: Outstanding }>(`/api/v1/collection-reminders?${query}`)
      .then((body) => {
        setList(body.data);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [query]);

  useEffect(load, [load]);
  useEffect(() => {
    apiFetch<{ data: { rows: RouteOption[] } }>("/api/v1/transport/options")
      .then((body) => setRoutes(body.data.rows))
      .catch(() => undefined);
  }, []);
  // Debounced text filters (search and minimum amount).
  useEffect(() => {
    if (text === params.q && minText === (search.get("minRupees") ?? "")) return;
    const timer = window.setTimeout(() => update({ q: text, minRupees: minText }), 300);
    return () => window.clearTimeout(timer);
  }, [text, minText, params.q, search, update]);

  return (
    <section className="flex flex-col gap-2">
      <div className="grid gap-2 sm:grid-cols-3 lg:grid-cols-6">
        <Select
          label="Class"
          value={filter.classId}
          onChange={(event) => update({ classId: event.target.value, sectionId: null })}
          options={[{ value: "", label: "All" }, ...classes]}
        />
        <Select
          label="Section"
          value={filter.sectionId}
          onChange={(event) => update({ sectionId: event.target.value })}
          options={[{ value: "", label: "All" }, ...sectionsOf(classes, filter.classId ?? "")]}
        />
        <Select
          label="Route"
          value={filter.routeId}
          onChange={(event) => update({ routeId: event.target.value })}
          options={[
            { value: "", label: "All" },
            ...routes.map((route) => ({ value: route.id, label: route.name })),
          ]}
        />
        <Input
          label="Minimum due (Rs.)"
          inputMode="numeric"
          value={minText}
          onChange={(event) => setMinText(event.target.value.replace(/\D/g, ""))}
        />
        <Select
          label="Overdue"
          value={filter.monthsOverdue}
          onChange={(event) => update({ monthsOverdue: event.target.value })}
          options={OVERDUE}
        />
        <Input
          label="Search"
          placeholder="Name or student number"
          value={text}
          onChange={(event) => setText(event.target.value)}
        />
      </div>
      {smsEnabled === false && (
        <p className="text-sm text-ink-muted">SMS: {SMS_DISABLED_MESSAGE}</p>
      )}
      <p className="text-sm text-ink-muted">
        As of today{list ? ` (${showBs(list.as_of)})` : ""}. Due = the student ledger balance.
      </p>
      <DataTable
        caption="Outstanding dues"
        rows={list?.rows ?? []}
        rowKey={(row) => row.student_id}
        status={status}
        onRetry={load}
        emptyMessage="No student owes anything for this filter."
        columns={[
          {
            key: "name",
            header: "Student",
            primary: true,
            cell: (row) => (
              <span>
                {row.full_name} ({row.student_no}){" "}
                {row.status !== "active" && <Badge tone="alert">Inactive</Badge>}
              </span>
            ),
          },
          {
            key: "class",
            header: "Class",
            cell: (row) => classLabel(row.class_name, row.section_name),
          },
          {
            key: "route",
            header: "Route",
            lowPriority: true,
            cell: (row) => row.route_name ?? "—",
          },
          {
            key: "phone",
            header: "Guardian phone",
            lowPriority: true,
            cell: (row) => row.guardian_phone ?? "—",
          },
          {
            key: "overdue",
            header: "Overdue",
            cell: (row) =>
              row.months_overdue > 0
                ? `${row.months_overdue} month${row.months_overdue === 1 ? "" : "s"}`
                : "—",
          },
          {
            key: "last",
            header: "Last reminded",
            cell: (row) =>
              row.last_reminded_at
                ? `${showBs(row.last_reminded_at.slice(0, 10))} by ${row.last_reminded_by ?? "—"}`
                : "Never",
          },
          { key: "due", header: "Due", numeric: true, cell: (row) => formatRs(row.due_paisa) },
          {
            key: "act",
            header: "",
            cell: (row) => (
              <span className="flex flex-wrap gap-1">
                <Button size="sm" variant="secondary" onClick={() => setOpen(row)}>
                  Message
                </Button>
                <SmsReminderButton row={row} enabled={smsEnabled === true} onSent={load} />
              </span>
            ),
          },
        ]}
        footer={
          <div className="flex flex-col gap-1">
            <p className="px-3 pt-2 text-right text-sm">
              {list?.total ?? 0} students · total due{" "}
              <span className="font-semibold">{formatRs(list?.total_due_paisa ?? 0)}</span>
            </p>
            <Pager
              mode="offset"
              total={list?.total ?? 0}
              page={params.page}
              pageSize={params.pageSize}
              onPageChange={(page) => update({ page })}
              onPageSizeChange={(pageSize) => update({ pageSize })}
            />
          </div>
        }
      />
      <MessageModal
        row={open}
        onClose={() => setOpen(null)}
        onLogged={() => {
          setOpen(null);
          load();
        }}
      />
    </section>
  );
}
