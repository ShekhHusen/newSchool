"use client";

import { useEffect, useState } from "react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";
import { DOCUMENTS_RECEIVED, GUARDIAN_RELATIONS, RESIDENCE_TYPES } from "@/config/form-fields";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import type { StudentDetail } from "@/modules/students/schemas";
import { EVENT_LABEL, REASON_LABEL, classLabel, showBs } from "./student-labels";
import { BoardingPanel } from "./boarding-panel";
import { TransportPanel } from "./transport-panel";

const RELATION = Object.fromEntries(GUARDIAN_RELATIONS.map((item) => [item.value, item.label]));
const RESIDENCE = Object.fromEntries(RESIDENCE_TYPES.map((item) => [item.value, item.label]));
const DOCUMENT = Object.fromEntries(DOCUMENTS_RECEIVED.map((item) => [item.value, item.label]));
type Suggestion = { id: string; student_no: string; full_name: string; class_name: string };

/** One student: details, guardians, status history (FR-4) and siblings (FR-3). */
export function StudentDetailDialog({
  studentId,
  canEdit,
  canTransport = false,
  onClose,
  onChanged,
}: {
  studentId: string | null;
  canEdit: boolean;
  /** Owner, Manager, Accountant: the Transport panel (T4.2). */
  canTransport?: boolean;
  onClose: () => void;
  onChanged: (message: string) => void;
}) {
  const [student, setStudent] = useState<StudentDetail | null>(null);
  const [suggestions, setSuggestions] = useState<Suggestion[]>([]);
  const [pick, setPick] = useState<AsyncOption | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [version, setVersion] = useState(0);

  useEffect(() => {
    if (!studentId) {
      setStudent(null);
      return;
    }
    setError(null);
    apiFetch<{ data: StudentDetail }>(`/api/v1/students/${studentId}`)
      .then((body) => setStudent(body.data))
      .catch(() => setError("Could not load this student."));
    if (canEdit) {
      apiFetch<{ data: { rows: Suggestion[] } }>(`/api/v1/students/${studentId}/siblings`)
        .then((body) => setSuggestions(body.data.rows))
        .catch(() => setSuggestions([]));
    }
  }, [studentId, canEdit, version]);

  async function call(method: "POST" | "DELETE", json: unknown, message: string) {
    if (!studentId) return;
    setBusy(true);
    setError(null);
    try {
      await apiFetch(`/api/v1/students/${studentId}/siblings`, {
        method,
        ...(json ? { json } : {}),
      });
      setPick(null);
      setVersion((value) => value + 1);
      onChanged(message);
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setBusy(false);
    }
  }

  const info: [string, string | null | undefined][] = student
    ? [
        ["Student number", student.student_no],
        ["Class", classLabel(student.class_name, student.section_name)],
        ["Roll number", student.roll_no ? String(student.roll_no) : null],
        ["Joined", showBs(student.joined_on as string)],
        ["Date of birth", showBs(student.date_of_birth as string | null)],
        ["IEMIS code", student.iemis_code as string | undefined],
        ["Birth certificate no.", student.birth_certificate_no as string | undefined],
        ["Blood group", student.blood_group as string | undefined],
        ["Day scholar / hostel", RESIDENCE[(student.residence_type as string) ?? ""]],
        [
          "Emergency contact",
          student.emergency_contact_name
            ? `${student.emergency_contact_name as string} ${(student.emergency_contact_phone as string) ?? ""}`
            : undefined,
        ],
        ["Medical notes", student.medical_notes as string | undefined],
        [
          "Documents received",
          ((student.documents_received as string | null) ?? "")
            .split(",")
            .filter(Boolean)
            .map((item) => DOCUMENT[item] ?? item)
            .join(", ") || undefined,
        ],
        ["Old ledger name", student.old_ledger_name as string | undefined],
        ["Opening balance (Rs.)", student.opening_balance as string | undefined],
      ]
    : [];

  return (
    <Modal
      open={studentId !== null}
      onClose={onClose}
      size="lg"
      title={student?.full_name ?? "Student"}
    >
      {!student ? (
        <p className="text-sm text-ink-muted">{error ?? "Loading…"}</p>
      ) : (
        <div className="flex flex-col gap-4">
          <div className="flex flex-wrap items-center gap-2">
            <Badge tone={student.status === "active" ? "primary" : "alert"}>
              {student.status === "active" ? "Active" : "Inactive"}
            </Badge>
            {student.status === "inactive" && (
              <span className="text-sm text-ink-muted">
                {REASON_LABEL[(student.status_reason as string) ?? ""]} on{" "}
                {showBs(student.status_date as string)}
                {student.tc_no ? ` · TC ${student.tc_no as string}` : ""}
              </span>
            )}
          </div>
          <dl className="grid gap-x-4 gap-y-1 text-sm sm:grid-cols-2">
            {info
              .filter(
                ([, value]) =>
                  value !== undefined && value !== null && value !== "" && value !== "—",
              )
              .map(([label, value]) => (
                <div key={label} className="flex justify-between gap-2 border-b border-line py-1">
                  <dt className="text-ink-muted">{label}</dt>
                  <dd className="text-right">{value}</dd>
                </div>
              ))}
          </dl>

          <section>
            <h2 className="mb-1 text-sm font-medium">Guardians</h2>
            {student.guardians.length === 0 ? (
              <p className="text-sm text-ink-muted">None.</p>
            ) : (
              <ul className="text-sm">
                {student.guardians.map((row) => (
                  <li key={row.id} className="border-b border-line py-1">
                    {RELATION[row.relation] ?? row.relation}: {row.full_name}
                    {row.phone ? ` · ${row.phone}` : ""}
                    {row.is_primary ? " · primary" : ""}
                  </li>
                ))}
              </ul>
            )}
          </section>

          {canTransport && student.status === "active" && (
            <TransportPanel studentId={student.id} onChanged={onChanged} />
          )}
          {canTransport && <BoardingPanel studentId={student.id} />}

          <section>
            <h2 className="mb-1 text-sm font-medium">Status history</h2>
            <ul className="text-sm">
              {student.history.map((row, index) => (
                <li key={index} className="border-b border-line py-1">
                  {showBs(row.event_date)} · {EVENT_LABEL[row.event] ?? row.event}
                  {row.class_name ? ` · ${classLabel(row.class_name, row.section_name)}` : ""}
                  {row.reason ? ` · ${REASON_LABEL[row.reason] ?? row.reason}` : ""}
                  {row.tc_no ? ` · TC ${row.tc_no}` : ""}
                  {row.note ? ` · ${row.note}` : ""}
                </li>
              ))}
            </ul>
          </section>

          <section className="flex flex-col gap-2">
            <h2 className="text-sm font-medium">
              Siblings{student.family_label ? ` (${student.family_label})` : ""}
            </h2>
            {student.siblings.length === 0 ? (
              <p className="text-sm text-ink-muted">No sibling linked.</p>
            ) : (
              <ul className="text-sm">
                {student.siblings.map((row) => (
                  <li key={row.id} className="border-b border-line py-1">
                    {row.student_no} · {row.full_name} · {row.class_name}
                  </li>
                ))}
              </ul>
            )}
            {canEdit && (
              <>
                {suggestions.length > 0 && (
                  <div className="text-sm">
                    <p className="text-ink-muted">Suggested (same parent name and phone):</p>
                    <ul>
                      {suggestions.map((row) => (
                        <li key={row.id} className="flex items-center justify-between gap-2 py-1">
                          <span>
                            {row.student_no} · {row.full_name} · {row.class_name}
                          </span>
                          <Button
                            size="sm"
                            variant="secondary"
                            disabled={busy}
                            onClick={() =>
                              void call("POST", { siblingId: row.id }, "Siblings linked.")
                            }
                          >
                            Link
                          </Button>
                        </li>
                      ))}
                    </ul>
                  </div>
                )}
                <div className="flex flex-wrap items-end gap-2">
                  <div className="w-full sm:w-80">
                    <AsyncSelect
                      label="Link a sibling"
                      endpoint="/api/v1/students/lookup?all=1"
                      value={pick}
                      onChange={setPick}
                      placeholder="Student number or name"
                    />
                  </div>
                  <Button
                    variant="secondary"
                    disabled={!pick || busy}
                    onClick={() =>
                      void call("POST", { siblingId: pick?.value }, "Siblings linked.")
                    }
                  >
                    Link
                  </Button>
                  {Boolean(student.family_id) && (
                    <Button
                      variant="ghost"
                      disabled={busy}
                      onClick={() => void call("DELETE", null, "Removed from the family.")}
                    >
                      Unlink from family
                    </Button>
                  )}
                </div>
              </>
            )}
          </section>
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
