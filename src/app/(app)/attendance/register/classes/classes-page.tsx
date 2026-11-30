"use client";

import { useEffect, useState } from "react";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import type { ClassReport, ClassRow } from "@/modules/attendance/reports";
import { LINK } from "../register-page";
import { ReportTabs } from "../report-tabs";

/** Class-wise report: per section, students, days marked, present, absent, leave, %. */
export function ClassesPage() {
  const { params, update } = useListParams();
  const [data, setData] = useState<ClassReport | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const queryText = new URLSearchParams({ from: params.from, to: params.to }).toString();

  useEffect(() => {
    const controller = new AbortController();
    setStatus("loading");
    apiFetch<{ data: ClassReport }>(
      `/api/v1/attendance/reports/classes?${queryText}&page=${params.page}&pageSize=${params.pageSize}`,
      { signal: controller.signal },
    )
      .then((body) => {
        setData(body.data);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [queryText, params.page, params.pageSize]);

  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Class-wise Attendance</h1>
      <ReportTabs active="/attendance/register/classes" />
      <ReportToolbar search={false} />
      <div className="flex flex-wrap gap-2">
        <a className={LINK} href={`/api/v1/attendance/reports/classes?${queryText}&format=csv`}>
          Export CSV
        </a>
        <a
          className={LINK}
          href={`/attendance/register/print/report?report=classes&${queryText}`}
          target="_blank"
          rel="noreferrer"
        >
          Print (A4)
        </a>
      </div>
      {data && (
        <p className="text-sm">
          Totals: students <span className="font-semibold">{data.totals.students}</span> · marked{" "}
          <span className="font-semibold">{data.totals.marked}</span> · Present{" "}
          <span className="font-semibold">{data.totals.present}</span> · Absent{" "}
          <span className="font-semibold">{data.totals.absent}</span> · Leave{" "}
          <span className="font-semibold">{data.totals.leave}</span>
        </p>
      )}
      <DataTable<ClassRow>
        caption="Class-wise attendance"
        status={status}
        emptyMessage="No class to show."
        rows={data?.rows ?? []}
        rowKey={(row) => row.section_id}
        columns={[
          {
            key: "class",
            header: "Class",
            primary: true,
            cell: (row) => `${row.class_name} ${row.section_name}`,
          },
          { key: "students", header: "Students", numeric: true, cell: (row) => row.students },
          { key: "marked", header: "Marked", numeric: true, cell: (row) => row.marked },
          { key: "present", header: "Present", numeric: true, cell: (row) => row.present },
          { key: "absent", header: "Absent", numeric: true, cell: (row) => row.absent },
          { key: "leave", header: "Leave", numeric: true, cell: (row) => row.leave },
          {
            key: "pct",
            header: "Present %",
            numeric: true,
            cell: (row) => (row.present_pct === null ? "—" : `${row.present_pct}%`),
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
