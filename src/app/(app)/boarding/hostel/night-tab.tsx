"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import Link from "@/components/ui/app-link";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { adToBs, bsToAd, formatBs, todayBs } from "@/lib/dates-bs";
import { applyStatus, changedMarks, countMarks, fillUnmarked, type Mark } from "@/modules/attendance/marking";
import { overlayMarks } from "@/modules/attendance/offline/pack";
import {
  liveRequestFor,
  outcomeForError,
  waitingMarks,
  type NewSave,
} from "@/modules/attendance/offline/queue";
import { useOfflineSync } from "@/modules/attendance/offline/sync-provider";
import type { OfflinePack, SyncResult } from "@/modules/attendance/schemas";
import {
  NIGHT_STATUSES,
  nightStatusLabel,
  prefillOutpass,
  type NightSheet,
  type NightStatus,
} from "@/modules/hostel/schemas";
import { useHostelOptions } from "./hostel-options";
import { NightOverview } from "./night-overview";

type Row = Mark & {
  no: string;
  name: string;
  place: string;
  by: string | null;
  outpass: boolean;
  health: boolean;
};

const toRows = (sheet: NightSheet): Row[] =>
  sheet.rows.map((row) => ({
    id: row.student_id,
    typeId: row.status,
    remark: row.remark,
    no: row.student_no,
    name: row.full_name,
    place: `Room ${row.room_no} · Bed ${row.bed_no}`,
    by: row.marked_by_name,
    outpass: Boolean(row.outpass),
    health: Boolean(row.health_rest),
  }));

/** Today's roster of a warden's hostel from the offline pack (unmarked), or null. */
function packNightSheet(pack: OfflinePack, hostelId: string, date: string): NightSheet | null {
  if (date !== pack.today) return null;
  const hostel = pack.hostels?.find((row) => row.hostel_id === hostelId);
  if (!hostel) return null;
  return {
    hostel_id: hostel.hostel_id,
    hostel_name: hostel.hostel_name,
    hostel_type: "mixed",
    date,
    can_edit: true,
    holiday: null,
    rows: hostel.students.map((student) => ({
      student_id: student.id,
      student_no: "",
      full_name: student.full_name,
      class_name: null,
      section_name: null,
      room_no: student.room_no,
      floor: 0,
      bed_no: student.bed_no,
      status: null,
      remark: null,
      marked_at: null,
      marked_by_name: null,
    })),
  };
}

const tone = (status: string | null) =>
  status === "present" ? "primary" : status === "absent" ? "alert" : "neutral";

/**
 * Night roll call (T6.2, D-134): pick the hostel and the BS night, Mark all present, tap a
 * student for Absent / On leave / Sick with a remark, Save. A holiday does not block. Offline
 * (D-022) a warden's save of today goes to the device queue and syncs later; marks still on
 * the device show again when the page is opened. Below: missing roll calls and absent / sick.
 */
export function NightTab({ office }: { office: boolean }) {
  const toast = useToast();
  const offline = useOfflineSync();
  const { pack } = offline;
  const serverHostels = useHostelOptions();
  const hostels = useMemo(
    () =>
      serverHostels.length
        ? serverHostels.map((row) => ({ id: row.id, name: row.name }))
        : (pack?.hostels ?? []).map((row) => ({ id: row.hostel_id, name: row.hostel_name })),
    [serverHostels, pack],
  );
  const [hostelId, setHostelId] = useState("");
  const [dayBs, setDayBs] = useState(todayBs());
  const [sheet, setSheet] = useState<NightSheet | null>(null);
  const [rows, setRows] = useState<Row[]>([]);
  const [status, setStatus] = useState<"idle" | "loading" | "error" | "ready">("idle");
  const [loadFailed, setLoadFailed] = useState(false);
  const [fromPack, setFromPack] = useState(false);
  const [editing, setEditing] = useState<Row | null>(null);
  const [saving, setSaving] = useState(false);
  const [version, setVersion] = useState(0);
  const waitingRef = useRef((key: string, day: string) =>
    waitingMarks(offline.items, offline.userId, key, day),
  );
  useEffect(() => {
    waitingRef.current = (key, day) => waitingMarks(offline.items, offline.userId, key, day);
  }, [offline.items, offline.userId]);

  useEffect(() => {
    if (hostels[0]) setHostelId((value) => value || hostels[0]?.id || "");
  }, [hostels]);

  const date = dayBs ? bsToAd(dayBs) : "";
  useEffect(() => {
    if (!hostelId || !date) return;
    const controller = new AbortController();
    setStatus("loading");
    setLoadFailed(false);
    setFromPack(false);
    apiFetch<{ data: NightSheet }>(`/api/v1/hostel-night?hostelId=${hostelId}&date=${date}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setSheet(body.data);
        setRows(
          prefillOutpass(
            overlayMarks(toRows(body.data), waitingRef.current(body.data.hostel_id, date)),
            body.data,
          ),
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
  }, [hostelId, date, version]);

  // No internet: today's roster of the warden's own hostel from the offline pack.
  useEffect(() => {
    if (!loadFailed || !pack || !hostelId || !date) return;
    const offlineSheet = packNightSheet(pack, hostelId, date);
    if (!offlineSheet) return;
    setSheet(offlineSheet);
    setRows(overlayMarks(toRows(offlineSheet), waitingRef.current(hostelId, date)));
    setFromPack(true);
    setStatus("ready");
  }, [loadFailed, pack, hostelId, date]);

  const waiting = useMemo(
    () => (sheet ? waitingMarks(offline.items, offline.userId, sheet.hostel_id, sheet.date) : []),
    [offline.items, offline.userId, sheet],
  );
  const loaded = useMemo(() => (sheet ? overlayMarks(toRows(sheet), waiting) : []), [sheet, waiting]);
  const toSave = useMemo(() => changedMarks(rows, loaded), [rows, loaded]);
  const waitingIds = useMemo(() => new Set(waiting.map((row) => row.id)), [waiting]);
  const counts = countMarks(rows);
  const canEdit = Boolean(sheet?.can_edit);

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
      toast.show("Could not keep the marks on this device. Do not close the page; try again.", "alert");
    }
  }

  async function save() {
    if (!sheet || toSave.length === 0) return;
    const at = new Date().toISOString();
    const item: Omit<NewSave, "userId"> = {
      batchId: newIdempotencyKey(),
      kind: "night",
      sectionId: sheet.hostel_id,
      label: sheet.hostel_name,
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
    <section className="flex flex-col gap-3 pb-20">
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
        <Select
          label="Hostel"
          value={hostelId}
          onChange={(event) => setHostelId(event.target.value)}
          placeholder={hostels.length ? undefined : "No hostel to show"}
          options={hostels.map((row) => ({ value: row.id, label: row.name }))}
        />
        <BsDatePicker label="Night" value={dayBs} onChange={setDayBs} max={todayBs()} required />
      </div>
      {sheet?.holiday && (
        <p className="rounded border border-line bg-bg p-2 text-sm" role="status">
          Holiday: {sheet.holiday}. The night roll call is still taken.
        </p>
      )}
      {fromPack && pack && (
        <p className="rounded border border-line bg-bg p-2 text-sm">
          Offline. Hostel list saved on this device, last updated{" "}
          {new Date(pack.generated_at).toLocaleString("en-IN", { dateStyle: "medium", timeStyle: "short" })}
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
      {sheet && !canEdit && (
        <p className="text-sm text-ink-muted">
          View only. A warden marks the last 7 nights; the Owner or Manager can correct any night.
        </p>
      )}
      {status === "loading" && <p className="text-sm text-ink-muted">Loading…</p>}
      {status === "error" && (
        <EmptyState
          message={
            loadFailed
              ? "No internet. Offline, only tonight's roll call of your own hostel can be opened."
              : "Could not load this roll call."
          }
          action={<Button onClick={() => setVersion((value) => value + 1)}>Try again</Button>}
        />
      )}
      {status === "ready" && rows.length === 0 && (
        <EmptyState message="No student was allocated to this hostel on this night." />
      )}
      {status === "ready" && rows.length > 0 && (
        <>
          <div className="flex flex-wrap items-center gap-2">
            {canEdit && (
              <Button onClick={() => setRows(fillUnmarked(rows, "present"))}>Mark all present</Button>
            )}
            <span className="text-sm text-ink-muted">
              {NIGHT_STATUSES.filter((item) => counts.byType[item.value])
                .map((item) => `${item.label} ${counts.byType[item.value]}`)
                .concat(counts.unmarked ? [`Not marked ${counts.unmarked}`] : [])
                .join(" · ")}
            </span>
          </div>
          <ul className="divide-y divide-line rounded border border-line bg-surface">
            {rows.map((row) => (
              <li key={row.id} className="grid grid-cols-[1fr_auto] items-center gap-2 px-3 py-2">
                <span className="min-w-0">
                  <span className="block truncate font-medium">{row.name}</span>
                  <span className="block text-sm text-ink-muted">
                    {row.no ? `${row.no} · ` : ""}
                    {row.place}
                  </span>
                  {row.remark && <span className="block truncate text-sm text-ink-muted">{row.remark}</span>}
                </span>
                <button
                  type="button"
                  className="h-tap min-w-[6.5rem] rounded border border-line-strong px-2 text-left disabled:opacity-60"
                  disabled={!canEdit}
                  onClick={() => setEditing(row)}
                  aria-label={`Night status of ${row.name}`}
                >
                  {row.typeId ? (
                    <Badge tone={tone(row.typeId)}>{nightStatusLabel(row.typeId)}</Badge>
                  ) : (
                    <span className="text-sm text-ink-muted">Tap to mark</span>
                  )}
                  {waitingIds.has(row.id) && <span className="ml-1 text-xs">(on device)</span>}
                  {row.outpass && <span className="ml-1 text-xs">(outpass)</span>}
                  {row.health && !row.outpass && <span className="ml-1 text-xs">(health room)</span>}
                </button>
              </li>
            ))}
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
        <NightStatusPopup
          row={editing}
          onClose={() => setEditing(null)}
          onSave={(value, remark) => {
            setRows(
              applyStatus(rows, editing.id, { id: value, code: value === "present" ? "P" : value }, remark),
            );
            setEditing(null);
          }}
        />
      )}
      {date && <NightOverview date={date} office={office} version={version} />}
      {date && (
        <p className="text-sm text-ink-muted">
          Night of {formatBs(adToBs(date), "D MMMM YYYY")}.{" "}
          {office && (
            <Link className="text-primary underline" href="/reports/view/night-attendance">
              Monthly night attendance report
            </Link>
          )}
        </p>
      )}
    </section>
  );
}

/** Status of one student for the night: Present closes; the others keep a remark. */
function NightStatusPopup({
  row,
  onClose,
  onSave,
}: {
  row: Row;
  onClose: () => void;
  onSave: (status: NightStatus, remark: string) => void;
}) {
  const [remark, setRemark] = useState(row.remark ?? "");
  return (
    <Modal open title={`${row.name} · ${row.place}`} onClose={onClose}>
      <div className="flex flex-col gap-3">
        <div className="grid grid-cols-2 gap-2">
          {NIGHT_STATUSES.map((item) => (
            <Button
              key={item.value}
              variant={row.typeId === item.value ? "primary" : "secondary"}
              onClick={() => onSave(item.value, item.value === "present" ? "" : remark)}
            >
              {item.label}
            </Button>
          ))}
        </div>
        <Input
          label="Remark (Absent, On leave, Sick)"
          value={remark}
          maxLength={200}
          onChange={(event) => setRemark(event.target.value)}
        />
      </div>
    </Modal>
  );
}
