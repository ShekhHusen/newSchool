"use client";

import { useEffect, useState } from "react";
import { EmptyState } from "@/components/ui/empty-state";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { BS_MONTHS } from "@/config/form-fields";
import { apiFetch } from "@/lib/api-fetch";
import { adToBs, bsMonthRange, currentBsMonth } from "@/lib/dates-bs";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import type { Register } from "@/modules/attendance/reports";
import { ReportTabs } from "./report-tabs";
import { useSections } from "./use-sections";

export const LINK =
  "inline-flex h-tap items-center rounded border border-line-strong bg-surface px-3 text-sm font-medium hover:bg-bg sm:h-8";
const dayOf = (ad: string) => Number(adToBs(ad).slice(8, 10));

/**
 * Monthly register (FR-43): one BS month, a column per day with the register code,
 * row totals and month totals (SQL aggregates). Opens on the current BS month.
 */
export function RegisterPage({ office }: { office: boolean }) {
  const sections = useSections();
  const now = currentBsMonth();
  const [kind, setKind] = useState<"student" | "employee">("student");
  const [sectionId, setSectionId] = useState("");
  const [year, setYear] = useState(now.year);
  const [month, setMonth] = useState(now.month);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [data, setData] = useState<Register | null>(null);
  const [status, setStatus] = useState<"idle" | "loading" | "error" | "ready">("idle");
  const range = bsMonthRange(year, month);
  const section = sectionId || sections[0]?.section_id || "";

  const query = new URLSearchParams({ kind, from: range.from, to: range.to });
  if (kind === "student") query.set("sectionId", section);
  const queryText = query.toString();
  const ready = kind === "employee" || Boolean(section);

  useEffect(() => {
    if (!ready) return;
    const controller = new AbortController();
    setStatus("loading");
    apiFetch<{ data: Register }>(
      `/api/v1/attendance/register?${queryText}&page=${page}&pageSize=${pageSize}`,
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
  }, [queryText, page, pageSize, ready]);

  const years = [now.year - 1, now.year, now.year + 1].map((value) => ({
    value: String(value),
    label: String(value),
  }));

  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Attendance Register</h1>
      <ReportTabs active="/attendance/register" />
      <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
        {office && (
          <Select
            label="Register of"
            value={kind}
            onChange={(event) => {
              setKind(event.target.value as "student" | "employee");
              setPage(1);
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
              setPage(1);
            }}
            options={sections.map((row) => ({
              value: row.section_id,
              label: `${row.class_name} ${row.section_name}`,
            }))}
          />
        )}
        <Select
          label="Year (BS)"
          value={String(year)}
          onChange={(event) => setYear(Number(event.target.value))}
          options={years}
        />
        <Select
          label="Month"
          value={String(month)}
          onChange={(event) => setMonth(Number(event.target.value))}
          options={BS_MONTHS}
        />
      </div>
      {ready && (
        <div className="flex flex-wrap gap-2">
          <a className={LINK} href={`/api/v1/attendance/register?${queryText}&format=csv`}>
            Export CSV
          </a>
          <a
            className={LINK}
            href={`/attendance/register/print?${queryText}`}
            target="_blank"
            rel="noreferrer"
          >
            Print (A4)
          </a>
        </div>
      )}
      {!ready && <EmptyState message="No class to show." />}
      {status === "loading" && <p className="text-sm text-ink-muted">Loading…</p>}
      {status === "error" && <EmptyState message="Could not load the register." />}
      {status === "ready" && data && (
        <>
          <p className="text-sm">
            Month totals: Present <span className="font-semibold">{data.totals.present}</span> ·
            Absent <span className="font-semibold">{data.totals.absent}</span> · Leave{" "}
            <span className="font-semibold">{data.totals.leave}</span> · Holiday{" "}
            <span className="font-semibold">{data.totals.holiday}</span>
          </p>
          <div className="overflow-x-auto rounded border border-line bg-surface">
            <table className="w-full border-collapse text-sm">
              <caption className="sr-only">Attendance register</caption>
              <thead>
                <tr className="border-b border-line text-ink-muted">
                  <th className="sticky left-0 bg-surface px-2 py-1 text-left font-medium">Name</th>
                  {data.days.map((day) => (
                    <th key={day} className="px-1 py-1 text-center font-medium">
                      {dayOf(day)}
                    </th>
                  ))}
                  <th className="px-1 py-1 font-medium">P</th>
                  <th className="px-1 py-1 font-medium">A</th>
                  <th className="px-1 py-1 font-medium">L</th>
                  <th className="px-1 py-1 font-medium">H</th>
                </tr>
              </thead>
              <tbody>
                {data.rows.map((row) => (
                  <tr key={row.id} className="border-b border-line">
                    <th className="sticky left-0 whitespace-nowrap bg-surface px-2 py-1 text-left font-normal">
                      {row.roll ? `${row.roll}. ` : ""}
                      {row.name}
                    </th>
                    {data.days.map((day) => (
                      <td key={day} className="px-1 py-1 text-center">
                        {row.marks[day] ?? ""}
                      </td>
                    ))}
                    <td className="px-1 py-1 text-center">{row.present}</td>
                    <td className="px-1 py-1 text-center">{row.absent}</td>
                    <td className="px-1 py-1 text-center">{row.leave}</td>
                    <td className="px-1 py-1 text-center">{row.holiday}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <Pager
            mode="offset"
            total={data.total}
            page={page}
            pageSize={pageSize}
            onPageChange={setPage}
            onPageSizeChange={(size) => {
              setPageSize(size);
              setPage(1);
            }}
          />
        </>
      )}
    </div>
  );
}
