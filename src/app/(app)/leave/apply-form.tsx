"use client";

import { useEffect, useState } from "react";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { bsToAd, todayBs } from "@/lib/dates-bs";
import type { AttendanceType } from "@/modules/attendance/schemas";

type Kind = "student" | "employee";

/** Apply form (FIELDS Entries §18): student or employee, leave type, BS dates, reason. */
export function ApplyForm({
  open,
  office,
  onClose,
  onDone,
}: {
  open: boolean;
  office: boolean;
  onClose: () => void;
  onDone: () => void;
}) {
  const toast = useToast();
  const { config } = useFormConfig("leave_applications");
  const halfDayOn = Boolean(config?.fields.some((f) => f.key === "half_day" && f.enabled));
  const [kind, setKind] = useState<Kind>("employee");
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [employee, setEmployee] = useState<AsyncOption | null>(null);
  const [types, setTypes] = useState<AttendanceType[]>([]);
  const [typeId, setTypeId] = useState("");
  const [fromBs, setFromBs] = useState(todayBs());
  const [toBs, setToBs] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [halfDay, setHalfDay] = useState(false);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    apiFetch<{ data: { rows: AttendanceType[] } }>(
      `/api/v1/attendance-types?for=${kind}&pageSize=100`,
    )
      .then((body) => {
        const leave = body.data.rows.filter((type) => type.is_active && type.is_leave);
        setTypes(leave);
        setTypeId(leave[0]?.id ?? "");
      })
      .catch(() => setTypes([]));
  }, [kind]);

  async function submit() {
    setSaving(true);
    try {
      await apiFetch("/api/v1/leave", {
        method: "POST",
        json: {
          applicantKind: kind,
          studentId: kind === "student" ? student?.value : undefined,
          employeeId: kind === "employee" && employee ? employee.value : undefined,
          typeId: typeId || undefined,
          fromDate: bsToAd(fromBs),
          toDate: bsToAd(toBs || fromBs),
          reason,
          halfDay: halfDayOn && halfDay ? true : undefined,
        },
      });
      toast.show("Leave application sent for approval.");
      onDone();
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not apply.", "alert");
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal
      open={open}
      onClose={onClose}
      title="Apply for leave"
      footer={
        <>
          <Button variant="secondary" onClick={onClose}>
            Cancel
          </Button>
          <Button
            loading={saving}
            disabled={!reason.trim() || !fromBs || (kind === "student" && !student)}
            onClick={submit}
          >
            Apply
          </Button>
        </>
      }
    >
      <div className="flex flex-col gap-3">
        <Select
          label="Leave for"
          value={kind}
          onChange={(event) => setKind(event.target.value as Kind)}
          options={[
            { value: "employee", label: office ? "Employee" : "Myself" },
            { value: "student", label: "Student" },
          ]}
        />
        {kind === "student" && (
          <AsyncSelect
            label="Student"
            endpoint="/api/v1/leave/students"
            value={student}
            onChange={setStudent}
            placeholder="Student number or name"
          />
        )}
        {kind === "employee" && office && (
          <AsyncSelect
            label="Employee (leave empty for yourself)"
            endpoint="/api/v1/leave/employees"
            value={employee}
            onChange={setEmployee}
            placeholder="Code or name"
          />
        )}
        <Select
          label="Leave type"
          value={typeId}
          onChange={(event) => setTypeId(event.target.value)}
          options={types.map((type) => ({ value: type.id, label: type.name }))}
        />
        <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
          <BsDatePicker label="From" value={fromBs} onChange={setFromBs} required />
          <BsDatePicker label="To" value={toBs} onChange={setToBs} min={fromBs} />
        </div>
        <label className="flex flex-col gap-1 text-sm">
          <span className="font-medium">Reason</span>
          <textarea
            className="rounded border border-line-strong bg-surface p-2"
            rows={3}
            maxLength={500}
            value={reason}
            onChange={(event) => setReason(event.target.value)}
          />
        </label>
        {halfDayOn && (
          <label className="flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={halfDay}
              onChange={(event) => setHalfDay(event.target.checked)}
            />
            Half day
          </label>
        )}
      </div>
    </Modal>
  );
}
