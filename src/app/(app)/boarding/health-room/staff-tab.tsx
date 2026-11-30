"use client";

import { useEffect, useState } from "react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";

type Staff = { id: string; user_id: string; full_name: string; username: string };

/** Owner only: the users who may open health records besides the Owner and the Manager. */
export function StaffTab() {
  const toast = useToast();
  const [rows, setRows] = useState<Staff[]>([]);
  const [user, setUser] = useState<AsyncOption | null>(null);
  const [adding, setAdding] = useState(false);
  const [removing, setRemoving] = useState<Staff | null>(null);
  const [version, setVersion] = useState(0);

  useEffect(() => {
    apiFetch<{ data: { rows: Staff[] } }>("/api/v1/health-staff")
      .then((body) => setRows(body.data.rows))
      .catch(() => setRows([]));
  }, [version]);

  return (
    <section className="flex max-w-2xl flex-col gap-3">
      <p className="text-sm text-ink-muted">
        Name the school nurse or other staff who look after sick students. They see and write
        health records only; their own role does not change.
      </p>
      {rows.length === 0 ? (
        <p className="text-sm">No health room staff yet.</p>
      ) : (
        <ul className="flex flex-col gap-1 text-sm">
          {rows.map((row) => (
            <li key={row.id} className="flex items-center gap-2">
              {row.full_name} ({row.username})
              <Button size="sm" variant="ghost" onClick={() => setRemoving(row)}>
                Remove
              </Button>
            </li>
          ))}
        </ul>
      )}
      <div className="flex flex-wrap items-end gap-2">
        <div className="w-full sm:w-72">
          <AsyncSelect label="User" endpoint="/api/v1/users/lookup" value={user} onChange={setUser} />
        </div>
        <Button
          size="sm"
          variant="secondary"
          disabled={!user}
          loading={adding}
          onClick={async () => {
            if (!user) return;
            setAdding(true);
            try {
              await apiFetch("/api/v1/health-staff", { json: { userId: user.value } });
              setUser(null);
              setVersion((value) => value + 1);
              toast.show("Added. They see the Health Room after signing in again.");
            } catch (cause) {
              toast.show(cause instanceof ApiError ? cause.message : "Could not add.", "alert");
            } finally {
              setAdding(false);
            }
          }}
        >
          Add to health room staff
        </Button>
      </div>
      <ConfirmDialog
        open={removing !== null}
        title="Remove health room staff"
        summary={`${removing?.full_name ?? ""} will no longer see or write health records.`}
        confirmLabel="Remove"
        onCancel={() => setRemoving(null)}
        onConfirm={async () => {
          if (!removing) return;
          try {
            await apiFetch(`/api/v1/health-staff/${removing.id}`, { method: "DELETE" });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not remove.");
          }
          setRemoving(null);
          setVersion((value) => value + 1);
          toast.show("Removed.");
        }}
      />
    </section>
  );
}
