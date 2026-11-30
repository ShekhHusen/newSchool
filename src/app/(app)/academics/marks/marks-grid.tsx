"use client";

import { useCallback, useEffect, useMemo, useRef, useState, type KeyboardEvent } from "react";
import Link from "@/components/ui/app-link";
import { ArrowLeft } from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { controlClass } from "@/components/ui/field";
import { Pager } from "@/components/ui/pager";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { todayAd } from "@/lib/dates-bs";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import {
  liveRequestFor,
  marksKey,
  outcomeForError,
  waitingMarksCells,
  type NewSave,
} from "@/modules/attendance/offline/queue";
import { useOfflineSync } from "@/modules/attendance/offline/sync-provider";
import type { SyncResult } from "@/modules/attendance/schemas";
import { componentLabel } from "@/modules/grading/settings";
import {
  dropOtherMarksDrafts,
  loadMarksDraft,
  marksDraftKey,
  saveMarksDraft,
  savedInSnapshot,
  sheetFromPack,
  snapshotLabel,
  waitingAsDrafts,
} from "@/modules/marks/local";
import {
  cellKey,
  cellProblem,
  draftOf,
  editMode,
  nextCell,
  sameValue,
  STATUS_LABEL,
  valueOf,
  type CellDraft,
  type MarksSheet,
} from "@/modules/marks/schemas";

type Pending = "save" | "submit" | "unlock" | null;

/** Marks grid of one exam subject and section: type, Absent, Save, Submit; works offline. */
export function MarksGrid({
  examSubjectId,
  sectionId,
}: {
  examSubjectId: string;
  sectionId: string | null;
}) {
  const toast = useToast();
  const offline = useOfflineSync();
  const [sheet, setSheet] = useState<MarksSheet | null>(null);
  const [fromPack, setFromPack] = useState(false);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [version, setVersion] = useState(0);
  const [dirty, setDirty] = useState<Record<string, CellDraft>>({});
  const [restored, setRestored] = useState(0);
  const [pending, setPending] = useState<Pending>(null);
  const [saving, setSaving] = useState(false);
  const gridRef = useRef<HTMLTableElement>(null);
  const draftLoaded = useRef(false);
  const storageKey = marksDraftKey(offline.userId, examSubjectId, sectionId);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({
      examSubjectId,
      page: String(page),
      pageSize: String(pageSize),
    });
    if (sectionId) query.set("sectionId", sectionId);
    setStatus("loading");
    apiFetch<{ data: MarksSheet }>(`/api/v1/marks/sheet?${query.toString()}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setSheet(body.data);
        setFromPack(false);
        setStatus("ready");
      })
      .catch((cause) => {
        if (controller.signal.aborted) return;
        const local =
          cause instanceof ApiError && outcomeForError(cause.code, "").kind === "retry"
            ? sheetFromPack(offline.pack, examSubjectId, sectionId)
            : null;
        if (local) {
          setSheet(local);
          setFromPack(true);
          setStatus("ready");
        } else {
          setStatus("error");
        }
      });
    return () => controller.abort();
  }, [examSubjectId, sectionId, page, pageSize, version, offline.pack]);

  // A sheet from the offline pack is replaced by the server's sheet once the internet is
  // back, so the grid shows the marks saved on the server (C3).
  useEffect(() => {
    if (!fromPack) return;
    const reload = () => setVersion((value) => value + 1);
    window.addEventListener("online", reload);
    return () => window.removeEventListener("online", reload);
  }, [fromPack]);

  // Typed marks survive a reload or a lost tab (this user and sheet only).
  useEffect(() => {
    if (draftLoaded.current || !sheet) return;
    draftLoaded.current = true;
    dropOtherMarksDrafts(window.localStorage, offline.userId);
    const stored = loadMarksDraft(window.localStorage, storageKey);
    const count = Object.keys(stored).length;
    if (count > 0) {
      setDirty(stored);
      setRestored(count);
    }
  }, [sheet, storageKey, offline.userId]);
  useEffect(() => {
    if (draftLoaded.current) saveMarksDraft(window.localStorage, storageKey, dirty);
  }, [dirty, storageKey]);

  // A queued batch reached the server: reload when nothing is being typed.
  const dirtyCount = Object.keys(dirty).length;
  const dirtyRef = useRef(0);
  useEffect(() => {
    dirtyRef.current = dirtyCount;
  }, [dirtyCount]);
  useEffect(() => {
    if (offline.version > 0 && dirtyRef.current === 0) setVersion((value) => value + 1);
  }, [offline.version]);

  const waiting = useMemo(
    () => waitingMarksCells(offline.items, offline.userId, examSubjectId, sectionId),
    [offline.items, offline.userId, examSubjectId, sectionId],
  );
  const waitingDrafts = useMemo(() => waitingAsDrafts(waiting), [waiting]);

  const fullOf = useCallback(
    (component: string) =>
      sheet?.components.find((row) => row.component === component)?.full_marks ?? 0,
    [sheet],
  );
  const problems = useMemo(
    () =>
      Object.entries(dirty)
        .map(([key, draft]) => [key, cellProblem(draft, fullOf(key.split(":")[1] ?? ""))] as const)
        .filter(([, problem]) => problem !== null),
    [dirty, fullOf],
  );

  if (status === "error" && !sheet) {
    return (
      <div className="flex flex-col gap-2">
        <BackLink />
        <p className="text-sm text-alert">
          This marks sheet could not be opened. You can enter marks only for the subjects you teach,
          in an open exam.
        </p>
      </div>
    );
  }
  if (!sheet) return <p className="text-sm text-ink-muted">Loading…</p>;

  const mode = fromPack ? (sheet.status === "open" ? "edit" : "read") : editMode(sheet);
  const canType = mode !== "read";
  // Offline, a mark already saved on the server (pack snapshot) is read-only (C3).
  const lockedOffline = (studentId: string, component: string) =>
    fromPack && savedInSnapshot(sheet, studentId, component);
  const baseDraft = (studentId: string, component: string) => {
    const key = cellKey(studentId, component);
    return (
      waitingDrafts[key] ??
      draftOf(sheet.rows.find((row) => row.student_id === studentId)?.marks[component])
    );
  };
  const shown = (studentId: string, component: string) =>
    dirty[cellKey(studentId, component)] ?? baseDraft(studentId, component);

  function setCell(studentId: string, component: string, draft: CellDraft) {
    if (lockedOffline(studentId, component)) return;
    const key = cellKey(studentId, component);
    setDirty((current) => {
      const next = { ...current };
      const base = valueOf(baseDraft(studentId, component));
      if (cellProblem(draft, fullOf(component)) === null && sameValue(valueOf(draft), base)) {
        delete next[key];
      } else {
        next[key] = draft;
      }
      return next;
    });
  }

  function onKey(
    event: KeyboardEvent<HTMLInputElement>,
    row: number,
    col: number,
    studentId: string,
    component: string,
  ) {
    if (event.key === "a" || event.key === "A") {
      event.preventDefault();
      const current = shown(studentId, component);
      setCell(studentId, component, { text: "", absent: !current.absent });
      return;
    }
    if (event.key !== "Enter" && event.key !== "Tab") return;
    const target = nextCell(
      { row, col },
      { rows: sheet!.rows.length, cols: sheet!.components.length },
      event.shiftKey,
    );
    if (!target) return;
    event.preventDefault();
    gridRef.current
      ?.querySelector<HTMLInputElement>(`[data-cell="${target.row}-${target.col}"]`)
      ?.focus();
  }

  async function keepOnDevice(item: Omit<NewSave, "userId">, attempted: boolean, note: string) {
    try {
      await offline.enqueueSave(item, attempted);
      setDirty({});
      setRestored(0);
      toast.show(`Saved on this device. ${note}`);
    } catch {
      toast.show(
        "Could not keep the marks on this device. Do not close the page; try again.",
        "alert",
      );
    }
  }

  async function save(reason: string) {
    if (!sheet || dirtyCount === 0 || problems.length > 0) return;
    const at = new Date().toISOString();
    const cells = Object.entries(dirty)
      .filter(([key]) => !lockedOffline(key.split(":")[0] ?? "", key.split(":")[1] ?? ""))
      .map(([key, draft]) => {
        const [studentId, component] = key.split(":") as [string, string];
        const value = valueOf(draft);
        return {
          studentId,
          component,
          marks: value.marks,
          absent: value.absent,
          clientMarkedAt: at,
        };
      });
    if (cells.length === 0) {
      setDirty({});
      setRestored(0);
      toast.show("Nothing to save: those cells already have marks on the server.", "alert");
      return;
    }
    const item: Omit<NewSave, "userId"> = {
      batchId: newIdempotencyKey(),
      kind: "marks",
      sectionId: marksKey(examSubjectId, sectionId),
      label: `${sheet.subject_name} · ${sheet.class_name}${sheet.section_name ? ` ${sheet.section_name}` : ""} · ${sheet.exam_name}`,
      date: todayAd(),
      rows: [],
      deviceId: offline.deviceId ?? undefined,
      marks: {
        examSubjectId,
        sectionId,
        reason: mode === "correct" ? reason.trim() : null,
        rows: cells,
      },
    };
    setSaving(true);
    try {
      // T7.2 (D-140): while older saves of this sheet still wait on the device, this one
      // goes behind them in the queue, so an older save can never overwrite it later.
      if (waiting.length > 0) {
        await keepOnDevice(item, false, "It is sent after the saves already waiting on this device.");
        return;
      }
      if (fromPack || !navigator.onLine) {
        await keepOnDevice(item, false, "It is sent when the internet is back.");
        return;
      }
      // D-148: an online Save sends no device times, so it always applies.
      const live = liveRequestFor(item);
      const body = await apiFetch<{ data: SyncResult }>(live.url, {
        method: "PUT",
        idempotencyKey: item.batchId,
        retries: 1,
        json: live.body,
      });
      setDirty({});
      setRestored(0);
      const { applied, conflicts } = body.data;
      toast.show(
        conflicts.length > 0
          ? `Saved: ${applied}. ${conflicts.length} not changed: someone else changed them after you typed.`
          : `Saved: ${applied} mark(s).`,
        conflicts.length > 0 ? "alert" : undefined,
      );
      setVersion((value) => value + 1);
    } catch (cause) {
      const outcome = cause instanceof ApiError ? outcomeForError(cause.code, cause.message) : null;
      if (outcome?.kind === "retry") {
        const code = cause instanceof ApiError ? cause.code : "NETWORK";
        await keepOnDevice(item, code !== "OFFLINE", "It is sent when the internet is back.");
      } else if (outcome?.kind === "signed-out") {
        await keepOnDevice(item, false, "Sign in again to send it.");
      } else {
        throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
      }
    } finally {
      setSaving(false);
    }
  }

  async function sheetAction(kind: "submit" | "unlock", reason: string) {
    try {
      await apiFetch(`/api/v1/marks/${kind}`, {
        json: { examSubjectId, sectionId, ...(kind === "unlock" ? { reason } : {}) },
      });
      toast.show(kind === "submit" ? "Sent for verification. The marks are locked." : "Unlocked.");
      setVersion((value) => value + 1);
    } catch (cause) {
      throw new Error(cause instanceof ApiError ? cause.message : "Could not complete this.");
    }
  }

  const label = STATUS_LABEL[sheet.status] ?? STATUS_LABEL.open!;
  const confirmText: Record<
    Exclude<Pending, null>,
    { title: string; summary: string; label: string }
  > = {
    save: {
      title: mode === "correct" ? "Correct locked marks" : "Save marks",
      summary:
        mode === "correct"
          ? `Correct ${dirtyCount} locked mark(s)? The reason is kept in the audit trail.`
          : `Save ${dirtyCount} mark(s)?`,
      label: "Save",
    },
    submit: {
      title: "Submit for verification",
      summary:
        "Send all marks of this subject and section for verification? They are then locked; the Owner or Manager can unlock them.",
      label: "Submit",
    },
    unlock: {
      title: "Unlock marks",
      summary: "Unlock these submitted marks so they can be changed again?",
      label: "Unlock",
    },
  };

  return (
    <div className="flex flex-col gap-3 pb-20">
      <BackLink />
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="flex flex-wrap items-center gap-2 text-xl font-semibold">
          {sheet.subject_name} · {sheet.class_name}
          {sheet.section_name ? ` ${sheet.section_name}` : ""}
          <Badge tone={label.tone}>{label.text}</Badge>
        </h1>
        <div className="flex flex-wrap gap-2">
          {sheet.is_office && sheet.status === "submitted" && !fromPack && (
            <Button variant="secondary" onClick={() => setPending("unlock")}>
              Unlock
            </Button>
          )}
          {mode === "edit" && !fromPack && (
            <Button
              variant="secondary"
              onClick={() => setPending("submit")}
              disabled={dirtyCount > 0 || waiting.length > 0}
              disabledReason="Save the typed marks and wait for the sync first."
            >
              Submit for verification
            </Button>
          )}
        </div>
      </div>
      <p className="text-sm text-ink-muted">
        {sheet.exam_name}. Type marks, or press A for Absent. Enter or Tab moves down the column.{" "}
        {sheet.components
          .map((row) => `${componentLabel(row.component)} full ${row.full_marks}`)
          .join(" · ")}
      </p>
      {fromPack && !sheet.snapshot_at && (
        <p className="text-sm text-alert">
          No internet: marks already on the server are not shown here. Type only the marks you want
          to save; they are sent when the internet is back.
        </p>
      )}
      {fromPack && sheet.snapshot_at && (
        <p className="text-sm text-alert">
          No internet: showing the marks saved on the server as of{" "}
          {snapshotLabel(sheet.snapshot_at)}. Saved marks are read-only until the internet is back;
          type only the empty cells. They are sent when the internet is back.
        </p>
      )}
      {mode === "read" && !fromPack && (
        <p className="text-sm text-alert">
          {sheet.exam_status !== "open"
            ? "The exam is not open for marks."
            : "These marks are locked. Ask the Owner or Manager to unlock them."}
        </p>
      )}
      {mode === "correct" && (
        <p className="text-sm text-alert">
          Locked marks: as Owner you can correct them with a reason.
        </p>
      )}
      {restored > 0 && (
        <p className="flex flex-wrap items-center gap-2 text-sm">
          {restored} unsaved mark(s) restored from this device.
          <Button
            size="sm"
            variant="ghost"
            onClick={() => {
              setDirty({});
              setRestored(0);
            }}
          >
            Discard them
          </Button>
        </p>
      )}

      <div className="overflow-x-auto rounded border border-line bg-surface">
        <table ref={gridRef} className="w-full text-sm">
          <caption className="sr-only">Marks of {sheet.subject_name}</caption>
          <thead>
            <tr className="border-b border-line text-left text-ink-muted">
              <th className="px-2 py-2 font-medium">Roll</th>
              <th className="px-2 py-2 font-medium">Student</th>
              {sheet.components.map((row) => (
                <th key={row.component} className="px-2 py-2 font-medium">
                  {componentLabel(row.component)} ({row.full_marks})
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {sheet.rows.map((student, rowIndex) => (
              <tr key={student.student_id} className="border-b border-line">
                <td className="px-2 py-1">{student.roll_no ?? "—"}</td>
                <td className="px-2 py-1">{student.full_name}</td>
                {sheet.components.map((component, colIndex) => {
                  const key = cellKey(student.student_id, component.component);
                  const draft = shown(student.student_id, component.component);
                  const problem = dirty[key] ? cellProblem(dirty[key], component.full_marks) : null;
                  const locked = lockedOffline(student.student_id, component.component);
                  return (
                    <td key={component.component} className="px-2 py-1">
                      <div className="flex items-center gap-2">
                        <input
                          data-cell={`${rowIndex}-${colIndex}`}
                          aria-label={`${student.full_name} ${componentLabel(component.component)}`}
                          aria-invalid={problem ? true : undefined}
                          title={
                            problem ??
                            (locked ? "Saved on the server; change it when online." : undefined)
                          }
                          inputMode="decimal"
                          disabled={!canType || locked}
                          className={`${controlClass(Boolean(problem))} w-20 ${dirty[key] ? "border-primary" : ""}`}
                          value={draft.absent ? "AB" : draft.text}
                          readOnly={draft.absent}
                          onChange={(event) =>
                            setCell(student.student_id, component.component, {
                              text: event.target.value.slice(0, 7),
                              absent: false,
                            })
                          }
                          onKeyDown={(event) =>
                            onKey(
                              event,
                              rowIndex,
                              colIndex,
                              student.student_id,
                              component.component,
                            )
                          }
                        />
                        <label className="flex items-center gap-1 text-xs text-ink-muted">
                          <input
                            type="checkbox"
                            tabIndex={-1}
                            className="size-4 accent-primary"
                            disabled={!canType || locked}
                            checked={draft.absent}
                            onChange={(event) =>
                              setCell(student.student_id, component.component, {
                                text: "",
                                absent: event.target.checked,
                              })
                            }
                          />
                          Absent
                        </label>
                      </div>
                    </td>
                  );
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {!fromPack && (
        <Pager
          mode="offset"
          total={sheet.total}
          page={page}
          pageSize={pageSize}
          onPageChange={setPage}
          onPageSizeChange={(size) => {
            setPageSize(size);
            setPage(1);
          }}
        />
      )}

      {canType && (
        <div className="fixed inset-x-0 bottom-0 z-10 flex flex-wrap items-center justify-between gap-2 border-t border-line bg-surface px-4 py-2">
          <p className="text-sm" aria-live="polite">
            {dirtyCount} unsaved
            {waiting.length > 0 ? ` · ${waiting.length} saved on this device, waiting to sync` : ""}
            {!fromPack && sheet.empty > 0 ? ` · ${sheet.empty} empty on the server` : ""}
            {problems.length > 0 ? ` · ${problems.length} to fix` : ""}
          </p>
          <Button
            onClick={() => setPending("save")}
            loading={saving}
            disabled={dirtyCount === 0 || problems.length > 0}
            disabledReason={problems.length > 0 ? "Fix the marked cells first." : undefined}
          >
            Save
          </Button>
        </div>
      )}

      <ConfirmDialog
        open={pending !== null}
        title={pending ? confirmText[pending].title : ""}
        summary={pending ? confirmText[pending].summary : ""}
        confirmLabel={pending ? confirmText[pending].label : ""}
        reasonRequired={pending === "unlock" || (pending === "save" && mode === "correct")}
        onCancel={() => setPending(null)}
        onConfirm={async (reason) => {
          if (pending === "save") await save(reason);
          else if (pending) await sheetAction(pending, reason);
          setPending(null);
        }}
      />
    </div>
  );
}

function BackLink() {
  return (
    <Link
      href="/academics/marks"
      className="flex items-center gap-1 text-sm text-primary hover:underline"
    >
      <ArrowLeft className="size-4" aria-hidden />
      Marks Entry
    </Link>
  );
}
