"use client";

import { useEffect, useState } from "react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";

type Warden = { id: string; name: string; has_login: boolean };
type HostelRow = { id: string; wardens: Warden[] | null };

/**
 * Wardens of a hostel: an employee whose login then sees this hostel's students and marks
 * its night roll call. No new app role. An employee without a login is listed with a note.
 */
export function WardensPanel({
  hostelId,
  hostelName,
  canEdit,
  onChanged,
}: {
  hostelId: string;
  hostelName: string;
  canEdit: boolean;
  onChanged: () => void;
}) {
  const toast = useToast();
  const [wardens, setWardens] = useState<Warden[]>([]);
  const [employee, setEmployee] = useState<AsyncOption | null>(null);
  const [adding, setAdding] = useState(false);
  const [removing, setRemoving] = useState<Warden | null>(null);

  useEffect(() => {
    apiFetch<{ data: { rows: HostelRow[] } }>("/api/v1/hostels?archived=1&pageSize=100")
      .then((body) => setWardens(body.data.rows.find((row) => row.id === hostelId)?.wardens ?? []))
      .catch(() => setWardens([]));
  }, [hostelId]);

  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-base font-medium">Wardens of {hostelName}</h2>
      {wardens.length === 0 ? (
        <p className="text-sm text-ink-muted">No warden yet.</p>
      ) : (
        <ul className="flex flex-col gap-1 text-sm">
          {wardens.map((warden) => (
            <li key={warden.id} className="flex flex-wrap items-center gap-2">
              {warden.name}
              {!warden.has_login && <Badge tone="alert">No login: cannot open the hostel</Badge>}
              {canEdit && (
                <Button size="sm" variant="ghost" onClick={() => setRemoving(warden)}>
                  Remove
                </Button>
              )}
            </li>
          ))}
        </ul>
      )}
      {canEdit && (
        <div className="flex flex-wrap items-end gap-2">
          <div className="w-full sm:w-72">
            <AsyncSelect
              label="Employee"
              endpoint="/api/v1/employees/lookup"
              value={employee}
              onChange={setEmployee}
            />
          </div>
          <Button
            size="sm"
            variant="secondary"
            disabled={!employee}
            loading={adding}
            onClick={async () => {
              if (!employee) return;
              setAdding(true);
              try {
                const answer = await apiFetch<{ data: { has_login: boolean } }>(
                  `/api/v1/hostels/${hostelId}/wardens`,
                  { json: { employeeId: employee.value } },
                );
                setEmployee(null);
                onChanged();
                toast.show(
                  answer.data.has_login
                    ? "Warden added."
                    : "Warden added. This employee has no login yet; give one in Account Access.",
                );
              } catch (cause) {
                toast.show(cause instanceof ApiError ? cause.message : "Could not add the warden.");
              } finally {
                setAdding(false);
              }
            }}
          >
            Add warden
          </Button>
        </div>
      )}
      <ConfirmDialog
        open={removing !== null}
        title="Remove warden"
        summary={`${removing?.name ?? ""} will no longer see ${hostelName} or mark its night roll call.`}
        confirmLabel="Remove"
        onCancel={() => setRemoving(null)}
        onConfirm={async () => {
          if (!removing) return;
          try {
            await apiFetch(`/api/v1/hostel-wardens/${removing.id}`, { method: "DELETE" });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not remove.");
          }
          setRemoving(null);
          onChanged();
          toast.show("Warden removed.");
        }}
      />
    </section>
  );
}
