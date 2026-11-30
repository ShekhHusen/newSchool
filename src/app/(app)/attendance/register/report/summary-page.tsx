"use client";

import { useEffect, useState } from "react";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { Select } from "@/components/ui/select";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import type { Summary, SummaryRow } from "@/modules/attendance/reports";
import { LINK } from "../register-page";
import { ReportTabs } from "../report-tabs";
import { useSections } from "../use-sections";

/** Attendance report: days marked, present, absent, leave, holiday and present % per person. */
export function SummaryPage({ office }: { office: boolean }) {
  const { params, update } = useListParams();
  const sections = useSections();
  const [kind, setKind] = useState<"student" | "employee">("student");
  const [sectionId, setSectionId] = useState("");
  const [data, setData] = useState<Summary | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  // A Teacher must pick one of their sections; the office may see the whole school.
  const section = sectionId || (office ? "" : (sections[0]?.section_id ?? ""));
  const query = new URLSearchParams({ kind, from: params.from, to: params.to });
  if (kind === "student" && section) query.set("sectionId", section);
  const queryText = query.toString();
  const ready = office || Boolean(section);

  useEffect(() => {
    if (!ready) return;
    const controller = new AbortController();
    setStatus("loading");
    apiFetch<{ data: Summary }>(
      `/api/v1/attendance/reports/summary?${queryText}&page=${params.page}&pageSize=${params.pageSize}`,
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
  }, [queryText, params.page, params.pageSize, ready]);

  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Attendance Report</h1>
      <ReportTabs active="/attendance/register/report" />
      <ReportToolbar search={false} />
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
        {office && (
          <Select
            label="Report of"
            value={kind}
            onChange={(event) => {
              setKind(event.target.value as "student" | "employee");
              update({ page: 1 });
            }}
            options={[
              { value: "student", label: "Students" },
              { value: "employee", label: "Staff" },
            ]}
          />
        )}
        {kind === "student" && (
          <Select
            label="Class and section"
            value={section}
            onChange={(event) => {
              setSectionId(event.target.value);
              update({ page: 1 });
            }}
            options={[
              ...(office ? [{ value: "", label: "All classes" }] : []),
              ...sections.map((row) => ({
                value: row.section_id,
                label: `${row.class_name} ${row.section_name}`,
              })),
            ]}
          />
        )}
      </div>
      <div className="flex flex-wrap gap-2">
        <a className={LINK} href={`/api/v1/attendance/reports/summary?${queryText}&format=csv`}>
          Export CSV
        </a>
        <a
          className={LINK}
          href={`/attendance/register/print/report?report=summary&${queryText}`}
          target="_blank"
          rel="noreferrer"
        >
          Print (A4)
        </a>
      </div>
      {data && (
        <p className="text-sm">
          Totals: marked <span className="font-semibold">{data.totals.marked}</span> · Present{" "}
          <span className="font-semibold">{data.totals.present}</span> · Absent{" "}
          <span className="font-semibold">{data.totals.absent}</span> · Leave{" "}
          <span className="font-semibold">{data.totals.leave}</span> · Holiday{" "}
          <span className="font-semibold">{data.totals.holiday}</span>
        </p>
      )}
      <DataTable<SummaryRow>
        caption="Attendance report"
        status={status}
        emptyMessage="No attendance in this range."
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        columns={[
          { key: "no", header: "No.", lowPriority: true, cell: (row) => row.no },
          { key: "name", header: "Name", primary: true, cell: (row) => row.name },
          {
            key: "class",
            header: "Class",
            lowPriority: true,
            cell: (row) => (row.class_name ? `${row.class_name} ${row.section_name ?? ""}` : "—"),
          },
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
