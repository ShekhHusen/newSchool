"use client";

import { useEffect, useState } from "react";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { apiFetch } from "@/lib/api-fetch";
import { BS_MONTHS_EN } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";

type Row = {
  student_id: string;
  student_no: string;
  full_name: string;
  roll_no: number | null;
  class_name: string;
  section_name: string | null;
  stop_name: string;
  fee_paisa: number;
  start_bs_year: number;
  start_bs_month: number;
  guardian_phone: string | null;
};
type RouteList = { total: number; fee_total_paisa: number; rows: Row[] };

/** Students on a route by stop (the driver's list), server-paged, with an A4 print. */
export function RouteStudents({
  routeId,
  routeName,
  version,
}: {
  routeId: string;
  routeName: string;
  version: number;
}) {
  const [list, setList] = useState<RouteList | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);

  useEffect(() => {
    setStatus("loading");
    apiFetch<{ data: RouteList }>(
      `/api/v1/transport-routes/${routeId}/students?page=${page}&pageSize=${pageSize}`,
    )
      .then((body) => {
        setList(body.data);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [routeId, page, pageSize, version]);

  return (
    <section className="flex flex-col gap-2">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-base font-medium">Students on {routeName}</h2>
        <a
          className="text-sm text-primary underline"
          href={`/setup/transport/print?route=${routeId}`}
          target="_blank"
          rel="noreferrer"
        >
          Print route list (A4)
        </a>
      </div>
      <DataTable
        caption={`Students on ${routeName}`}
        rows={list?.rows ?? []}
        rowKey={(row) => row.student_id}
        status={status}
        emptyMessage="No student on this route. Give a student a stop on the student form."
        columns={[
          { key: "stop", header: "Stop", cell: (row) => row.stop_name },
          {
            key: "name",
            header: "Student",
            primary: true,
            cell: (row) => `${row.full_name} (${row.student_no})`,
          },
          {
            key: "class",
            header: "Class",
            cell: (row) =>
              row.section_name ? `${row.class_name} ${row.section_name}` : row.class_name,
          },
          {
            key: "phone",
            header: "Guardian phone",
            lowPriority: true,
            cell: (row) => row.guardian_phone ?? "—",
          },
          {
            key: "from",
            header: "Fee from",
            lowPriority: true,
            cell: (row) => `${BS_MONTHS_EN[row.start_bs_month - 1]} ${row.start_bs_year}`,
          },
          { key: "fee", header: "Fee", numeric: true, cell: (row) => formatRs(row.fee_paisa) },
        ]}
        footer={
          <div className="flex flex-col gap-1">
            <p className="px-3 pt-2 text-right text-sm">
              {list?.total ?? 0} students · monthly fees{" "}
              <span className="font-semibold">{formatRs(list?.fee_total_paisa ?? 0)}</span>
            </p>
            <Pager
              mode="offset"
              total={list?.total ?? 0}
              page={page}
              pageSize={pageSize}
              onPageChange={setPage}
              onPageSizeChange={(size) => {
                setPageSize(size);
                setPage(1);
              }}
            />
          </div>
        }
      />
    </section>
  );
}
