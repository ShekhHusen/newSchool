"use client";

import { useCallback, useEffect, useState } from "react";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { classLabel, showBs } from "@/app/(app)/people/students/student-labels";

type LogRow = {
  id: string;
  reminded_at: string;
  amount_paisa: number;
  channel: "whatsapp" | "copy" | "sms";
  student_no: string;
  full_name: string;
  class_name: string;
  section_name: string | null;
  by_name: string | null;
};
type Log = { total: number; total_amount_paisa: number; students: number; rows: LogRow[] };

const time = (at: string) =>
  new Date(at).toLocaleTimeString("en-GB", {
    hour: "2-digit",
    minute: "2-digit",
    timeZone: "Asia/Kathmandu",
  });

/** Who reminded whom, when and for how much; opens on Today with presets (D-046). */
export function ReminderLogTab() {
  const { params, update } = useListParams();
  const [log, setLog] = useState<Log | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const query = new URLSearchParams({
    from: params.from,
    to: params.to,
    q: params.q,
    page: String(params.page),
    pageSize: String(params.pageSize),
  }).toString();

  const load = useCallback(() => {
    setStatus("loading");
    apiFetch<{ data: Log }>(`/api/v1/collection-reminders/log?${query}`)
      .then((body) => {
        setLog(body.data);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [query]);
  useEffect(load, [load]);

  return (
    <section className="flex flex-col gap-2">
      <ReportToolbar searchPlaceholder="Name or student number" />
      <DataTable
        caption="Reminder log"
        rows={log?.rows ?? []}
        rowKey={(row) => row.id}
        status={status}
        onRetry={load}
        emptyMessage="No reminder in this range."
        columns={[
          {
            key: "when",
            header: "When",
            cell: (row) => `${showBs(row.reminded_at.slice(0, 10))} ${time(row.reminded_at)}`,
          },
          {
            key: "student",
            header: "Student",
            primary: true,
            cell: (row) => `${row.full_name} (${row.student_no})`,
          },
          {
            key: "class",
            header: "Class",
            lowPriority: true,
            cell: (row) => classLabel(row.class_name, row.section_name),
          },
          {
            key: "channel",
            header: "How",
            cell: (row) =>
              row.channel === "whatsapp"
                ? "WhatsApp"
                : row.channel === "sms"
                  ? "SMS"
                  : "Copied text",
          },
          { key: "by", header: "By", cell: (row) => row.by_name ?? "—" },
          {
            key: "amount",
            header: "Amount due",
            numeric: true,
            cell: (row) => formatRs(row.amount_paisa),
          },
        ]}
        footer={
          <div className="flex flex-col gap-1">
            <p className="px-3 pt-2 text-right text-sm">
              {log?.total ?? 0} reminders to {log?.students ?? 0} students · amounts{" "}
              <span className="font-semibold">{formatRs(log?.total_amount_paisa ?? 0)}</span>
            </p>
            <Pager
              mode="offset"
              total={log?.total ?? 0}
              page={params.page}
              pageSize={params.pageSize}
              onPageChange={(page) => update({ page })}
              onPageSizeChange={(pageSize) => update({ pageSize })}
            />
          </div>
        }
      />
    </section>
  );
}
