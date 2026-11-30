"use client";

import { Badge } from "@/components/ui/badge";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { fixed2, marksText, type ResultView, type StudentResult } from "@/modules/results/schemas";

const RESULT_TONE = { PASS: "primary", FAIL: "alert", ABSENT: "alert" } as const;

/** Student results as the database returned them (no figure is computed here). */
export function ResultsTable({
  view,
  status,
  page,
  pageSize,
  onPage,
  onPageSize,
  onRetry,
}: {
  view: ResultView | null;
  status: "loading" | "error" | "ready";
  page: number;
  pageSize: number;
  onPage: (page: number) => void;
  onPageSize: (size: number) => void;
  onRetry: () => void;
}) {
  const columns: Column<StudentResult>[] = [
    { key: "rank", header: "Rank", numeric: true, cell: (row) => String(row.rank) },
    {
      key: "roll",
      header: "Roll",
      numeric: true,
      lowPriority: true,
      cell: (row) => (row.roll_no === null ? "—" : String(row.roll_no)),
    },
    {
      key: "name",
      header: "Student",
      primary: true,
      cell: (row) => `${row.full_name}${row.section_name ? ` · ${row.section_name}` : ""}`,
    },
    {
      key: "total",
      header: "Total",
      numeric: true,
      cell: (row) => `${marksText(row.total)} / ${marksText(row.full_total)}`,
    },
    { key: "pct", header: "%", numeric: true, cell: (row) => fixed2(row.percentage) },
    { key: "cgpa", header: "CGPA", numeric: true, cell: (row) => fixed2(row.cgpa) },
    { key: "grade", header: "Grade", cell: (row) => row.grade ?? "—" },
    { key: "division", header: "Division", lowPriority: true, cell: (row) => row.division ?? "—" },
    {
      key: "result",
      header: "Result",
      cell: (row) => (
        <Badge tone={RESULT_TONE[row.result]}>
          {row.result === "ABSENT" ? "Absent" : row.result}
        </Badge>
      ),
    },
    ...(view?.published && view.publication_id
      ? [
          {
            key: "print",
            header: "",
            cell: (row: StudentResult) => (
              <a
                className="text-sm text-primary underline"
                target="_blank"
                rel="noreferrer"
                href={`/academics/results/${view.publication_id}/marksheets?studentId=${row.student_id}`}
              >
                Print
              </a>
            ),
          },
        ]
      : []),
  ];
  return (
    <DataTable
      caption="Results"
      columns={columns}
      rows={view?.students ?? []}
      rowKey={(row) => row.student_id}
      status={status}
      onRetry={onRetry}
      emptyMessage="No results."
      footer={
        <Pager
          mode="offset"
          total={view?.total ?? 0}
          page={page}
          pageSize={pageSize}
          onPageChange={onPage}
          onPageSizeChange={onPageSize}
        />
      }
    />
  );
}
