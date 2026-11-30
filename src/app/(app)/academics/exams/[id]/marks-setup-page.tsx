"use client";

import { useCallback, useEffect, useState } from "react";
import Link from "@/components/ui/app-link";
import { ArrowLeft } from "lucide-react";
import { MarksSetupDialog } from "@/components/grading/marks-setup-dialog";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, bsToAd } from "@/lib/dates-bs";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import {
  EXAM_STATUS_LABEL,
  examKindLabel,
  type ExamDetail,
  type ExamSubjectRow,
} from "@/modules/exams/schemas";
import { fullTotal } from "@/modules/grading/components";
import { BASE_COMPONENTS, type Component, type GradingConfig } from "@/modules/grading/settings";
import { componentsSummary } from "../../classes/class-panel";
import { RowActions } from "../../row-actions";
import { bsDate } from "../exam-options";

const asNumber = (value: number | string | null) => (value === null ? null : Number(value));

/** Marks Setup of one exam: full and pass marks per component, credit hours, paper date. */
export function MarksSetupPage({ examId }: { examId: string }) {
  const toast = useToast();
  const [exam, setExam] = useState<ExamDetail | null>(null);
  const [examError, setExamError] = useState(false);
  const [rows, setRows] = useState<ExamSubjectRow[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [allowed, setAllowed] = useState<readonly Component[]>(BASE_COMPONENTS);
  const [editing, setEditing] = useState<ExamSubjectRow | null>(null);
  const [paperDate, setPaperDate] = useState("");
  const [removing, setRemoving] = useState<ExamSubjectRow | null>(null);
  const [syncing, setSyncing] = useState(false);

  const reload = useCallback(() => setVersion((value) => value + 1), []);

  useEffect(() => {
    apiFetch<{ data: ExamDetail }>(`/api/v1/exams/${examId}`)
      .then((body) => setExam(body.data))
      .catch(() => setExamError(true));
  }, [examId, version]);

  useEffect(() => {
    apiFetch<{ data: GradingConfig }>("/api/v1/grading")
      .then((body) => setAllowed([...BASE_COMPONENTS, ...body.data.settings.extra_components]))
      .catch(() => setAllowed(BASE_COMPONENTS));
  }, []);

  useEffect(() => {
    const controller = new AbortController();
    setStatus("loading");
    const query = new URLSearchParams({ page: String(page), pageSize: String(pageSize) });
    apiFetch<{ data: { rows: ExamSubjectRow[]; total: number } }>(
      `/api/v1/exams/${examId}/subjects?${query.toString()}`,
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
  }, [examId, page, pageSize, version]);

  if (examError) {
    return <p className="text-sm text-alert">This exam was not found.</p>;
  }
  if (!exam) return <p className="text-sm text-ink-muted">Loading…</p>;
  const locked = exam.status === "closed";

  async function sync() {
    setSyncing(true);
    try {
      const body = await apiFetch<{ data: { added: number } }>(
        `/api/v1/exams/${examId}/subjects/sync`,
        { method: "POST" },
      );
      toast.show(`${body.data.added} subject${body.data.added === 1 ? "" : "s"} added.`);
      reload();
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not add.", "alert");
    } finally {
      setSyncing(false);
    }
  }

  const columns: Column<ExamSubjectRow>[] = [
    {
      key: "subject",
      header: "Subject",
      primary: true,
      cell: (row) => `${row.subject_name} (${row.subject_code})`,
    },
    { key: "date", header: "Paper date", lowPriority: true, cell: (row) => bsDate(row.paper_date) },
    {
      key: "credit",
      header: "Credit hours",
      numeric: true,
      cell: (row) => (row.credit_hours === null ? "—" : String(Number(row.credit_hours))),
    },
    { key: "marks", header: "Full / pass marks", cell: (row) => componentsSummary(row.components) },
    {
      key: "total",
      header: "Full total",
      numeric: true,
      cell: (row) =>
        String(
          fullTotal(
            row.components.map((item) => ({ ...item, full_marks: Number(item.full_marks) })),
          ),
        ),
    },
    ...(locked
      ? []
      : [
          {
            key: "actions",
            header: "",
            cell: (row: ExamSubjectRow) => (
              <RowActions
                label={`Actions for ${row.subject_name}`}
                items={[
                  {
                    label: "Edit marks",
                    run: () => {
                      setPaperDate(row.paper_date ? adToBs(row.paper_date) : "");
                      setEditing(row);
                    },
                  },
                  { label: "Remove from this exam", run: () => setRemoving(row) },
                ]}
              />
            ),
          },
        ]),
  ];

  return (
    <div className="flex flex-col gap-4">
      <Link
        href="/academics/exams"
        className="flex items-center gap-1 text-sm text-primary hover:underline"
      >
        <ArrowLeft className="size-4" aria-hidden />
        Exams and Tests
      </Link>
      <Link
        href={`/academics/exams/${examId}/symbols`}
        className="self-start text-sm text-primary hover:underline"
      >
        Symbol numbers and admit cards
      </Link>
      <div className="flex flex-col gap-1">
        <h1 className="flex flex-wrap items-center gap-2 text-xl font-semibold">
          Marks Setup: {exam.name}
          <Badge tone="primary">{examKindLabel(exam.kind, exam.terminal_no)}</Badge>
          <Badge>{EXAM_STATUS_LABEL[exam.status] ?? exam.status}</Badge>
        </h1>
        <p className="text-sm text-ink-muted">
          {exam.class_name}
          {exam.class_code ? ` (code ${exam.class_code})` : ""} · Academic year {exam.year_label} ·{" "}
          {bsDate(exam.start_date)} – {bsDate(exam.end_date)} · Weightage{" "}
          {exam.weightage === null ? "not set" : `${Number(exam.weightage)}%`}
        </p>
        <p className="text-xs text-ink-muted">
          Weightage of all {exam.class_name} exams in {exam.year_label}:{" "}
          {Number(exam.year_weightage_total)}%. The yearly result scales the weights to 100. Results
          use the full and pass marks below.
        </p>
      </div>
      {locked && (
        <p className="text-sm text-alert">This exam is closed; its setup cannot change.</p>
      )}
      {!locked && exam.missing_subjects > 0 && (
        <div className="flex flex-wrap items-center gap-3 rounded border border-line bg-surface p-3 text-sm">
          {exam.missing_subjects} subject
          {exam.missing_subjects === 1 ? " of the class is" : "s of the class are"} not in this
          exam.
          <Button variant="secondary" size="sm" loading={syncing} onClick={sync}>
            Add from class
          </Button>
        </div>
      )}
      <DataTable
        caption={`Marks Setup of ${exam.name}`}
        columns={columns}
        rows={rows}
        rowKey={(row) => row.id}
        status={status}
        onRetry={reload}
        emptyMessage="No subjects. Add subjects to the class first, then Add from class."
        footer={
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
        }
      />

      {editing && (
        <MarksSetupDialog
          open
          title={`${editing.subject_name}: ${exam.name}`}
          value={{
            credit_hours: asNumber(editing.credit_hours),
            components: editing.components.map((item) => ({
              component: item.component,
              full_marks: Number(item.full_marks),
              pass_marks: Number(item.pass_marks),
            })),
          }}
          allowed={allowed}
          onClose={() => setEditing(null)}
          onSave={async (value) => {
            await apiFetch(`/api/v1/exam-subjects/${editing.id}`, {
              method: "PUT",
              json: { ...value, paper_date: paperDate ? bsToAd(paperDate) : null },
            });
            setEditing(null);
            reload();
            toast.show("Marks Setup saved.");
          }}
        >
          <div className="w-48">
            <BsDatePicker
              label="Paper date"
              value={paperDate}
              onChange={setPaperDate}
              min={adToBs(exam.start_date)}
              max={adToBs(exam.end_date)}
            />
          </div>
        </MarksSetupDialog>
      )}

      <ConfirmDialog
        open={removing !== null}
        title="Remove subject"
        summary={removing ? `Remove ${removing.subject_name} from ${exam.name}?` : ""}
        confirmLabel="Remove"
        onCancel={() => setRemoving(null)}
        onConfirm={async () => {
          if (!removing) return;
          try {
            await apiFetch(`/api/v1/exam-subjects/${removing.id}`, { method: "DELETE" });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not remove.");
          }
          setRemoving(null);
          reload();
          toast.show("Subject removed from the exam.");
        }}
      />
    </div>
  );
}
