"use client";

import { useCallback, useEffect, useState } from "react";
import { useSearchParams } from "next/navigation";
import { Badge } from "@/components/ui/badge";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { Select } from "@/components/ui/select";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { showBs } from "@/app/(app)/people/students/student-labels";
import type { MessagePurpose, MessageStatus } from "@/modules/sms/schemas";

type Row = {
  id: string;
  created_at: string;
  recipient: string;
  purpose: MessagePurpose;
  status: MessageStatus;
  attempts: number;
  error_text: string | null;
  body: string | null;
  body_hidden: boolean;
  by_name: string | null;
};
type History = { total: number; counts: Record<MessageStatus, number>; rows: Row[] };

const PURPOSE_LABEL: Record<MessagePurpose, string> = {
  announcement: "Announcement",
  reminder: "Fee reminder",
  otp: "Portal code",
  test: "Test",
};
const time = (at: string) =>
  new Date(at).toLocaleTimeString("en-GB", {
    hour: "2-digit",
    minute: "2-digit",
    timeZone: "Asia/Kathmandu",
  });

/** Every queued SMS, newest first; opens on Today; status and type filters; OTP text hidden. */
export function HistoryTab() {
  const search = useSearchParams();
  const { params, update } = useListParams();
  const [data, setData] = useState<History | null>(null);
  const [state, setState] = useState<"loading" | "error" | "ready">("loading");
  const status = search.get("status") ?? "";
  const purpose = search.get("purpose") ?? "";
  const query = new URLSearchParams({
    from: params.from,
    to: params.to,
    q: params.q,
    status,
    purpose,
    page: String(params.page),
    pageSize: String(params.pageSize),
  }).toString();

  const load = useCallback(() => {
    setState("loading");
    apiFetch<{ data: History }>(`/api/v1/outbound-messages?${query}`)
      .then((body) => {
        setData(body.data);
        setState("ready");
      })
      .catch(() => setState("error"));
  }, [query]);
  useEffect(load, [load]);

  const counts = data?.counts;
  return (
    <section className="flex flex-col gap-2">
      <ReportToolbar searchPlaceholder="Mobile number" />
      <div className="grid gap-2 sm:grid-cols-4">
        <Select
          label="Status"
          value={status}
          onChange={(event) => update({ status: event.target.value })}
          options={[
            { value: "", label: "All" },
            { value: "queued", label: "Queued" },
            { value: "sent", label: "Sent" },
            { value: "delivered", label: "Delivered" },
            { value: "failed", label: "Failed" },
          ]}
        />
        <Select
          label="Type"
          value={purpose}
          onChange={(event) => update({ purpose: event.target.value })}
          options={[
            { value: "", label: "All" },
            ...Object.entries(PURPOSE_LABEL).map(([value, label]) => ({ value, label })),
          ]}
        />
      </div>
      {counts && (
        <p className="text-sm text-ink-muted">
          Queued {counts.queued} · Sent {counts.sent} · Delivered {counts.delivered} · Failed{" "}
          {counts.failed}
        </p>
      )}
      <DataTable
        caption="Message history"
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        status={state}
        onRetry={load}
        emptyMessage="No message in this range."
        columns={[
          {
            key: "when",
            header: "When",
            cell: (row) => `${showBs(row.created_at.slice(0, 10))} ${time(row.created_at)}`,
          },
          { key: "to", header: "To", primary: true, cell: (row) => row.recipient },
          { key: "type", header: "Type", cell: (row) => PURPOSE_LABEL[row.purpose] },
          {
            key: "text",
            header: "Message",
            lowPriority: true,
            cell: (row) => (row.body_hidden ? "(hidden: portal code)" : (row.body ?? "")),
          },
          {
            key: "status",
            header: "Status",
            cell: (row) => (
              <span title={row.error_text ?? undefined}>
                <Badge
                  tone={
                    row.status === "failed"
                      ? "alert"
                      : row.status === "delivered"
                        ? "primary"
                        : "neutral"
                  }
                >
                  {row.status}
                </Badge>
                {row.status === "queued" && row.attempts > 0 ? ` retry ${row.attempts}` : ""}
                {row.error_text ? ` · ${row.error_text}` : ""}
              </span>
            ),
          },
          { key: "by", header: "By", lowPriority: true, cell: (row) => row.by_name ?? "—" },
        ]}
        footer={
          <Pager
            mode="offset"
            total={data?.total ?? 0}
            page={params.page}
            pageSize={params.pageSize}
            onPageChange={(page) => update({ page })}
            onPageSizeChange={(pageSize) => update({ pageSize })}
          />
        }
      />
    </section>
  );
}
