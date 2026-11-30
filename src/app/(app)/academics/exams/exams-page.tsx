"use client";

import { useEffect, useState } from "react";
import Link from "@/components/ui/app-link";
import { useRouter } from "next/navigation";
import { Plus } from "lucide-react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { RecordForm } from "@/components/form-config/record-form";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import type { FieldValue } from "@/modules/form-config/field-config";
import {
  EXAM_KINDS,
  EXAM_STATUS_LABEL,
  examKindLabel,
  type ExamKind,
  type ExamRow,
} from "@/modules/exams/schemas";
import { RowActions } from "../row-actions";
import { bsDate, useExamOptions } from "./exam-options";

const TERMINALS = [1, 2, 3, 4].map((n) => ({ value: String(n), label: `Terminal ${n}` }));
const SUGGESTED_NAME: Record<string, string> = {
  "1": "First Terminal",
  "2": "Second Terminal",
  "3": "Third Terminal",
  "4": "Fourth Terminal",
  final: "Final Exam",
};

/** Exams and Tests: server-paged list with filters, create and edit (O/M). */
export function ExamsPage() {
  const toast = useToast();
  const router = useRouter();
  const { config, replace } = useFormConfig("exams");
  const { years, classes } = useExamOptions();
  const [filters, setFilters] = useState({ yearId: "", classId: "", kind: "" });
  const [rows, setRows] = useState<ExamRow[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [form, setForm] = useState<{ exam: ExamRow | null } | null>(null);
  const [draft, setDraft] = useState({ yearId: "", classId: "", kind: "terminal", terminalNo: "" });
  const [deleting, setDeleting] = useState<ExamRow | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ page: String(page), pageSize: String(pageSize) });
    if (filters.yearId) query.set("yearId", filters.yearId);
    if (filters.classId) query.set("classId", filters.classId);
    if (filters.kind) query.set("kind", filters.kind);
    setStatus("loading");
    apiFetch<{ data: { rows: ExamRow[]; total: number } }>(`/api/v1/exams?${query.toString()}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [filters, page, pageSize, version]);

  const setFilter = (key: keyof typeof filters, value: string) => {
    setPage(1);
    setFilters((current) => ({ ...current, [key]: value }));
  };

  function openCreate() {
    setDraft({
      yearId: filters.yearId || years[0]?.value || "",
      classId: filters.classId,
      kind: "terminal",
      terminalNo: "",
    });
    setForm({ exam: null });
  }

  const columns: Column<ExamRow>[] = [
    {
      key: "name",
      header: "Exam",
      primary: true,
      cell: (row) => (
        <span className="flex flex-wrap items-center gap-1">
          <Link href={`/academics/exams/${row.id}`} className="text-primary hover:underline">
            {row.name}
          </Link>
          <Badge tone="primary">{examKindLabel(row.kind, row.terminal_no)}</Badge>
        </span>
      ),
    },
    { key: "class", header: "Class", cell: (row) => row.class_name },
    { key: "year", header: "Year", lowPriority: true, cell: (row) => row.year_label },
    {
      key: "dates",
      header: "Dates",
      cell: (row) => `${bsDate(row.start_date)} – ${bsDate(row.end_date)}`,
    },
    {
      key: "weightage",
      header: "Weightage",
      numeric: true,
      cell: (row) => (row.weightage === null ? "—" : `${Number(row.weightage)}%`),
    },
    {
      key: "subjects",
      header: "Subjects",
      numeric: true,
      lowPriority: true,
      cell: (row) => String(row.subject_count),
    },
    {
      key: "status",
      header: "Status",
      cell: (row) => <Badge>{EXAM_STATUS_LABEL[row.status] ?? row.status}</Badge>,
    },
    {
      key: "actions",
      header: "",
      cell: (row) => (
        <RowActions
          label={`Actions for ${row.name}`}
          items={[
            { label: "Marks Setup", run: () => router.push(`/academics/exams/${row.id}`) },
            ...(row.status !== "closed"
              ? [{ label: "Edit", run: () => setForm({ exam: row }) }]
              : []),
            ...(row.status === "draft" ? [{ label: "Delete", run: () => setDeleting(row) }] : []),
          ]}
        />
      ),
    },
  ];

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Exams and Tests</h1>
        <div className="flex gap-2">
          {config && <ConfigureFields config={config} onSaved={replace} />}
          <Button onClick={openCreate} disabled={!config}>
            <Plus className="size-4" aria-hidden />
            New exam
          </Button>
        </div>
      </div>
      <div className="flex flex-wrap items-end gap-3">
        <Select
          label="Academic year"
          className="w-full sm:w-40"
          options={years}
          placeholder="All years"
          value={filters.yearId}
          onChange={(event) => setFilter("yearId", event.target.value)}
        />
        <Select
          label="Class"
          className="w-full sm:w-48"
          options={classes}
          placeholder="All classes"
          value={filters.classId}
          onChange={(event) => setFilter("classId", event.target.value)}
        />
        <Select
          label="Kind"
          className="w-full sm:w-40"
          options={EXAM_KINDS}
          placeholder="All kinds"
          value={filters.kind}
          onChange={(event) => setFilter("kind", event.target.value)}
        />
      </div>
      <DataTable
        caption="Exams and tests"
        columns={columns}
        rows={rows}
        rowKey={(row) => row.id}
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No exams yet. Use New exam to create Terminal 1."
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

      {config && form && (
        <RecordForm
          open
          title={form.exam ? `Edit ${form.exam.name}` : "New exam"}
          fields={config.fields}
          record={form.exam as Record<string, unknown> | null}
          submitLabel={form.exam ? "Save" : "Create exam"}
          onClose={() => setForm(null)}
          extraBody={(): Record<string, FieldValue> =>
            form.exam
              ? {}
              : {
                  academic_year_id: draft.yearId,
                  class_id: draft.classId,
                  kind: draft.kind,
                  terminal_no:
                    draft.kind === "terminal" && draft.terminalNo ? Number(draft.terminalNo) : null,
                }
          }
          onSubmit={async (body) => {
            if (form.exam) {
              await apiFetch(`/api/v1/exams/${form.exam.id}`, { method: "PATCH", json: body });
              setForm(null);
              setVersion((value) => value + 1);
              toast.show("Exam saved.");
              return;
            }
            const created = await apiFetch<{ data: { id: string } }>("/api/v1/exams", {
              json: body,
            });
            setForm(null);
            toast.show("Exam created. Check its Marks Setup.");
            router.push(`/academics/exams/${created.data.id}`);
          }}
        >
          {!form.exam && (
            <>
              <Select
                label="Academic year"
                required
                options={years}
                placeholder="Choose"
                value={draft.yearId}
                onChange={(event) => setDraft({ ...draft, yearId: event.target.value })}
              />
              <Select
                label="Class"
                required
                options={classes}
                placeholder="Choose"
                value={draft.classId}
                onChange={(event) => setDraft({ ...draft, classId: event.target.value })}
              />
              <Select
                label="Kind"
                required
                options={EXAM_KINDS}
                value={draft.kind}
                onChange={(event) =>
                  setDraft({ ...draft, kind: event.target.value as ExamKind, terminalNo: "" })
                }
              />
              {draft.kind === "terminal" ? (
                <Select
                  label="Terminal"
                  required
                  options={TERMINALS}
                  placeholder="Choose"
                  value={draft.terminalNo}
                  onChange={(event) => setDraft({ ...draft, terminalNo: event.target.value })}
                  hint={
                    SUGGESTED_NAME[suggestionKey(draft)]
                      ? `Suggested name: ${SUGGESTED_NAME[suggestionKey(draft)]}`
                      : undefined
                  }
                />
              ) : (
                <p className="self-end pb-2 text-xs text-ink-muted">
                  {draft.kind === "final"
                    ? `One final per class and year. Suggested name: ${SUGGESTED_NAME.final}`
                    : "Class tests: as many as needed."}
                </p>
              )}
              <p className="text-xs text-ink-muted sm:col-span-2">
                The class subjects with their marks and credit hours are copied into the new exam;
                change them in its Marks Setup.
              </p>
            </>
          )}
        </RecordForm>
      )}

      <ConfirmDialog
        open={deleting !== null}
        title="Delete exam"
        tone="danger"
        summary={
          deleting ? `Delete ${deleting.name} (${deleting.class_name}) and its Marks Setup?` : ""
        }
        confirmLabel="Delete"
        onCancel={() => setDeleting(null)}
        onConfirm={async () => {
          if (!deleting) return;
          try {
            await apiFetch(`/api/v1/exams/${deleting.id}`, { method: "DELETE" });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not delete.");
          }
          setDeleting(null);
          setVersion((value) => value + 1);
          toast.show("Exam deleted.");
        }}
      />
    </div>
  );
}

const suggestionKey = (draft: { kind: string; terminalNo: string }) =>
  draft.kind === "terminal" ? draft.terminalNo : draft.kind;
