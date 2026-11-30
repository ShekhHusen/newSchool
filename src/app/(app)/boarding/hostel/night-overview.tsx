"use client";

import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import { nightStatusLabel, type NightAbsent, type NightCalls } from "@/modules/hostel/schemas";

/**
 * The night at a glance: each hostel's roll call (students, marked, missing) with the
 * missing ones first, and the students marked Absent or Sick (server-paged). Owner and
 * Manager see every hostel; a warden their own.
 */
export function NightOverview({ date, office, version }: { date: string; office: boolean; version: number }) {
  const [calls, setCalls] = useState<NightCalls | null>(null);
  const [absent, setAbsent] = useState<NightAbsent | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);

  useEffect(() => {
    apiFetch<{ data: NightCalls }>(`/api/v1/hostel-night/calls?date=${date}`)
      .then((body) => setCalls(body.data))
      .catch(() => setCalls(null));
  }, [date, version]);
  useEffect(() => {
    setStatus("loading");
    apiFetch<{ data: NightAbsent }>(
      `/api/v1/hostel-night/absent?date=${date}&page=${page}&pageSize=${pageSize}`,
    )
      .then((body) => {
        setAbsent(body.data);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [date, page, pageSize, version]);

  return (
    <div className="flex flex-col gap-3">
      <h2 className="text-base font-medium">
        Roll calls of this night
        {calls && calls.missing > 0 && (
          <span className="ml-2">
            <Badge tone="alert">{calls.missing} missing</Badge>
          </span>
        )}
      </h2>
      <DataTable
        caption="Roll calls of this night"
        rows={calls?.rows ?? []}
        rowKey={(row) => row.hostel_id}
        emptyMessage="No hostel has students on this night."
        columns={[
          { key: "hostel", header: "Hostel", primary: true, cell: (row) => row.hostel_name },
          {
            key: "marked",
            header: "Marked",
            cell: (row) =>
              row.missing > 0 ? (
                <Badge tone="alert">
                  {row.marked} of {row.students} · {row.missing} not marked
                </Badge>
              ) : (
                `${row.marked} of ${row.students}`
              ),
          },
          { key: "present", header: "Present", numeric: true, cell: (row) => String(row.present) },
          { key: "absent", header: "Absent", numeric: true, cell: (row) => String(row.absent) },
          { key: "leave", header: "On leave", numeric: true, lowPriority: true, cell: (row) => String(row.on_leave) },
          { key: "sick", header: "Sick", numeric: true, lowPriority: true, cell: (row) => String(row.sick) },
        ]}
      />
      <h2 className="text-base font-medium">
        Absent or sick at night{absent ? ` · ${absent.absent} absent, ${absent.sick} sick` : ""}
      </h2>
      {!office && <p className="text-sm text-ink-muted">Only your own hostel is listed.</p>}
      <DataTable
        caption="Absent or sick at night"
        rows={absent?.rows ?? []}
        rowKey={(row) => row.student_id}
        status={status}
        emptyMessage="Nobody was marked absent or sick on this night."
        columns={[
          { key: "name", header: "Student", primary: true, cell: (row) => `${row.full_name} (${row.student_no})` },
          { key: "hostel", header: "Hostel", cell: (row) => row.hostel_name },
          {
            key: "status",
            header: "Status",
            cell: (row) => (
              <Badge tone={row.status === "absent" ? "alert" : "neutral"}>{nightStatusLabel(row.status)}</Badge>
            ),
          },
          { key: "remark", header: "Remark", lowPriority: true, cell: (row) => row.remark ?? "" },
          { key: "by", header: "Marked by", lowPriority: true, cell: (row) => row.marked_by_name ?? "" },
        ]}
        footer={
          <Pager
            mode="offset"
            total={absent?.total ?? 0}
            page={page}
            pageSize={pageSize}
            onPageChange={setPage}
            onPageSizeChange={(size) => {
              setPageSize(size);
              setPage(1);
            }}
          />
        }
      />
    </div>
  );
}
