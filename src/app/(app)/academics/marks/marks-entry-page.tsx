"use client";

import { useEffect, useState } from "react";
import Link from "@/components/ui/app-link";
import { Badge } from "@/components/ui/badge";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { useOnline } from "@/components/shell/connection";
import { apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import { useOfflineSync } from "@/modules/attendance/offline/sync-provider";
import { STATUS_LABEL, type Assignment } from "@/modules/marks/schemas";
import { MarksGrid } from "./marks-grid";

const sheetHref = (row: { exam_subject_id: string; section_id: string | null }) =>
  `/academics/marks?es=${row.exam_subject_id}${row.section_id ? `&section=${row.section_id}` : ""}`;

/** Your subjects in open exams (paged), then the marks grid of one subject and section. */
export function MarksEntryPage({
  examSubjectId,
  sectionId,
}: {
  examSubjectId: string | null;
  sectionId: string | null;
}) {
  if (examSubjectId) return <MarksGrid examSubjectId={examSubjectId} sectionId={sectionId} />;
  return <Assignments />;
}

function Assignments() {
  const online = useOnline();
  const { pack } = useOfflineSync();
  const [rows, setRows] = useState<Assignment[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [retry, setRetry] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    setStatus("loading");
    apiFetch<{ data: { rows: Assignment[]; total: number } }>(
      `/api/v1/marks/assignments?page=${page}&pageSize=${pageSize}`,
      { signal: controller.signal },
    )
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [page, pageSize, retry]);

  // Offline: the subjects kept on this device (subject teachers, D-112).
  const offlineRows: Assignment[] = (pack?.marks ?? []).flatMap((sheet) =>
    sheet.sections.map((section) => ({
      exam_subject_id: sheet.exam_subject_id,
      exam_id: sheet.exam_id,
      exam_name: sheet.exam_name,
      class_name: sheet.class_name,
      subject_name: sheet.subject_name,
      section_id: section.section_id,
      section_name: section.section_name,
      status: section.status as Assignment["status"],
    })),
  );
  const useOffline = status === "error" && !online && offlineRows.length > 0;
  const shown = useOffline ? offlineRows : rows;

  const columns: Column<Assignment>[] = [
    {
      key: "subject",
      header: "Subject",
      primary: true,
      cell: (row) => (
        <Link href={sheetHref(row)} className="text-primary hover:underline">
          {row.subject_name}
        </Link>
      ),
    },
    {
      key: "class",
      header: "Class",
      cell: (row) => `${row.class_name}${row.section_name ? ` ${row.section_name}` : ""}`,
    },
    { key: "exam", header: "Exam", cell: (row) => row.exam_name },
    {
      key: "status",
      header: "Status",
      cell: (row) => {
        const label = STATUS_LABEL[row.status] ?? STATUS_LABEL.open!;
        return <Badge tone={label.tone}>{label.text}</Badge>;
      },
    },
  ];

  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Marks Entry</h1>
      <p className="text-sm text-ink-muted">
        {useOffline
          ? "No internet: these are the subjects kept on this device. Marks you save are sent when the internet is back."
          : "Subjects of open exams that you may enter. Choose one to open its marks sheet."}
      </p>
      <DataTable
        caption="Your subjects"
        columns={columns}
        rows={shown}
        rowKey={(row) => `${row.exam_subject_id}:${row.section_id ?? ""}`}
        status={useOffline ? "ready" : status}
        onRetry={() => setRetry((value) => value + 1)}
        emptyMessage="No subjects to enter now. An exam must be open, and you must teach the subject."
        footer={
          useOffline ? undefined : (
            <Pager
              mode="offset"
              total={total}
              page={page}
              pageSize={pageSize}
              onPageChange={setPage}
              onPageSizeChange={(size) => {
                setPageSize(size);
                setPage(1);
              }}
            />
          )
        }
      />
    </div>
  );
}
