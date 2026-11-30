"use client";

import { useEffect, useState } from "react";
import { DataTable } from "@/components/ui/data-table";
import { EmptyState } from "@/components/ui/empty-state";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { adToBs, formatBs } from "@/lib/dates-bs";

type Row = { date: string; code: string; name: string; remark: string | null; source: string };
type Data = {
  employee: { code: string; full_name: string } | null;
  total: number;
  paid_days: number;
  summary: { code: string; name: string; days: number }[];
  rows: Row[];
};

/** My Attendance: opens on Today with presets (D-046); summary over the whole range. */
export function MyAttendancePage() {
  const { params, update } = useListParams();
  const [data, setData] = useState<Data | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      page: String(params.page),
      pageSize: String(params.pageSize),
    });
    setStatus("loading");
    apiFetch<{ data: Data }>(`/api/v1/me/attendance?${query.toString()}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setData(body.data);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [params.from, params.to, params.page, params.pageSize, version]);

  if (status === "ready" && data && !data.employee) {
    return (
      <div className="flex flex-col gap-3">
        <h1 className="text-xl font-semibold">My Attendance</h1>
        <EmptyState message="Your login is not linked to an employee record. Ask the Owner to link it." />
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">My Attendance</h1>
      <ReportToolbar search={false} />
      {data && (
        <p className="text-sm">
          {data.summary.map((item) => `${item.name} ${item.days}`).join(" · ") || "No days marked"}
          {" · "}
          Paid days <span className="font-semibold">{Number(data.paid_days)}</span>
        </p>
      )}
      <DataTable
        caption="My attendance"
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No attendance in this range."
        rows={data?.rows ?? []}
        rowKey={(row) => row.date}
        columns={[
          {
            key: "date",
            header: "Date (BS)",
            primary: true,
            cell: (row) => formatBs(adToBs(row.date)),
          },
          { key: "type", header: "Attendance", cell: (row) => row.name },
          {
            key: "remark",
            header: "Remark",
            lowPriority: true,
            cell: (row) => row.remark ?? "—",
          },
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
    </div>
  );
}
