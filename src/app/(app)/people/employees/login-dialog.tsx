"use client";

import { useEffect, useState } from "react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import type { EmployeeRow } from "@/modules/employees/schemas";

/** Owner links an existing login to the employee, or removes the link (Field Sheet Q4). */
export function LoginDialog({
  employee,
  onClose,
  onDone,
}: {
  employee: EmployeeRow | null;
  onClose: () => void;
  onDone: (message: string) => void;
}) {
  const [user, setUser] = useState<AsyncOption | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    setUser(null);
    setError(null);
  }, [employee]);

  async function save(userId: string | null) {
    if (!employee) return;
    setSaving(true);
    setError(null);
    try {
      await apiFetch(`/api/v1/employees/${employee.id}/login`, { method: "PUT", json: { userId } });
      onDone(userId ? "Login linked." : "Login link removed.");
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal
      open={employee !== null}
      onClose={onClose}
      dismissible={!saving}
      title="Linked login"
      footer={
        <>
          {employee?.login_username && (
            <Button variant="secondary" onClick={() => save(null)} loading={saving}>
              Remove link
            </Button>
          )}
          <Button onClick={() => user && save(user.value)} loading={saving} disabled={!user}>
            Link login
          </Button>
        </>
      }
    >
      {employee && (
        <div className="flex flex-col gap-3">
          <p className="text-sm text-ink">
            {employee.full_name} ({employee.code}) ·{" "}
            {employee.login_username
              ? `now linked to ${employee.login_username}`
              : "no login linked"}
          </p>
          <AsyncSelect
            label="Login"
            endpoint="/api/v1/users/lookup"
            value={user}
            onChange={setUser}
          />
          <p className="text-xs text-ink-muted">
            Create logins in Account Access. One login per employee.
          </p>
          {error && (
            <p role="alert" className="text-sm text-alert">
              {error}
            </p>
          )}
        </div>
      )}
    </Modal>
  );
}
