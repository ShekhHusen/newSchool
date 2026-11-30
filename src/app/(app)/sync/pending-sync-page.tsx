"use client";

import { useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { EmptyState } from "@/components/ui/empty-state";
import { useOnline } from "@/components/shell/connection";
import { adToBs } from "@/lib/dates-bs";
import { clockWarning } from "@/modules/attendance/offline/clock";
import {
  SESSION_DEVICE_WARNING,
  isOtherDevice,
  otherDeviceMessage,
} from "@/modules/attendance/offline/messages";
import { itemSize, type QueueItem, type QueueStatus } from "@/modules/attendance/offline/queue";
import { useOfflineSync } from "@/modules/attendance/offline/sync-provider";

const STATUS: Record<QueueStatus, { text: string; tone: "neutral" | "primary" | "alert" }> = {
  pending: { text: "Pending", tone: "neutral" },
  syncing: { text: "Syncing", tone: "neutral" },
  synced: { text: "Synced", tone: "primary" },
  conflict: { text: "Conflict", tone: "alert" },
  failed: { text: "Not accepted", tone: "alert" },
};

const time = (value: number | string) =>
  new Date(value).toLocaleString("en-IN", { dateStyle: "medium", timeStyle: "short" });

/** Saved-but-unsent attendance and marks with status, Sync now and conflict reasons (DESIGN §8). */
export function PendingSyncPage() {
  const online = useOnline();
  const { items, unsynced, syncing, pack, syncNow, retry, remove, clockSkewMs, devicePersisted } =
    useOfflineSync();
  const clockNote = clockWarning(clockSkewMs);
  const [discard, setDiscard] = useState<QueueItem | null>(null);
  const names = new Map([
    ...(pack?.sections ?? []).flatMap((section) =>
      section.students.map((s) => [s.id, s.full_name] as const),
    ),
    ...(pack?.marks ?? []).flatMap((sheet) =>
      sheet.sections.flatMap((section) =>
        section.students.map((s) => [s.id, s.full_name] as const),
      ),
    ),
  ]);
  const typeNames = new Map((pack?.types ?? []).map((type) => [type.id, type.name] as const));
  const sorted = [...items].sort((a, b) => b.createdAt - a.createdAt);

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Pending Sync</h1>
        <Button onClick={syncNow} loading={syncing} disabled={!online || unsynced === 0}>
          Sync now
        </Button>
      </div>
      <p className="text-sm text-ink-muted">
        {online
          ? `${unsynced} save(s) waiting. Sync runs by itself when the internet is back and when you return to the app.`
          : "No internet. Saves stay on this device and are sent when the internet is back."}
      </p>

      {clockNote && (
        <p className="rounded border border-alert p-2 text-sm text-alert" role="alert">
          {clockNote}
        </p>
      )}
      {devicePersisted === false && (
        <p className="rounded border border-alert p-2 text-sm text-alert" role="alert">
          {SESSION_DEVICE_WARNING}
        </p>
      )}

      {sorted.length === 0 && (
        <EmptyState message="Nothing saved on this device. Everything is on the server." />
      )}

      <ul className="flex flex-col gap-2">
        {sorted.map((item) => {
          const status = STATUS[item.status];
          return (
            <li key={item.batchId} className="rounded border border-line bg-surface p-3 text-sm">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <span className="font-medium">
                  {item.kind === "marks" ? "Marks" : item.kind === "night" ? "Night roll call" : "Attendance"} ·{" "}
                  {item.label} ·{" "}
                  {adToBs(item.date)}
                </span>
                <Badge tone={status.tone}>{status.text}</Badge>
              </div>
              <p className="text-ink-muted">
                {itemSize(item)} {item.kind === "marks" ? "value(s)" : "mark(s)"} · saved on this
                device {time(item.createdAt)}
                {item.status === "synced" || item.status === "conflict"
                  ? ` · ${item.applied} applied on the server`
                  : ""}
              </p>
              {item.error && item.status !== "synced" && <p className="text-alert">{item.error}</p>}
              {item.conflicts.length > 0 && (
                <ul className="mt-1 list-disc pl-5">
                  {item.conflicts.map((conflict) =>
                    isOtherDevice(conflict) ? (
                      <li key={`${conflict.id}:${conflict.component ?? ""}`}>
                        {names.get(conflict.id) ?? "A student"}
                        {conflict.component ? ` (${conflict.component})` : ""}:{" "}
                        {otherDeviceMessage(conflict)}
                      </li>
                    ) : conflict.component ? (
                      <li key={`${conflict.id}:${conflict.component}`}>
                        {names.get(conflict.id) ?? "A student"} ({conflict.component}): someone else
                        changed this mark after you typed it. Their value stays.
                      </li>
                    ) : (
                      <li key={conflict.id}>
                        {names.get(conflict.id) ?? "A student"}:{" "}
                        {conflict.marked_by_name ?? "Someone"} already changed this (
                        {typeNames.get(conflict.type_id) ?? "another status"},{" "}
                        {time(conflict.marked_at)}). Their value stays.
                      </li>
                    ),
                  )}
                </ul>
              )}
              <div className="mt-2 flex flex-wrap gap-2">
                {item.status === "failed" && (
                  <Button
                    size="sm"
                    variant="secondary"
                    disabled={!online}
                    onClick={() => retry(item.batchId)}
                  >
                    Try again
                  </Button>
                )}
                {(item.status === "synced" || item.status === "conflict") && (
                  <Button size="sm" variant="ghost" onClick={() => remove(item.batchId)}>
                    Remove from list
                  </Button>
                )}
                {item.status === "failed" && (
                  <Button size="sm" variant="ghost" onClick={() => setDiscard(item)}>
                    Discard
                  </Button>
                )}
              </div>
            </li>
          );
        })}
      </ul>

      <ConfirmDialog
        open={discard !== null}
        title="Discard these marks?"
        summary={
          discard
            ? `${discard.rows.length} mark(s) for ${discard.label} on ${adToBs(discard.date)} were not accepted and will be removed from this device.`
            : ""
        }
        confirmLabel="Discard"
        onConfirm={() => {
          if (discard) remove(discard.batchId);
          setDiscard(null);
        }}
        onCancel={() => setDiscard(null)}
      />
    </div>
  );
}
