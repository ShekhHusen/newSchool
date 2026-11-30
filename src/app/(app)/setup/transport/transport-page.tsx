"use client";

import { useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { seatsNote } from "@/modules/transport/schemas";
import { MasterTable, type MasterRow } from "../master-table";
import { RouteStudents } from "./route-students";

type Archiving = { kind: "route" | "stop"; row: MasterRow; reload: () => void };

/**
 * Routes with vehicle, driver and seats; the chosen route's stops with their monthly fee
 * (the fee plan takes it when a student gets the stop) and the route list of students.
 */
export function TransportPage({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const [showArchived, setShowArchived] = useState(false);
  const [route, setRoute] = useState<MasterRow | null>(null);
  const [archiving, setArchiving] = useState<Archiving | null>(null);
  const [version, setVersion] = useState(0);

  const archiveButton = (kind: Archiving["kind"], row: MasterRow, reload: () => void) =>
    canEdit && (
      <Button size="sm" variant="ghost" onClick={() => setArchiving({ kind, row, reload })}>
        {row.is_active ? "Archive" : "Restore"}
      </Button>
    );

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Transport</h1>
        <label className="flex items-center gap-2 text-sm">
          <input
            type="checkbox"
            checked={showArchived}
            onChange={(event) => setShowArchived(event.target.checked)}
          />
          Show archived routes
        </label>
      </div>
      {!canEdit && (
        <p className="text-sm text-ink-muted">View only. The Owner or Manager edits routes.</p>
      )}
      <MasterTable
        screen="transport_routes"
        endpoint="/api/v1/transport-routes"
        title="Routes"
        addLabel="Add route"
        canEdit={canEdit}
        canDelete
        deleteSummary="No student ever used this route, so it is removed with its stops."
        filters={showArchived ? { archived: "1", v: String(version) } : { v: String(version) }}
        emptyMessage="No route yet."
        rowActions={(row, reload) => (
          <>
            <Button size="sm" variant="ghost" onClick={() => setRoute(row)}>
              Stops and students
            </Button>
            {archiveButton("route", row, reload)}
          </>
        )}
        columns={[
          { key: "name", header: "Route", primary: true, cell: (row) => String(row.name) },
          {
            key: "vehicle",
            header: "Vehicle",
            lowPriority: true,
            cell: (row) => String(row.vehicle_no ?? "—"),
          },
          {
            key: "driver",
            header: "Driver",
            lowPriority: true,
            cell: (row) =>
              row.driver_name
                ? `${String(row.driver_name)}${row.driver_phone ? ` · ${String(row.driver_phone)}` : ""}`
                : "—",
          },
          { key: "stops", header: "Stops", numeric: true, cell: (row) => String(row.stops_count) },
          {
            key: "seats",
            header: "Students / seats",
            cell: (row) => {
              const note = seatsNote(
                Number(row.students_count ?? 0),
                row.capacity == null ? null : Number(row.capacity),
              );
              return note.warn ? <Badge tone="alert">{note.text}</Badge> : note.text;
            },
          },
          {
            key: "status",
            header: "Status",
            cell: (row) =>
              row.is_active ? <Badge tone="primary">Active</Badge> : <Badge>Archived</Badge>,
          },
        ]}
      />
      {route && (
        <>
          <MasterTable
            key={route.id}
            screen="route_stops"
            endpoint={`/api/v1/transport-routes/${route.id}/stops`}
            itemEndpoint={(id) => `/api/v1/route-stops/${id}`}
            title={`Stops of ${String(route.name)}`}
            addLabel="Add stop"
            canEdit={canEdit}
            canDelete
            deleteSummary="No student ever used this stop, so it is removed."
            emptyMessage="No stop yet. Add the pickup points in route order."
            onChanged={() => setVersion((value) => value + 1)}
            rowActions={(row, reload) => archiveButton("stop", row, reload)}
            columns={[
              { key: "order", header: "#", numeric: true, cell: (row) => String(row.sort_no) },
              { key: "name", header: "Stop", primary: true, cell: (row) => String(row.name) },
              {
                key: "place",
                header: "Ward / municipality",
                lowPriority: true,
                cell: (row) =>
                  [row.ward ? `Ward ${String(row.ward)}` : "", row.municipality ?? ""]
                    .filter(Boolean)
                    .join(", ") || "—",
              },
              {
                key: "fee",
                header: "Monthly fee",
                numeric: true,
                cell: (row) => formatRs(Number(row.fee_paisa ?? 0)),
              },
              {
                key: "students",
                header: "Students",
                numeric: true,
                cell: (row) => String(row.students_count ?? 0),
              },
              {
                key: "status",
                header: "Status",
                cell: (row) => (row.is_active ? "Active" : <Badge>Archived</Badge>),
              },
            ]}
          />
          <p className="text-sm text-ink-muted">
            A changed stop fee is for students given the stop from now; students already on it keep
            their amount (change it on Student Fee Plans).
          </p>
          <RouteStudents routeId={route.id} routeName={String(route.name)} version={version} />
        </>
      )}
      <ConfirmDialog
        open={archiving !== null}
        title={`${archiving?.row.is_active ? "Archive" : "Restore"} ${archiving?.kind ?? ""}`}
        summary={
          archiving?.row.is_active
            ? "It takes no new students. Students already on it stay until their transport is changed or ended."
            : "Students can be given it again."
        }
        confirmLabel={archiving?.row.is_active ? "Archive" : "Restore"}
        onCancel={() => setArchiving(null)}
        onConfirm={async () => {
          if (!archiving) return;
          const url =
            archiving.kind === "route"
              ? `/api/v1/transport-routes/${archiving.row.id}/archive`
              : `/api/v1/route-stops/${archiving.row.id}/archive`;
          try {
            await apiFetch(url, { json: { active: !archiving.row.is_active } });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          archiving.reload();
          setArchiving(null);
          toast.show("Saved.");
        }}
      />
    </div>
  );
}
