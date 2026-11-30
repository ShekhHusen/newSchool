"use client";

import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import type { ExamRow } from "@/modules/exams/schemas";
import type { GradingConfig } from "@/modules/grading/settings";
import { STATUS_LABEL } from "@/modules/marks/schemas";
import type { ResultView, SheetList, SheetRow } from "@/modules/results/schemas";
import { useExamOptions } from "../exams/exam-options";
import { AttendancePanel } from "./attendance-panel";
import { ResultsTable } from "./results-table";

type Pending =
  | { kind: "verify"; sheet: SheetRow }
  | { kind: "unverify"; sheet: SheetRow }
  | { kind: "publish" }
  | { kind: "unpublish" }
  | null;

/** Verify marks sheets, publish terminal and yearly results; Owner unpublishes with a reason. */
export function ResultsPage({ isOwner }: { isOwner: boolean }) {
  const { years, classes } = useExamOptions();
  const [tab, setTab] = useState<"terminal" | "yearly">("terminal");
  const [pick, setPick] = useState({ yearId: "", classId: "", examId: "" });
  const [exams, setExams] = useState<ExamRow[]>([]);
  const [attendanceBox, setAttendanceBox] = useState<string | null>(null);

  useEffect(() => {
    apiFetch<{ data: GradingConfig }>("/api/v1/grading")
      .then((body) => setAttendanceBox(body.data.settings.attendance_box))
      .catch(() => setAttendanceBox(null));
  }, []);

  useEffect(() => {
    if (!pick.yearId && years[0]) setPick((current) => ({ ...current, yearId: years[0]!.value }));
  }, [years, pick.yearId]);

  useEffect(() => {
    if (!pick.yearId || !pick.classId) {
      setExams([]);
      return;
    }
    apiFetch<{ data: { rows: ExamRow[] } }>(
      `/api/v1/exams?yearId=${pick.yearId}&classId=${pick.classId}&pageSize=100`,
    )
      .then((body) => setExams(body.data.rows.filter((row) => row.status !== "draft")))
      .catch(() => setExams([]));
  }, [pick.yearId, pick.classId]);

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-xl font-semibold">Results</h1>
      <nav aria-label="Result kind" className="flex gap-1 border-b border-line">
        {(["terminal", "yearly"] as const).map((key) => (
          <button
            key={key}
            type="button"
            aria-current={tab === key ? "page" : undefined}
            onClick={() => setTab(key)}
            className={`-mb-px border-b-2 px-3 py-2 text-sm font-medium ${
              tab === key ? "border-primary text-primary" : "border-transparent text-ink-muted"
            }`}
          >
            {key === "terminal" ? "Terminal" : "Yearly"}
          </button>
        ))}
      </nav>
      <div className="flex flex-wrap items-end gap-3">
        <Select
          label="Academic year"
          className="w-full sm:w-40"
          options={years}
          value={pick.yearId}
          onChange={(event) =>
            setPick({ yearId: event.target.value, classId: pick.classId, examId: "" })
          }
        />
        <Select
          label="Class"
          className="w-full sm:w-48"
          options={classes}
          placeholder="Choose"
          value={pick.classId}
          onChange={(event) => setPick({ ...pick, classId: event.target.value, examId: "" })}
        />
        {tab === "terminal" && (
          <Select
            label="Exam"
            className="w-full sm:w-56"
            options={exams.map((row) => ({ value: row.id, label: row.name }))}
            placeholder={exams.length ? "Choose" : "No open exams"}
            value={pick.examId}
            onChange={(event) => setPick({ ...pick, examId: event.target.value })}
          />
        )}
      </div>
      {tab === "terminal" && pick.examId && <ExamPanel examId={pick.examId} isOwner={isOwner} />}
      {tab === "yearly" && pick.yearId && pick.classId && (
        <YearPanel yearId={pick.yearId} classId={pick.classId} isOwner={isOwner} />
      )}
      {attendanceBox === "entered" &&
        pick.yearId &&
        pick.classId &&
        (tab === "yearly" || pick.examId) && (
          <AttendancePanel
            yearId={pick.yearId}
            classId={pick.classId}
            examId={tab === "terminal" ? pick.examId : null}
          />
        )}
    </div>
  );
}

function usePaged<T>(url: string | null, version: number) {
  const [data, setData] = useState<T | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    if (!url) return;
    const controller = new AbortController();
    setStatus("loading");
    const sep = url.includes("?") ? "&" : "?";
    apiFetch<{ data: T }>(`${url}${sep}page=${page}&pageSize=${pageSize}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setData(body.data);
        setError(null);
        setStatus("ready");
      })
      .catch((cause) => {
        if (controller.signal.aborted) return;
        setError(cause instanceof ApiError ? cause.message : null);
        setStatus("error");
      });
    return () => controller.abort();
  }, [url, page, pageSize, version]);
  return {
    data,
    status,
    error,
    page,
    pageSize,
    setPage,
    setPageSize: (size: number) => {
      setPageSize(size);
      setPage(1);
    },
  };
}

function ExamPanel({ examId, isOwner }: { examId: string; isOwner: boolean }) {
  const toast = useToast();
  const [version, setVersion] = useState(0);
  const [pending, setPending] = useState<Pending>(null);
  const sheets = usePaged<SheetList>(`/api/v1/exams/${examId}/sheets`, version);
  const results = usePaged<ResultView>(`/api/v1/exams/${examId}/results`, version);
  const view = results.data;
  const published = view?.published === true;

  async function run(reason: string) {
    if (!pending) return;
    try {
      if (pending.kind === "verify" || pending.kind === "unverify") {
        await apiFetch(`/api/v1/marks/${pending.kind}`, {
          json: {
            examSubjectId: pending.sheet.exam_subject_id,
            sectionId: pending.sheet.section_id,
            ...(pending.kind === "unverify" ? { reason } : {}),
          },
        });
        toast.show(pending.kind === "verify" ? "Verified." : "Sent back to the teacher.");
      } else if (pending.kind === "publish") {
        await apiFetch(`/api/v1/exams/${examId}/results/publish`, { json: {} });
        toast.show("Results published. Marks of this exam are now locked.");
      } else {
        await apiFetch(`/api/v1/results/${view?.publication_id}/unpublish`, { json: { reason } });
        toast.show("Results unpublished.");
      }
    } catch (cause) {
      throw new Error(cause instanceof ApiError ? cause.message : "Could not complete this.");
    }
    setPending(null);
    setVersion((value) => value + 1);
  }

  const sheetColumns: Column<SheetRow>[] = [
    {
      key: "subject",
      header: "Subject",
      primary: true,
      cell: (row) => `${row.subject_name}${row.section_name ? ` · ${row.section_name}` : ""}`,
    },
    {
      key: "status",
      header: "Status",
      cell: (row) => {
        const label = STATUS_LABEL[row.status] ?? STATUS_LABEL.open!;
        return <Badge tone={label.tone}>{label.text}</Badge>;
      },
    },
    {
      key: "action",
      header: "",
      cell: (row) =>
        published ? null : row.status === "submitted" ? (
          <Button
            size="sm"
            variant="secondary"
            onClick={() => setPending({ kind: "verify", sheet: row })}
          >
            Verify
          </Button>
        ) : row.status === "verified" && isOwner ? (
          <Button
            size="sm"
            variant="ghost"
            onClick={() => setPending({ kind: "unverify", sheet: row })}
          >
            Send back
          </Button>
        ) : null,
    },
  ];

  const unverified = view?.unverified ?? 0;
  const confirm = pending
    ? {
        verify: {
          title: "Verify marks",
          summary: "Verify these marks? Only the Owner can send them back afterwards.",
          label: "Verify",
        },
        unverify: {
          title: "Send back",
          summary: "Send these verified marks back to the teacher? Give a reason.",
          label: "Send back",
        },
        publish: {
          title: "Publish results",
          summary: `Publish the results of ${view?.exam_name ?? "this exam"} for ${view?.total ?? 0} students? Marks and Marks Setup of this exam are then locked.`,
          label: "Publish",
        },
        unpublish: {
          title: "Unpublish results",
          summary:
            "Unpublish these results? Parents will no longer see them. Give a reason; it is kept in the audit trail.",
          label: "Unpublish",
        },
      }[pending.kind]
    : null;

  return (
    <div className="flex flex-col gap-4">
      <section className="flex flex-col gap-2">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h2 className="text-lg font-medium">Marks sheets</h2>
          <p className="text-sm text-ink-muted">
            {Object.entries(sheets.data?.counts ?? {})
              .map(([status, n]) => `${n} ${status}`)
              .join(" · ")}
          </p>
        </div>
        <DataTable
          caption="Marks sheets"
          columns={sheetColumns}
          rows={sheets.data?.rows ?? []}
          rowKey={(row) => `${row.exam_subject_id}:${row.section_id ?? ""}`}
          status={sheets.status}
          onRetry={() => setVersion((value) => value + 1)}
          emptyMessage="No subjects in this exam."
          footer={
            <Pager
              mode="offset"
              total={sheets.data?.total ?? 0}
              page={sheets.page}
              pageSize={sheets.pageSize}
              onPageChange={sheets.setPage}
              onPageSizeChange={sheets.setPageSize}
            />
          }
        />
      </section>
      <section className="flex flex-col gap-2">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h2 className="flex items-center gap-2 text-lg font-medium">
            Results
            <Badge tone={published ? "primary" : "neutral"}>
              {published ? "Published" : "Preview, not published"}
            </Badge>
          </h2>
          <div className="flex gap-2">
            {!published && (
              <Button
                onClick={() => setPending({ kind: "publish" })}
                disabled={!view || unverified > 0}
                disabledReason={`${unverified} sheet(s) are not verified yet.`}
              >
                Publish
              </Button>
            )}
            {published && view?.publication_id && <PrintLink publicationId={view.publication_id} />}
            {published && isOwner && (
              <Button variant="secondary" onClick={() => setPending({ kind: "unpublish" })}>
                Unpublish
              </Button>
            )}
          </div>
        </div>
        {!published && (
          <p className="text-sm text-ink-muted">
            The preview is calculated by the database from the marks entered so far; it changes
            until the results are published.
          </p>
        )}
        <ResultsTable
          view={view}
          status={results.status}
          page={results.page}
          pageSize={results.pageSize}
          onPage={results.setPage}
          onPageSize={results.setPageSize}
          onRetry={() => setVersion((value) => value + 1)}
        />
      </section>
      <ConfirmDialog
        open={pending !== null}
        title={confirm?.title ?? ""}
        summary={confirm?.summary ?? ""}
        confirmLabel={confirm?.label ?? ""}
        tone={pending?.kind === "unpublish" ? "danger" : "primary"}
        reasonRequired={pending?.kind === "unpublish" || pending?.kind === "unverify"}
        onCancel={() => setPending(null)}
        onConfirm={run}
      />
    </div>
  );
}

function YearPanel({
  yearId,
  classId,
  isOwner,
}: {
  yearId: string;
  classId: string;
  isOwner: boolean;
}) {
  const toast = useToast();
  const [version, setVersion] = useState(0);
  const [pending, setPending] = useState<"publish" | "unpublish" | null>(null);
  const results = usePaged<ResultView>(
    `/api/v1/results/yearly?yearId=${yearId}&classId=${classId}`,
    version,
  );
  const view = results.data;
  const published = view?.published === true;
  const modeLabel = { weighted: "with weightage", unweighted: "without weightage", terminal: "" };

  async function run(reason: string) {
    try {
      if (pending === "publish") {
        await apiFetch("/api/v1/results/yearly/publish", { json: { yearId, classId } });
        toast.show("Yearly result published.");
      } else {
        await apiFetch(`/api/v1/results/${view?.publication_id}/unpublish`, { json: { reason } });
        toast.show("Yearly result unpublished.");
      }
    } catch (cause) {
      throw new Error(cause instanceof ApiError ? cause.message : "Could not complete this.");
    }
    setPending(null);
    setVersion((value) => value + 1);
  }

  return (
    <section className="flex flex-col gap-2">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="flex items-center gap-2 text-lg font-medium">
          Yearly result {view?.mode ? modeLabel[view.mode] : ""}
          {view && !view.error && (
            <Badge tone={published ? "primary" : "neutral"}>
              {published ? "Published" : "Preview, not published"}
            </Badge>
          )}
        </h2>
        {!published && view && !view.error && (
          <Button onClick={() => setPending("publish")}>Publish yearly result</Button>
        )}
        <div className="flex gap-2">
          {published && view?.publication_id && <PrintLink publicationId={view.publication_id} />}
          {published && isOwner && (
            <Button variant="secondary" onClick={() => setPending("unpublish")}>
              Unpublish
            </Button>
          )}
        </div>
      </div>
      {view?.error && (
        <p className="text-sm text-alert">
          {view.error.charAt(0).toUpperCase() + view.error.slice(1)}.
        </p>
      )}
      {view?.exams && (
        <p className="text-sm text-ink-muted">
          From:{" "}
          {view.exams
            .map(
              (exam) =>
                `${exam.name}${view.mode === "weighted" ? ` (${Number(exam.weightage ?? 0)}%)` : ""}`,
            )
            .join(", ")}
        </p>
      )}
      {!view?.error && (
        <ResultsTable
          view={view}
          status={results.status}
          page={results.page}
          pageSize={results.pageSize}
          onPage={results.setPage}
          onPageSize={results.setPageSize}
          onRetry={() => setVersion((value) => value + 1)}
        />
      )}
      <ConfirmDialog
        open={pending !== null}
        title={pending === "publish" ? "Publish yearly result" : "Unpublish yearly result"}
        summary={
          pending === "publish"
            ? `Publish the yearly result for ${view?.total ?? 0} students?`
            : "Unpublish the yearly result? Give a reason; it is kept in the audit trail."
        }
        confirmLabel={pending === "publish" ? "Publish" : "Unpublish"}
        tone={pending === "unpublish" ? "danger" : "primary"}
        reasonRequired={pending === "unpublish"}
        onCancel={() => setPending(null)}
        onConfirm={run}
      />
    </section>
  );
}

function PrintLink({ publicationId }: { publicationId: string }) {
  return (
    <a
      href={`/academics/results/${publicationId}/marksheets`}
      target="_blank"
      rel="noreferrer"
      className="inline-flex h-tap items-center rounded border border-line-strong bg-surface px-4 text-sm font-medium hover:bg-bg sm:h-row"
    >
      Print marksheets
    </a>
  );
}
