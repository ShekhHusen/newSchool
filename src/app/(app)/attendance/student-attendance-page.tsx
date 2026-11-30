"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import Link from "@/components/ui/app-link";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { adToBs, bsToAd, todayBs } from "@/lib/dates-bs";
import {
  applyStatus,
  changedMarks,
  countMarks,
  fillUnmarked,
  studentLabel,
  type Mark,
} from "@/modules/attendance/marking";
import {
  overlayMarks,
  packSections,
  packSheet,
  packTypes,
} from "@/modules/attendance/offline/pack";
import {
  liveRequestFor,
  outcomeForError,
  waitingMarks,
  type NewSave,
} from "@/modules/attendance/offline/queue";
import { useOfflineSync } from "@/modules/attendance/offline/sync-provider";
import type {
  AttendanceSection,
  AttendanceType,
  SheetRow,
  StudentSheet,
  SyncResult,
} from "@/modules/attendance/schemas";
import { StatusPopup } from "./status-popup";

type Row = Mark & { no: string; roll: number | null; name: string; source: SheetRow["source"] };

const toRows = (sheet: StudentSheet): Row[] =>
  sheet.rows.map((row) => ({
    id: row.student_id,
    typeId: row.type_id,
    remark: row.remark,
    no: row.student_no,
    roll: row.roll_no,
    name: row.full_name,
    source: row.source,
  }));

/**
 * Student attendance (T2.2, D-054): pick section and BS day, Mark all present, tap a
 * Status for exceptions, Save. Built for a 360 px phone: one column, big tap rows,
 * sticky save bar.
 * Offline (T2.2b, D-022): a Save without internet goes to the device queue ("Saved on
 * this device") and syncs later; today's own class opens from the offline pack.
 */
export function StudentAttendancePage({ showEmployeeLink }: { showEmployeeLink: boolean }) {
  const toast = useToast();
  const { config } = useFormConfig("student_attendance");
  const remarkOn = Boolean(config?.fields.some((field) => field.key === "remark" && field.enabled));
  const offline = useOfflineSync();
  const { pack } = offline;
  const [serverSections, setServerSections] = useState<AttendanceSection[] | null>(null);
  const [serverTypes, setServerTypes] = useState<AttendanceType[] | null>(null);
  const sections = useMemo(
    () => serverSections ?? (pack ? packSections(pack) : []),
    [serverSections, pack],
  );
  const types = useMemo(() => serverTypes ?? (pack ? packTypes(pack) : []), [serverTypes, pack]);
  const [sectionId, setSectionId] = useState("");
  const [dayBs, setDayBs] = useState(todayBs());
  const [sheet, setSheet] = useState<StudentSheet | null>(null);
  const [rows, setRows] = useState<Row[]>([]);
  const [status, setStatus] = useState<"idle" | "loading" | "error" | "ready">("idle");
  const [editing, setEditing] = useState<Row | null>(null);
  const [saving, setSaving] = useState(false);
  const [version, setVersion] = useState(0);
  const [loadFailed, setLoadFailed] = useState(false);
  const [fromPack, setFromPack] = useState(false);
  // The latest waiting marks, read when a sheet arrives (kept out of the load effect's deps).
  const waitingRef = useRef((sectionKey: string, day: string) =>
    waitingMarks(offline.items, offline.userId, sectionKey, day),
  );
  useEffect(() => {
    waitingRef.current = (sectionKey, day) =>
      waitingMarks(offline.items, offline.userId, sectionKey, day);
  }, [offline.items, offline.userId]);

  useEffect(() => {
    // Offline these fail; the offline pack fills the picker and the types instead.
    apiFetch<{ data: { rows: AttendanceSection[] } }>("/api/v1/attendance/sections")
      .then((body) => setServerSections(body.data.rows))
      .catch(() => {
        if (navigator.onLine) toast.show("Could not load the classes.", "alert");
      });
    apiFetch<{ data: { rows: AttendanceType[] } }>(
      "/api/v1/attendance-types?for=student&pageSize=100",
    )
      .then((body) => setServerTypes(body.data.rows.filter((type) => type.is_active)))
      .catch(() => {
        if (navigator.onLine) toast.show("Could not load the attendance types.", "alert");
      });
  }, [toast]);

  useEffect(() => {
    const own = sections.find((row) => row.is_class_teacher) ?? sections[0];
    if (own) setSectionId((value) => value || own.section_id);
  }, [sections]);

  const date = dayBs ? bsToAd(dayBs) : "";
  useEffect(() => {
    if (!sectionId || !date) return;
    const controller = new AbortController();
    setStatus("loading");
    setLoadFailed(false);
    setFromPack(false);
    apiFetch<{ data: StudentSheet }>(
      `/api/v1/attendance/students?sectionId=${sectionId}&date=${date}`,
      { signal: controller.signal },
    )
      .then((body) => {
        setSheet(body.data);
        setRows(
          overlayMarks(toRows(body.data), waitingRef.current(body.data.section_id, body.data.date)),
        );
        setStatus("ready");
      })
      .catch((cause) => {
        if (controller.signal.aborted) return;
        setStatus("error");
        if (cause instanceof ApiError && outcomeForError(cause.code, "").kind === "retry")
          setLoadFailed(true);
      });
    return () => controller.abort();
  }, [sectionId, date, version]);

  // No internet: today's own class opens from the offline pack (read-only list, D-022).
  useEffect(() => {
    if (!loadFailed || !pack || !sectionId || !date) return;
    const offlineSheet = packSheet(pack, sectionId, date);
    if (!offlineSheet) return;
    setSheet(offlineSheet);
    setRows(overlayMarks(toRows(offlineSheet), waitingRef.current(sectionId, date)));
    setFromPack(true);
    setStatus("ready");
  }, [loadFailed, pack, sectionId, date]);

  // A confirmed school holiday: attendance is not taken (T5.1); weekly offs still mark.
  const holidayTitle = sheet?.holiday ?? null;
  const canEdit = Boolean(sheet?.can_edit) && !holidayTitle;
  // Marks saved on this device and not sent yet count as saved for this screen.
  const waiting = useMemo(
    () => (sheet ? waitingMarks(offline.items, offline.userId, sheet.section_id, sheet.date) : []),
    [offline.items, offline.userId, sheet],
  );

  const leaveTypes = types.filter((type) => type.is_leave).length;
  const typeById = useMemo(() => new Map(types.map((type) => [type.id, type])), [types]);
  const present = types.find((type) => type.code === "P");
  const holiday = types.find((type) => type.code === "H");
  const loaded = useMemo(
    () => (sheet ? overlayMarks(toRows(sheet), waiting) : []),
    [sheet, waiting],
  );
  const toSave = useMemo(() => changedMarks(rows, loaded), [rows, loaded]);
  const waitingIds = useMemo(() => new Set(waiting.map((row) => row.id)), [waiting]);
  const counts = countMarks(rows);
  const label = (type: AttendanceType) => studentLabel(type, leaveTypes);

  // A batch reached the server: reload the class from the server unless edits are open.
  const pendingEdits = useRef(0);
  useEffect(() => {
    pendingEdits.current = toSave.length;
  }, [toSave.length]);
  useEffect(() => {
    if (offline.version > 0 && pendingEdits.current === 0) setVersion((value) => value + 1);
  }, [offline.version]);

  async function keepOnDevice(item: Omit<NewSave, "userId">, attempted: boolean, note: string) {
    try {
      await offline.enqueueSave(item, attempted);
      toast.show(`Saved on this device. ${note}`);
    } catch {
      toast.show(
        "Could not keep the marks on this device. Do not close the page; try again.",
        "alert",
      );
    }
  }

  async function save() {
    if (!sheet || toSave.length === 0) return;
    const at = new Date().toISOString();
    const section = sections.find((row) => row.section_id === sheet.section_id);
    const item: Omit<NewSave, "userId"> = {
      batchId: newIdempotencyKey(),
      kind: "students",
      sectionId: sheet.section_id,
      label: section ? `${section.class_name} ${section.section_name}` : "Class",
      date: sheet.date,
      deviceId: offline.deviceId ?? undefined,
      rows: toSave.map((row) => ({
        id: row.id,
        typeId: row.typeId ?? "",
        remark: row.remark,
        clientMarkedAt: at,
      })),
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
      const { applied, conflicts } = body.data;
      if (conflicts.length > 0) {
        const who = conflicts[0]?.marked_by_name ?? "Someone";
        toast.show(
          `Saved to server: ${applied}. ${conflicts.length} not changed: ${who} already changed them after you marked.`,
          "alert",
        );
      } else {
        toast.show(`Saved to server: ${applied} student(s).`);
      }
      setVersion((value) => value + 1);
    } catch (cause) {
      const outcome = cause instanceof ApiError ? outcomeForError(cause.code, cause.message) : null;
      if (outcome?.kind === "retry") {
        // It may have reached the server (timeout): same batchId, the server dedupes.
        const code = cause instanceof ApiError ? cause.code : "NETWORK";
        await keepOnDevice(item, code !== "OFFLINE", "It is sent when the internet is back.");
      } else if (outcome?.kind === "signed-out") {
        await keepOnDevice(item, false, "Sign in again to send it.");
      } else {
        toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
      }
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="flex flex-col gap-3 pb-20">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Attendance</h1>
        {showEmployeeLink && (
          <Link className="text-sm font-medium text-primary" href="/attendance/employees">
            Employee attendance
          </Link>
        )}
      </div>
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
        <Select
          label="Class and section"
          value={sectionId}
          onChange={(event) => setSectionId(event.target.value)}
          placeholder={sections.length ? undefined : "No class to show"}
          options={sections.map((row) => ({
            value: row.section_id,
            label: `${row.class_name} ${row.section_name}`,
          }))}
        />
        <BsDatePicker label="Day" value={dayBs} onChange={setDayBs} max={todayBs()} required />
      </div>

      {holidayTitle ? (
        <p className="rounded border border-alert p-2 text-sm" role="status">
          <span className="font-medium text-alert">Holiday: {holidayTitle}</span>. The school is
          closed on {adToBs(sheet?.date ?? "")}; attendance is not taken and nobody is marked
          absent.
        </p>
      ) : (
        sheet?.day_off && (
          <p className="rounded border border-line bg-bg p-2 text-sm">
            {adToBs(sheet.date)} is a day off: <span className="font-medium">{sheet.day_off}</span>.
          </p>
        )
      )}
      {fromPack && pack && (
        <p className="rounded border border-line bg-bg p-2 text-sm">
          Offline. Class list saved on this device, last updated{" "}
          {new Date(pack.generated_at).toLocaleString("en-IN", {
            dateStyle: "medium",
            timeStyle: "short",
          })}
          . Marks are kept here and sent when the internet is back.
        </p>
      )}
      {waiting.length > 0 && (
        <p className="rounded border border-line bg-bg p-2 text-sm">
          {waiting.length} mark(s) saved on this device, waiting to sync.{" "}
          <Link className="font-medium text-primary" href="/sync">
            Pending Sync
          </Link>
        </p>
      )}
      {sheet && !canEdit && !holidayTitle && (
        <p className="text-sm text-ink-muted">
          View only. Teachers mark their own class within the edit window; the Owner or Manager can
          correct any day.
        </p>
      )}

      {status === "loading" && <p className="text-sm text-ink-muted">Loading…</p>}
      {status === "error" && (
        <EmptyState
          message={
            loadFailed
              ? "No internet. Offline, only today's own class (saved on this device) can be opened."
              : "Could not load this class."
          }
          action={<Button onClick={() => setVersion((value) => value + 1)}>Try again</Button>}
        />
      )}
      {status === "ready" && !holidayTitle && rows.length === 0 && (
        <EmptyState message="No active student in this section." />
      )}

      {status === "ready" && !holidayTitle && rows.length > 0 && (
        <>
          <div className="flex flex-wrap items-center gap-2">
            {canEdit && present && (
              <Button onClick={() => setRows(fillUnmarked(rows, present.id))}>
                Mark all present
              </Button>
            )}
            {canEdit && sheet?.day_off && holiday && (
              <Button variant="secondary" onClick={() => setRows(fillUnmarked(rows, holiday.id))}>
                Mark all holiday
              </Button>
            )}
            <span className="text-sm text-ink-muted">
              {types
                .filter((type) => counts.byType[type.id])
                .map((type) => `${label(type)} ${counts.byType[type.id]}`)
                .concat(counts.unmarked ? [`Not marked ${counts.unmarked}`] : [])
                .join(" · ")}
            </span>
          </div>

          <ul className="divide-y divide-line rounded border border-line bg-surface">
            <li className="hidden grid-cols-[6rem_4rem_1fr_8rem] gap-2 px-3 py-2 text-sm font-medium text-ink-muted sm:grid">
              <span>Student no.</span>
              <span>Roll</span>
              <span>Name</span>
              <span>Status</span>
            </li>
            {rows.map((row) => {
              const type = row.typeId ? typeById.get(row.typeId) : undefined;
              return (
                <li
                  key={row.id}
                  className="grid grid-cols-[1fr_auto] items-center gap-2 px-3 py-2 sm:grid-cols-[6rem_4rem_1fr_8rem]"
                >
                  <span className="hidden sm:block">{row.no}</span>
                  <span className="hidden sm:block">{row.roll ?? "—"}</span>
                  <span className="min-w-0">
                    <span className="block truncate font-medium">{row.name}</span>
                    <span className="block text-sm text-ink-muted sm:hidden">
                      {row.no ? `${row.no} · ` : ""}Roll {row.roll ?? "—"}
                    </span>
                    {row.remark && (
                      <span className="block truncate text-sm text-ink-muted">{row.remark}</span>
                    )}
                  </span>
                  <button
                    type="button"
                    className="h-tap min-w-[6.5rem] rounded border border-line-strong px-2 text-left disabled:opacity-60"
                    disabled={!canEdit}
                    onClick={() => setEditing(row)}
                    aria-label={`Status of ${row.name}`}
                  >
                    {type ? (
                      <Badge
                        tone={
                          type.code === "P" ? "primary" : type.code === "A" ? "alert" : "neutral"
                        }
                      >
                        {label(type)}
                      </Badge>
                    ) : (
                      <span className="text-sm text-ink-muted">Tap to mark</span>
                    )}
                    {row.source === "leave" && <span className="ml-1 text-xs">(applied)</span>}
                    {waitingIds.has(row.id) && <span className="ml-1 text-xs">(on device)</span>}
                  </button>
                </li>
              );
            })}
          </ul>
        </>
      )}

      {canEdit && status === "ready" && rows.length > 0 && (
        <div className="fixed inset-x-0 bottom-0 z-10 flex items-center justify-between gap-2 border-t border-line bg-surface px-4 py-2">
          <span className="text-sm text-ink-muted">
            {toSave.length ? `${toSave.length} change(s) to save` : "No changes"}
          </span>
          <Button loading={saving} disabled={toSave.length === 0} onClick={save}>
            Save
          </Button>
        </div>
      )}

      {editing && (
        <StatusPopup
          open
          title={`${editing.name} · Roll ${editing.roll ?? "—"}`}
          types={types}
          labelOf={label}
          current={editing.typeId}
          currentRemark={editing.remark}
          remarkOn={remarkOn}
          onClose={() => setEditing(null)}
          onSave={(type, remark) => {
            setRows(applyStatus(rows, editing.id, type, remarkOn ? remark : ""));
            setEditing(null);
          }}
        />
      )}
    </div>
  );
}
