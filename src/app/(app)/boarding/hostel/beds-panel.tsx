"use client";

import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";

type Bed = {
  id: string;
  bed_no: string;
  is_active: boolean;
  student_id: string | null;
  student_name: string | null;
  student_no: string | null;
  ever_used: boolean;
};
type Action = { kind: "archive" | "restore" | "delete"; bed: Bed };

/** Beds of one room: who is on each; add a bed; archive (empty bed) or delete (never used). */
export function BedsPanel({
  roomId,
  roomLabel,
  canEdit,
  onChanged,
}: {
  roomId: string;
  roomLabel: string;
  canEdit: boolean;
  onChanged: () => void;
}) {
  const toast = useToast();
  const [beds, setBeds] = useState<Bed[]>([]);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [bedNo, setBedNo] = useState("");
  const [adding, setAdding] = useState(false);
  const [action, setAction] = useState<Action | null>(null);
  const [version, setVersion] = useState(0);

  useEffect(() => {
    setStatus("loading");
    apiFetch<{ data: { rows: Bed[] } }>(`/api/v1/hostel-rooms/${roomId}/beds`)
      .then((body) => {
        setBeds(body.data.rows);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [roomId, version]);

  const reload = () => {
    setVersion((value) => value + 1);
    onChanged();
  };

  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-base font-medium">Beds of {roomLabel}</h2>
      <DataTable
        caption={`Beds of ${roomLabel}`}
        rows={beds}
        rowKey={(bed) => bed.id}
        status={status}
        emptyMessage="No bed in this room."
        columns={[
          { key: "bed", header: "Bed", primary: true, cell: (bed) => bed.bed_no },
          {
            key: "student",
            header: "Student",
            cell: (bed) =>
              bed.student_id ? `${bed.student_name} (${bed.student_no})` : <Badge>Vacant</Badge>,
          },
          {
            key: "status",
            header: "Status",
            cell: (bed) => (bed.is_active ? "Active" : <Badge>Archived</Badge>),
          },
          ...(canEdit
            ? [
                {
                  key: "actions",
                  header: "",
                  cell: (bed: Bed) => (
                    <span className="flex gap-1">
                      {!bed.student_id && (
                        <Button
                          size="sm"
                          variant="ghost"
                          onClick={() =>
                            setAction({ kind: bed.is_active ? "archive" : "restore", bed })
                          }
                        >
                          {bed.is_active ? "Archive" : "Restore"}
                        </Button>
                      )}
                      {!bed.ever_used && (
                        <Button
                          size="sm"
                          variant="ghost"
                          onClick={() => setAction({ kind: "delete", bed })}
                        >
                          Delete
                        </Button>
                      )}
                    </span>
                  ),
                },
              ]
            : []),
        ]}
      />
      {canEdit && (
        <div className="flex flex-wrap items-end gap-2">
          <Input
            label="New bed number (empty = next)"
            value={bedNo}
            maxLength={10}
            onChange={(event) => setBedNo(event.target.value)}
          />
          <Button
            size="sm"
            variant="secondary"
            loading={adding}
            onClick={async () => {
              setAdding(true);
              try {
                await apiFetch(`/api/v1/hostel-rooms/${roomId}/beds`, {
                  json: { bedNo: bedNo.trim() || undefined },
                });
                setBedNo("");
                reload();
                toast.show("Bed added.");
              } catch (cause) {
                toast.show(cause instanceof ApiError ? cause.message : "Could not add the bed.");
              } finally {
                setAdding(false);
              }
            }}
          >
            Add bed
          </Button>
        </div>
      )}
      <ConfirmDialog
        open={action !== null}
        title={
          action?.kind === "delete"
            ? `Delete bed ${action.bed.bed_no}`
            : `${action?.kind === "archive" ? "Archive" : "Restore"} bed ${action?.bed.bed_no ?? ""}`
        }
        summary={
          action?.kind === "delete"
            ? "No student ever used this bed, so it is removed."
            : action?.kind === "archive"
              ? "The bed takes no student until it is restored."
              : "The bed can be allocated again."
        }
        confirmLabel={action?.kind === "delete" ? "Delete" : "Confirm"}
        onCancel={() => setAction(null)}
        onConfirm={async () => {
          if (!action) return;
          try {
            if (action.kind === "delete") {
              await apiFetch(`/api/v1/hostel-beds/${action.bed.id}`, { method: "DELETE" });
            } else {
              await apiFetch(`/api/v1/hostel-beds/${action.bed.id}/archive`, {
                json: { active: action.kind === "restore" },
              });
            }
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          setAction(null);
          reload();
          toast.show("Saved.");
        }}
      />
    </section>
  );
}
