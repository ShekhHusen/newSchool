"use client";

import { useEffect, useState, type FormEvent } from "react";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Select } from "@/components/ui/select";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { bsToAd, todayBs } from "@/lib/dates-bs";
import { INACTIVE_REASONS } from "@/modules/students/schemas";
import { sectionsOf, type ClassOption } from "./use-class-options";

type Target = { id: string; full_name: string; student_no: string } | null;

function useSubmit(onDone: (message: string) => void) {
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const run = async (url: string, json: unknown, message: string) => {
    setSaving(true);
    setError(null);
    try {
      await apiFetch(url, { method: "POST", json });
      onDone(message);
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  };
  return { error, setError, saving, run };
}

/** Deactivate: reason (left / TC issued / passed out), date, TC number, note (FIELDS §20). */
export function DeactivateDialog({
  student,
  onClose,
  onDone,
}: {
  student: Target;
  onClose: () => void;
  onDone: (message: string) => void;
}) {
  const [reason, setReason] = useState("");
  const [date, setDate] = useState(todayBs());
  const [tcNo, setTcNo] = useState("");
  const [note, setNote] = useState("");
  const { error, setError, saving, run } = useSubmit(onDone);

  useEffect(() => {
    setReason("");
    setDate(todayBs());
    setTcNo("");
    setNote("");
    setError(null);
  }, [student, setError]);

  function submit(event: FormEvent) {
    event.preventDefault();
    if (!student) return;
    void run(
      `/api/v1/students/${student.id}/deactivate`,
      { reason, date: bsToAd(date), tcNo, note },
      `${student.full_name} moved to the inactive list.`,
    );
  }

  return (
    <Modal
      open={student !== null}
      onClose={onClose}
      dismissible={!saving}
      title="Deactivate student"
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button
            type="submit"
            form="student-deactivate"
            variant="danger"
            loading={saving}
            disabled={!reason}
          >
            Deactivate
          </Button>
        </>
      }
    >
      {student && (
        <form id="student-deactivate" onSubmit={submit} className="flex flex-col gap-3">
          <p className="text-base text-ink">
            {student.full_name} ({student.student_no}) moves to the Inactive list. The number,
            ledger and history stay; nothing is deleted.
          </p>
          <Select
            label="Reason"
            required
            placeholder="Choose…"
            value={reason}
            onChange={(event) => setReason(event.target.value)}
            options={INACTIVE_REASONS}
          />
          <BsDatePicker label="Date" value={date} onChange={setDate} required />
          {reason === "tc_issued" && (
            <Input
              label="TC number"
              value={tcNo}
              maxLength={30}
              onChange={(event) => setTcNo(event.target.value)}
            />
          )}
          <Input
            label="Reason for leaving (note)"
            value={note}
            maxLength={300}
            onChange={(event) => setNote(event.target.value)}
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

/** Re-admission (FIELDS §21): same student and number; date, class, section, roll, reason. */
export function ReadmitDialog({
  student,
  classes,
  onClose,
  onDone,
}: {
  student: Target;
  classes: readonly ClassOption[];
  onClose: () => void;
  onDone: (message: string) => void;
}) {
  const [date, setDate] = useState(todayBs());
  const [classId, setClassId] = useState("");
  const [sectionId, setSectionId] = useState("");
  const [rollNo, setRollNo] = useState("");
  const [reason, setReason] = useState("");
  const { error, setError, saving, run } = useSubmit(onDone);

  useEffect(() => {
    setDate(todayBs());
    setClassId("");
    setSectionId("");
    setRollNo("");
    setReason("");
    setError(null);
  }, [student, setError]);

  function submit(event: FormEvent) {
    event.preventDefault();
    if (!student) return;
    void run(
      `/api/v1/students/${student.id}/readmit`,
      {
        date: bsToAd(date),
        classId,
        sectionId: sectionId || null,
        rollNo: rollNo ? Number(rollNo) : null,
        reason,
      },
      `${student.full_name} re-admitted with number ${student.student_no}.`,
    );
  }

  return (
    <Modal
      open={student !== null}
      onClose={onClose}
      dismissible={!saving}
      title="Re-admit student"
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button
            type="submit"
            form="student-readmit"
            loading={saving}
            disabled={!classId || reason.trim().length < 3}
          >
            Re-admit
          </Button>
        </>
      }
    >
      {student && (
        <form id="student-readmit" onSubmit={submit} className="grid gap-3 sm:grid-cols-2">
          <p className="text-base text-ink sm:col-span-2">
            {student.full_name} comes back with the same student number {student.student_no}.
          </p>
          <BsDatePicker label="Date" value={date} onChange={setDate} required />
          <Select
            label="Class"
            required
            placeholder="Choose…"
            value={classId}
            options={classes}
            onChange={(event) => {
              setClassId(event.target.value);
              setSectionId("");
            }}
          />
          <Select
            label="Section"
            placeholder="—"
            value={sectionId}
            options={sectionsOf(classes, classId)}
            onChange={(event) => setSectionId(event.target.value)}
          />
          <Input
            label="Roll number"
            type="number"
            min={1}
            max={9999}
            value={rollNo}
            onChange={(event) => setRollNo(event.target.value)}
          />
          <Input
            label="Reason"
            required
            className="sm:col-span-2"
            value={reason}
            maxLength={300}
            onChange={(event) => setReason(event.target.value)}
          />
          {error && (
            <p role="alert" className="text-sm text-alert sm:col-span-2">
              {error}
            </p>
          )}
        </form>
      )}
    </Modal>
  );
}
