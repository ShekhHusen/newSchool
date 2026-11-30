"use client";

import { useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { capacityNote, floorLabel, hostelTypeLabel } from "@/modules/hostel/schemas";
import { MasterTable, type MasterRow } from "../../setup/master-table";
import { BedsPanel } from "./beds-panel";
import { WardensPanel } from "./wardens-panel";

type Archiving = { kind: "hostel" | "room"; row: MasterRow; reload: () => void };

const ARCHIVE_URL = {
  hostel: (id: string) => `/api/v1/hostels/${id}/archive`,
  room: (id: string) => `/api/v1/hostel-rooms/${id}/archive`,
};

/**
 * Hostels (type, monthly fee), the chosen hostel's rooms (floor, capacity, optional fee) and
 * beds, and its wardens. Owner and Manager edit; the Accountant views. Used records are
 * archived; only never-used ones can be deleted.
 */
export function SetupTab({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const [showArchived, setShowArchived] = useState(false);
  const [hostel, setHostel] = useState<MasterRow | null>(null);
  const [room, setRoom] = useState<MasterRow | null>(null);
  const [archiving, setArchiving] = useState<Archiving | null>(null);
  const [version, setVersion] = useState(0);
  const changed = () => setVersion((value) => value + 1);

  const archiveButton = (kind: Archiving["kind"], row: MasterRow, reload: () => void) =>
    canEdit && (
      <Button size="sm" variant="ghost" onClick={() => setArchiving({ kind, row, reload })}>
        {row.is_active ? "Archive" : "Restore"}
      </Button>
    );

  return (
    <div className="flex flex-col gap-4">
      <label className="flex items-center gap-2 self-end text-sm">
        <input
          type="checkbox"
          checked={showArchived}
          onChange={(event) => setShowArchived(event.target.checked)}
        />
        Show archived hostels
      </label>
      <MasterTable
        screen="hostels"
        endpoint="/api/v1/hostels"
        title="Hostels"
        addLabel="Add hostel"
        canEdit={canEdit}
        canDelete
        deleteSummary="No student ever stayed in this hostel, so it is removed with its rooms and beds."
        filters={showArchived ? { archived: "1", v: String(version) } : { v: String(version) }}
        emptyMessage="No hostel yet. Add a block (boys, girls or mixed) with its monthly fee."
        rowActions={(row, reload) => (
          <>
            <Button
              size="sm"
              variant="ghost"
              onClick={() => {
                setHostel(row);
                setRoom(null);
              }}
            >
              Rooms and wardens
            </Button>
            {archiveButton("hostel", row, reload)}
          </>
        )}
        columns={[
          { key: "name", header: "Hostel", primary: true, cell: (row) => String(row.name) },
          { key: "type", header: "Type", cell: (row) => hostelTypeLabel(String(row.hostel_type)) },
          {
            key: "fee",
            header: "Monthly fee",
            numeric: true,
            cell: (row) => formatRs(Number(row.monthly_fee_paisa ?? 0)),
          },
          {
            key: "rooms",
            header: "Rooms / beds",
            lowPriority: true,
            cell: (row) => `${String(row.rooms_count)} / ${String(row.beds_count)}`,
          },
          {
            key: "students",
            header: "Students / capacity",
            cell: (row) => {
              const note = capacityNote(Number(row.students_count ?? 0), Number(row.capacity ?? 0));
              return note.warn ? <Badge tone="alert">{note.text}</Badge> : note.text;
            },
          },
          {
            key: "wardens",
            header: "Wardens",
            lowPriority: true,
            cell: (row) =>
              (row.wardens as { name: string }[] | null)?.map((w) => w.name).join(", ") || "—",
          },
          {
            key: "status",
            header: "Status",
            cell: (row) =>
              row.is_active ? <Badge tone="primary">Active</Badge> : <Badge>Archived</Badge>,
          },
        ]}
      />
      {hostel && (
        <>
          <MasterTable
            key={hostel.id}
            screen="hostel_rooms"
            endpoint={`/api/v1/hostels/${hostel.id}/rooms`}
            itemEndpoint={(id) => `/api/v1/hostel-rooms/${id}`}
            title={`Rooms of ${String(hostel.name)}`}
            addLabel="Add room"
            canEdit={canEdit}
            canDelete
            deleteSummary="No student ever stayed in this room, so it is removed with its beds."
            filters={{ v: String(version) }}
            emptyMessage="No room yet. A new room gets one bed for each place of its capacity."
            onChanged={changed}
            rowActions={(row, reload) => (
              <>
                <Button size="sm" variant="ghost" onClick={() => setRoom(row)}>
                  Beds
                </Button>
                {archiveButton("room", row, reload)}
              </>
            )}
            columns={[
              { key: "room", header: "Room", primary: true, cell: (row) => String(row.room_no) },
              { key: "floor", header: "Floor", cell: (row) => floorLabel(Number(row.floor)) },
              {
                key: "type",
                header: "Room type",
                lowPriority: true,
                cell: (row) => String(row.room_type ?? "—"),
              },
              {
                key: "beds",
                header: "Beds",
                numeric: true,
                cell: (row) => String(row.beds_count),
              },
              {
                key: "students",
                header: "Students / capacity",
                cell: (row) => {
                  const note = capacityNote(Number(row.students_count ?? 0), Number(row.capacity));
                  return note.warn ? <Badge tone="alert">{note.text}</Badge> : note.text;
                },
              },
              {
                key: "fee",
                header: "Monthly fee",
                numeric: true,
                cell: (row) =>
                  `${formatRs(Number(row.effective_fee_paisa ?? 0))}${row.fee_paisa == null ? " (hostel)" : ""}`,
              },
              {
                key: "status",
                header: "Status",
                cell: (row) => (row.is_active ? "Active" : <Badge>Archived</Badge>),
              },
            ]}
          />
          <p className="text-sm text-ink-muted">
            A changed fee is used for students allocated or moved from now; students already on a
            bed keep their fee plan amount (change it on Student Fee Plans).
          </p>
          {room && (
            <BedsPanel
              key={room.id}
              roomId={room.id}
              roomLabel={`Room ${String(room.room_no)}`}
              canEdit={canEdit}
              onChanged={changed}
            />
          )}
          <WardensPanel
            key={`${hostel.id}-${version}`}
            hostelId={hostel.id}
            hostelName={String(hostel.name)}
            canEdit={canEdit}
            onChanged={changed}
          />
        </>
      )}
      <ConfirmDialog
        open={archiving !== null}
        title={`${archiving?.row.is_active ? "Archive" : "Restore"} ${archiving?.kind ?? ""}`}
        summary={
          archiving?.row.is_active
            ? "It takes no new students. Students already there stay until moved or vacated."
            : "Students can be allocated to it again."
        }
        confirmLabel={archiving?.row.is_active ? "Archive" : "Restore"}
        onCancel={() => setArchiving(null)}
        onConfirm={async () => {
          if (!archiving) return;
          try {
            await apiFetch(ARCHIVE_URL[archiving.kind](archiving.row.id), {
              json: { active: !archiving.row.is_active },
            });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          archiving.reload();
          setArchiving(null);
          changed();
          toast.show("Saved.");
        }}
      />
    </div>
  );
}
