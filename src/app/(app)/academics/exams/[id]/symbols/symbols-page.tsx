"use client";

import { useEffect, useState } from "react";
import Link from "@/components/ui/app-link";
import { ArrowLeft, Printer } from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { controlClass } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import { SYMBOL_RE, type SymbolPage, type SymbolRow } from "@/modules/exams/numbers";
import { EXAM_STATUS_LABEL, type ExamDetail } from "@/modules/exams/schemas";
import { RowActions } from "../../../row-actions";

type ClassOption = { value: string; label: string; sections: { value: string; label: string }[] };
type Pending = "open" | "draft" | "missing" | "all" | null;

const CONFIRM: Record<Exclude<Pending, null>, { title: string; summary: string; label: string }> = {
  open: {
    title: "Open exam",
    summary:
      "Open this exam? Symbol numbers are then locked: only the Owner can change one, with a reason.",
    label: "Open exam",
  },
  draft: {
    title: "Back to draft",
    summary: "Put this exam back to draft? Symbol numbers can then be regenerated.",
    label: "Back to draft",
  },
  missing: {
    title: "Generate symbol numbers",
    summary: "Make symbol numbers from the saved pattern for every student who has none?",
    label: "Generate",
  },
  all: {
    title: "Regenerate all",
    summary:
      "Rebuild every generated symbol number from the saved pattern? Numbers typed by hand are kept.",
    label: "Regenerate",
  },
};

/** Symbol numbers of one exam (generate, edit, lock) and admit card printing. */
export function SymbolsPage({ examId, isOwner }: { examId: string; isOwner: boolean }) {
  const toast = useToast();
  const [exam, setExam] = useState<ExamDetail | null>(null);
  const [missing, setMissing] = useState(false);
  const [sections, setSections] = useState<{ value: string; label: string }[]>([]);
  const [sectionId, setSectionId] = useState("");
  const [data, setData] = useState<SymbolPage | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [version, setVersion] = useState(0);
  const [pending, setPending] = useState<Pending>(null);
  const [editing, setEditing] = useState<SymbolRow | null>(null);
  const [symbolText, setSymbolText] = useState("");
  const [reason, setReason] = useState("");
  const [editError, setEditError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [instructions, setInstructions] = useState("");
  const [perPage, setPerPage] = useState("2");

  useEffect(() => {
    apiFetch<{ data: ExamDetail }>(`/api/v1/exams/${examId}`)
      .then((body) => setExam(body.data))
      .catch(() => setMissing(true));
  }, [examId, version]);

  useEffect(() => {
    if (!exam) return;
    apiFetch<{ data: { rows: ClassOption[] } }>("/api/v1/classes/options")
      .then((body) =>
        setSections(body.data.rows.find((row) => row.value === exam.class_id)?.sections ?? []),
      )
      .catch(() => setSections([]));
  }, [exam]);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ page: String(page), pageSize: String(pageSize) });
    if (sectionId) query.set("sectionId", sectionId);
    setStatus("loading");
    apiFetch<{ data: SymbolPage }>(`/api/v1/exams/${examId}/symbols?${query.toString()}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setData(body.data);
        setInstructions((current) => (version === 0 ? (body.data.instructions ?? "") : current));
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [examId, sectionId, page, pageSize, version]);

  if (missing) return <p className="text-sm text-alert">This exam was not found.</p>;
  if (!exam) return <p className="text-sm text-ink-muted">Loading…</p>;
  const locked = exam.status !== "draft";
  const canEditSymbol = !locked || isOwner;
  const reload = () => setVersion((value) => value + 1);

  async function runPending() {
    if (!pending) return;
    try {
      if (pending === "open" || pending === "draft") {
        await apiFetch(`/api/v1/exams/${examId}/status`, { json: { status: pending } });
        toast.show(
          pending === "open" ? "Exam opened. Symbol numbers are locked." : "Exam is a draft again.",
        );
      } else {
        const body = await apiFetch<{ data: { generated: number; skipped_no_roll: number } }>(
          `/api/v1/exams/${examId}/symbols/generate`,
          { json: { mode: pending } },
        );
        toast.show(
          `${body.data.generated} symbol number${body.data.generated === 1 ? "" : "s"} made` +
            (body.data.skipped_no_roll > 0
              ? `; ${body.data.skipped_no_roll} without a roll skipped.`
              : "."),
        );
      }
    } catch (cause) {
      throw new Error(cause instanceof ApiError ? cause.message : "Could not complete this.");
    }
    setPending(null);
    reload();
  }

  async function saveSymbol() {
    if (!editing) return;
    setEditError(null);
    const value = symbolText.trim();
    if (!SYMBOL_RE.test(value)) return setEditError("1 to 30 letters, digits, - or /.");
    if (locked && reason.trim().length < 3)
      return setEditError("Give a reason for changing a locked number.");
    setSaving(true);
    try {
      await apiFetch(`/api/v1/exams/${examId}/symbols`, {
        method: "PUT",
        json: { studentId: editing.student_id, symbolNo: value, reason: reason.trim() || null },
      });
      setEditing(null);
      reload();
      toast.show("Symbol number saved.");
    } catch (cause) {
      setEditError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  }

  async function saveInstructions() {
    try {
      await apiFetch("/api/v1/grading/admit-card-instructions", {
        method: "PUT",
        json: { text: instructions },
      });
      toast.show("Instructions saved.");
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
    }
  }

  const columns: Column<SymbolRow>[] = [
    {
      key: "section",
      header: "Section",
      lowPriority: true,
      cell: (row) => row.section_name ?? "—",
    },
    {
      key: "roll",
      header: "Roll",
      numeric: true,
      cell: (row) => (row.roll_no === null ? "—" : String(row.roll_no)),
    },
    { key: "name", header: "Student", primary: true, cell: (row) => row.full_name },
    {
      key: "symbol",
      header: "Symbol no.",
      cell: (row) => (
        <span className="flex items-center gap-1">
          {row.symbol_no ?? "—"}
          {row.is_manual && <Badge>Typed</Badge>}
        </span>
      ),
    },
    ...(canEditSymbol
      ? [
          {
            key: "actions",
            header: "",
            cell: (row: SymbolRow) => (
              <RowActions
                label={`Actions for ${row.full_name}`}
                items={[
                  {
                    label: "Edit symbol number",
                    run: () => {
                      setSymbolText(row.symbol_no ?? "");
                      setReason("");
                      setEditError(null);
                      setEditing(row);
                    },
                  },
                ]}
              />
            ),
          },
        ]
      : []),
  ];

  const printHref = `/academics/exams/${examId}/admit-cards?perPage=${perPage}${
    sectionId ? `&sectionId=${sectionId}` : ""
  }`;

  return (
    <div className="flex flex-col gap-4">
      <Link
        href={`/academics/exams/${examId}`}
        className="flex items-center gap-1 text-sm text-primary hover:underline"
      >
        <ArrowLeft className="size-4" aria-hidden />
        Marks Setup
      </Link>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="flex flex-wrap items-center gap-2 text-xl font-semibold">
          Symbol numbers: {exam.name}
          <Badge tone={locked ? "alert" : "neutral"}>
            {EXAM_STATUS_LABEL[exam.status] ?? exam.status}
            {locked ? " · locked" : ""}
          </Badge>
        </h1>
        <div className="flex flex-wrap gap-2">
          {exam.status === "draft" && (
            <>
              <Button variant="secondary" onClick={() => setPending("missing")}>
                Generate missing
              </Button>
              <Button variant="secondary" onClick={() => setPending("all")}>
                Regenerate all
              </Button>
              <Button onClick={() => setPending("open")}>Open exam</Button>
            </>
          )}
          {exam.status === "open" && isOwner && (
            <Button variant="secondary" onClick={() => setPending("draft")}>
              Back to draft
            </Button>
          )}
        </div>
      </div>
      <p className="text-sm text-ink-muted">
        {exam.class_name} · Academic year {exam.year_label}. Numbers come from the pattern saved in
        Administration &gt; Number Series and are unique in this exam.
        {locked && !isOwner ? " The exam is open: only the Owner can change a number." : ""}
      </p>
      {data && (data.without_roll > 0 || data.without_symbol > 0) && (
        <p className="text-sm text-alert">
          {data.without_symbol} without a symbol number · {data.without_roll} without a roll number
          {data.without_roll > 0 && (
            <>
              {" "}
              (
              <Link href="/academics/roll-numbers" className="underline">
                Roll Numbers
              </Link>
              )
            </>
          )}
        </p>
      )}
      <div className="flex flex-wrap items-end gap-3">
        {sections.length > 0 && (
          <Select
            label="Section"
            className="w-full sm:w-32"
            options={sections}
            placeholder="All"
            value={sectionId}
            onChange={(event) => {
              setPage(1);
              setSectionId(event.target.value);
            }}
          />
        )}
        <Select
          label="Cards per A4 page"
          className="w-full sm:w-40"
          options={[
            { value: "1", label: "1 per page" },
            { value: "2", label: "2 per page" },
          ]}
          value={perPage}
          onChange={(event) => setPerPage(event.target.value)}
        />
        <a
          href={printHref}
          target="_blank"
          rel="noreferrer"
          className="inline-flex h-tap items-center gap-2 rounded border border-line-strong bg-surface px-4 text-sm font-medium hover:bg-bg sm:h-row"
        >
          <Printer className="size-4" aria-hidden />
          Print admit cards
        </a>
      </div>
      <DataTable
        caption={`Symbol numbers of ${exam.name}`}
        columns={columns}
        rows={data?.rows ?? []}
        rowKey={(row) => row.student_id}
        status={status}
        onRetry={reload}
        emptyMessage="No active students in this class."
        footer={
          <Pager
            mode="offset"
            total={data?.total ?? 0}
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

      <section className="flex flex-col gap-2 rounded border border-line bg-surface p-4">
        <label htmlFor="admit-instructions" className="text-sm font-medium">
          Instructions on the admit card (all exams)
        </label>
        <textarea
          id="admit-instructions"
          rows={3}
          maxLength={600}
          className={controlClass(false)}
          value={instructions}
          onChange={(event) => setInstructions(event.target.value)}
        />
        <div>
          <Button variant="secondary" size="sm" onClick={saveInstructions}>
            Save instructions
          </Button>
        </div>
      </section>

      <Modal
        open={editing !== null}
        onClose={() => setEditing(null)}
        dismissible={!saving}
        title={editing ? `Symbol number: ${editing.full_name}` : ""}
        footer={
          <>
            <Button variant="secondary" onClick={() => setEditing(null)} disabled={saving}>
              Cancel
            </Button>
            <Button onClick={saveSymbol} loading={saving}>
              Save
            </Button>
          </>
        }
      >
        <div className="flex flex-col gap-3">
          <Input
            label="Symbol number"
            value={symbolText}
            maxLength={30}
            onChange={(event) => setSymbolText(event.target.value)}
            data-autofocus
          />
          {locked && (
            <Input
              label="Reason (the exam is open)"
              required
              value={reason}
              maxLength={300}
              onChange={(event) => setReason(event.target.value)}
            />
          )}
          {editError && <p className="text-sm text-alert">{editError}</p>}
        </div>
      </Modal>

      <ConfirmDialog
        open={pending !== null}
        title={pending ? CONFIRM[pending].title : ""}
        tone={pending === "all" ? "danger" : "primary"}
        summary={pending ? CONFIRM[pending].summary : ""}
        confirmLabel={pending ? CONFIRM[pending].label : ""}
        onCancel={() => setPending(null)}
        onConfirm={runPending}
      />
    </div>
  );
}
