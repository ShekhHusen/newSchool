"use client";

import { useEffect, useState, type FormEvent } from "react";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { bsToAd, todayBs } from "@/lib/dates-bs";
import type { EmployeeRow } from "@/modules/employees/schemas";

/** Deactivate (reason and date required) or reactivate an employee; confirmed here. */
export function StatusDialog({
  employee,
  onClose,
  onDone,
}: {
  employee: EmployeeRow | null;
  onClose: () => void;
  onDone: (message: string) => void;
}) {
  const deactivating = employee?.status === "active";
  const [reason, setReason] = useState("");
  const [date, setDate] = useState(todayBs());
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    setReason("");
    setDate(todayBs());
    setError(null);
  }, [employee]);

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (!employee) return;
    setSaving(true);
    setError(null);
    try {
      await apiFetch(
        `/api/v1/employees/${employee.id}/${deactivating ? "deactivate" : "reactivate"}`,
        {
          method: "POST",
          json: { reason, date: bsToAd(date) },
        },
      );
      onDone(
        deactivating
          ? `${employee.full_name} deactivated.`
          : `${employee.full_name} is active again.`,
      );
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
      title={deactivating ? "Deactivate employee" : "Reactivate employee"}
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button
            type="submit"
            form="status-form"
            variant={deactivating ? "danger" : "primary"}
            loading={saving}
            disabled={deactivating && reason.trim().length < 3}
          >
            {deactivating ? "Deactivate" : "Reactivate"}
          </Button>
        </>
      }
    >
      {employee && (
        <form id="status-form" onSubmit={submit} className="flex flex-col gap-3">
          <p className="text-base text-ink">
            {employee.full_name} ({employee.code}){" "}
            {deactivating
              ? "moves to the Inactive list. Records stay; nothing is deleted."
              : "moves back to the active list."}
          </p>
          <BsDatePicker label="Date" value={date} onChange={setDate} required />
          <Input
            label="Reason"
            value={reason}
            onChange={(event) => setReason(event.target.value)}
            required={deactivating}
            maxLength={300}
            hint={deactivating ? "For example: resigned, contract ended." : "Optional."}
          />
          {error && (
            <p role="alert" className="text-sm text-alert">
              {error}
            </p>
          )}
        </form>
      )}
    </Modal>
  );
}
