"use client";

import { useEffect, useState } from "react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { useListParams } from "@/components/ui/use-list-params";
import { useRequestId } from "@/components/ui/use-request-id";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, bsToAd, formatBs, todayAd } from "@/lib/dates-bs";
import {
  OUTCOMES,
  REST_MAX_DAYS,
  addDaysAd,
  outcomeLabel,
  restsUntil,
  type HealthList,
  type HealthVisit,
  type Outcome,
  type StudentHealth,
} from "@/modules/health/schemas";

const when = (iso: string) => {
  const date = new Date(iso);
  const ad = date.toLocaleDateString("en-CA", { timeZone: "Asia/Kathmandu" });
  const time = date.toLocaleTimeString("en-GB", { timeZone: "Asia/Kathmandu", hour: "2-digit", minute: "2-digit" });
  return `${formatBs(adToBs(ad), "D MMM")} ${time}`;
};
const tone = (outcome: string) => (outcome === "hospital" || outcome === "sent_home" ? "alert" : "neutral");
const day = (ad: string) => formatBs(adToBs(ad), "D MMM");
/** D-147 (A4): rest until is from the visit day to 14 days after it (BS bounds for the picker). */
const restBounds = (visitAd: string) => {
  try {
    return { min: adToBs(visitAd), max: adToBs(addDaysAd(visitAd, REST_MAX_DAYS)) };
  } catch {
    // Past the end of the BS calendar: the database still checks the 14 days.
    return {};
  }
};
const visitDay = (iso: string) => new Date(iso).toLocaleDateString("en-CA", { timeZone: "Asia/Kathmandu" });

/**
 * Sick-room visits: complaint, temperature, treatment, outcome, follow-up. Opens on Today
 * with the presets; filter outcome, show voided; server-paged. A visit is changed or voided
 * with a reason, never deleted. A student's page shows the restricted medical fields.
 */
export function VisitsTab() {
  const toast = useToast();
  const { params, update } = useListParams();
  const [outcome, setOutcome] = useState("");
  const [voided, setVoided] = useState(false);
  const [data, setData] = useState<HealthList | null>(null);
  const [load, setLoad] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [complaint, setComplaint] = useState("");
  const [temperature, setTemperature] = useState("");
  const [treatment, setTreatment] = useState("");
  const [newOutcome, setNewOutcome] = useState<Outcome | "">("");
  const [followUp, setFollowUp] = useState("");
  const [restBs, setRestBs] = useState("");
  const [saving, setSaving] = useState(false);
  const request = useRequestId();
  const [editing, setEditing] = useState<HealthVisit | null>(null);
  const [voiding, setVoiding] = useState<HealthVisit | null>(null);
  const [reason, setReason] = useState("");
  const [viewing, setViewing] = useState<string | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      page: String(params.page),
      pageSize: String(params.pageSize),
    });
    if (outcome) query.set("outcome", outcome);
    if (voided) query.set("voided", "1");
    if (params.q) query.set("q", params.q);
    setLoad("loading");
    apiFetch<{ data: HealthList }>(`/api/v1/health-visits?${query.toString()}`, { signal: controller.signal })
      .then((body) => {
        setData(body.data);
        setLoad("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setLoad("error");
      });
    return () => controller.abort();
  }, [params.from, params.to, params.page, params.pageSize, params.q, outcome, voided, version]);

  const temp = temperature.trim() ? Number(temperature) : null;
  const tempOk = temp === null || (temp >= 30 && temp <= 45);

  // D-147: one request id per visit; a double click or a retry saves one visit.
  const add = () => request.guard(save);
  async function save() {
    if (!student || !newOutcome) return;
    setSaving(true);
    const values = {
      studentId: student.value,
      complaint: complaint.trim(),
      temperatureC: temp,
      treatment: treatment.trim() || undefined,
      outcome: newOutcome,
      followUp: followUp.trim() || undefined,
      restUntil: newOutcome === "rest" && restBs ? bsToAd(restBs) : undefined,
    };
    const requestId = request.idFor(values);
    try {
      await apiFetch("/api/v1/health-visits", { json: { ...values, requestId }, idempotencyKey: requestId });
      request.renew();
      setStudent(null);
      setRestBs("");
      setComplaint("");
      setTemperature("");
      setTreatment("");
      setNewOutcome("");
      setFollowUp("");
      setVersion((value) => value + 1);
      toast.show(
        newOutcome === "rest"
          ? values.restUntil
            ? `Visit saved. A hostel student shows as Sick on the night roll call until ${day(values.restUntil)} (no details).`
            : "Visit saved. A hostel student shows as Sick on tonight's roll call (no details)."
          : "Visit saved.",
      );
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className="flex flex-col gap-3">
      <div className="grid gap-3 rounded border border-line p-3 sm:grid-cols-4">
        <div className="sm:col-span-2">
          <AsyncSelect label="Student" endpoint="/api/v1/health/students" value={student} onChange={setStudent} />
        </div>
        <Input label="Temperature (°C, optional)" inputMode="decimal" value={temperature} error={tempOk ? undefined : "30 to 45"} onChange={(event) => setTemperature(event.target.value)} />
        <Select
          label="Outcome"
          value={newOutcome}
          placeholder="Choose"
          options={OUTCOMES.map((item) => ({ value: item.value, label: item.label }))}
          onChange={(event) => setNewOutcome(event.target.value as Outcome)}
        />
        <div className="sm:col-span-2">
          <Input label="Complaint" maxLength={300} value={complaint} onChange={(event) => setComplaint(event.target.value)} />
        </div>
        <div className="sm:col-span-2">
          <Input label="Treatment / medicine given" maxLength={500} value={treatment} onChange={(event) => setTreatment(event.target.value)} />
        </div>
        <div className={newOutcome === "rest" ? "sm:col-span-2" : "sm:col-span-3"}>
          <Input label="Follow-up (optional)" maxLength={300} value={followUp} onChange={(event) => setFollowUp(event.target.value)} />
        </div>
        {newOutcome === "rest" && (
          <BsDatePicker
            label={`Rest until (optional, up to ${REST_MAX_DAYS} days)`}
            value={restBs}
            onChange={setRestBs}
            {...restBounds(todayAd())}
          />
        )}
        <Button className="self-end" loading={saving} disabled={!student || complaint.trim().length < 2 || !newOutcome || !tempOk} onClick={add}>
          Save visit (now)
        </Button>
      </div>
      <div className="grid gap-3 sm:grid-cols-3">
        <Select
          label="Outcome"
          value={outcome}
          placeholder="All"
          options={OUTCOMES.map((item) => ({ value: item.value, label: item.label }))}
          onChange={(event) => {
            setOutcome(event.target.value);
            update({ page: 1 });
          }}
        />
        <label className="flex items-center gap-2 self-end pb-2 text-sm">
          <input type="checkbox" checked={voided} onChange={(event) => setVoided(event.target.checked)} />
          Show voided visits
        </label>
      </div>
      <ReportToolbar searchPlaceholder="Search student" />
      <p className="text-sm">
        {data
          ? `${data.total} visits · ${data.totals.students} students · ${data.totals.rest} resting · ${data.totals.sent_home} sent home · ${data.totals.hospital} to hospital`
          : ""}
      </p>
      <DataTable
        caption="Health room visits"
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        status={load}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No visit in this range."
        columns={[
          { key: "at", header: "When", cell: (row) => when(row.visit_at) },
          {
            key: "student",
            header: "Student",
            primary: true,
            cell: (row) => (
              <button type="button" className="text-left text-primary underline" onClick={() => setViewing(row.student_id)}>
                {row.full_name} ({row.student_no})
              </button>
            ),
          },
          { key: "complaint", header: "Complaint", cell: (row) => row.complaint },
          { key: "temp", header: "°C", numeric: true, lowPriority: true, cell: (row) => (row.temperature_c == null ? "" : String(row.temperature_c)) },
          { key: "treatment", header: "Treatment", lowPriority: true, cell: (row) => row.treatment ?? "" },
          {
            key: "outcome",
            header: "Outcome",
            cell: (row) =>
              row.status === "voided" ? (
                <Badge>Voided: {row.void_reason}</Badge>
              ) : (
                <Badge tone={tone(row.outcome)}>
                  {outcomeLabel(row.outcome)}
                  {restsUntil(row) ? ` until ${day(restsUntil(row) ?? "")}` : ""}
                </Badge>
              ),
          },
          {
            key: "actions",
            header: "",
            cell: (row) =>
              row.status === "recorded" && (
                <span className="flex gap-1">
                  <Button size="sm" variant="ghost" onClick={() => setEditing(row)}>
                    Edit
                  </Button>
                  <Button
                    size="sm"
                    variant="ghost"
                    onClick={() => {
                      setVoiding(row);
                      setReason("");
                    }}
                  >
                    Void
                  </Button>
                </span>
              ),
          },
        ]}
        footer={
          <Pager
            mode="offset"
            total={data?.total ?? 0}
            page={params.page}
            pageSize={params.pageSize}
            onPageChange={(page) => update({ page })}
            onPageSizeChange={(size) => update({ pageSize: size, page: 1 })}
          />
        }
      />
      {editing && (
        <EditVisit
          visit={editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            setVersion((value) => value + 1);
            toast.show("Visit updated.");
          }}
        />
      )}
      {viewing && <StudentHealthView studentId={viewing} onClose={() => setViewing(null)} />}
      <ConfirmDialog
        open={voiding !== null}
        title="Void visit"
        summary={
          <div className="flex flex-col gap-2">
            <p>The visit stays in the records as voided and is left out of the lists and the night roll call.</p>
            <Input label="Reason" maxLength={200} value={reason} onChange={(event) => setReason(event.target.value)} />
          </div>
        }
        confirmLabel="Void visit"
        onCancel={() => setVoiding(null)}
        onConfirm={async () => {
          if (!voiding) return;
          try {
            await apiFetch(`/api/v1/health-visits/${voiding.id}/void`, { json: { reason: reason.trim() } });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not void.");
          }
          setVoiding(null);
          setVersion((value) => value + 1);
          toast.show("Visit voided.");
        }}
      />
    </section>
  );
}

function EditVisit({ visit, onClose, onSaved }: { visit: HealthVisit; onClose: () => void; onSaved: () => void }) {
  const [outcome, setOutcome] = useState<Outcome>(visit.outcome);
  const [treatment, setTreatment] = useState(visit.treatment ?? "");
  const [followUp, setFollowUp] = useState(visit.follow_up ?? "");
  const [restBs, setRestBs] = useState(visit.rest_until ? adToBs(visit.rest_until) : "");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  return (
    <Modal
      open
      title={`Edit visit · ${visit.full_name}`}
      onClose={onClose}
      dismissible={!busy}
      footer={
        <div className="flex justify-end gap-2">
          <Button variant="secondary" onClick={onClose} disabled={busy}>
            Cancel
          </Button>
          <Button
            loading={busy}
            onClick={async () => {
              setBusy(true);
              setError(null);
              try {
                await apiFetch(`/api/v1/health-visits/${visit.id}`, {
                  method: "PATCH",
                  json: {
                    outcome,
                    treatment: treatment.trim(),
                    followUp: followUp.trim(),
                    restUntil: outcome === "rest" && restBs ? bsToAd(restBs) : null,
                  },
                });
                onSaved();
              } catch (cause) {
                setError(cause instanceof ApiError ? cause.message : "Could not save.");
              } finally {
                setBusy(false);
              }
            }}
          >
            Save
          </Button>
        </div>
      }
    >
      <div className="flex flex-col gap-3">
        <p className="text-sm">{visit.complaint}</p>
        <Select
          label="Outcome"
          value={outcome}
          options={OUTCOMES.map((item) => ({ value: item.value, label: item.label }))}
          onChange={(event) => setOutcome(event.target.value as Outcome)}
        />
        <Input label="Treatment / medicine given" maxLength={500} value={treatment} onChange={(event) => setTreatment(event.target.value)} />
        <Input label="Follow-up" maxLength={300} value={followUp} onChange={(event) => setFollowUp(event.target.value)} />
        {outcome === "rest" && (
          <BsDatePicker
            label={`Rest until (optional, up to ${REST_MAX_DAYS} days)`}
            value={restBs}
            onChange={setRestBs}
            {...restBounds(visitDay(visit.visit_at))}
          />
        )}
        {error && <p className="text-sm text-alert">{error}</p>}
      </div>
    </Modal>
  );
}

function StudentHealthView({ studentId, onClose }: { studentId: string; onClose: () => void }) {
  const [data, setData] = useState<StudentHealth | null>(null);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    apiFetch<{ data: StudentHealth }>(`/api/v1/students/${studentId}/health`)
      .then((body) => setData(body.data))
      .catch(() => setFailed(true));
  }, [studentId]);
  const s = data?.student;
  return (
    <Modal open size="lg" title={s ? `${s.full_name} (${s.student_no})` : "Student health"} onClose={onClose}>
      {failed && <p className="text-sm text-alert">Could not load the student&apos;s health records.</p>}
      {s && (
        <div className="flex flex-col gap-3 text-sm">
          <p>
            Blood group: {s.blood_group ?? "—"} · Emergency contact:{" "}
            {s.emergency_contact_name
              ? `${s.emergency_contact_name}${s.emergency_contact_relation ? ` (${s.emergency_contact_relation})` : ""} ${s.emergency_contact_phone ?? ""}`
              : "—"}
          </p>
          <p className="whitespace-pre-line">Medical notes: {s.medical_notes ?? "—"}</p>
          <ul className="flex flex-col gap-1">
            {data.visits.map((visit) => (
              <li key={visit.id} className="border-t border-line pt-1">
                {when(visit.visit_at)} · {visit.complaint}
                {visit.temperature_c != null ? ` · ${visit.temperature_c} °C` : ""} ·{" "}
                {visit.status === "voided" ? `Voided (${visit.void_reason})` : outcomeLabel(visit.outcome)}
                {visit.status !== "voided" && restsUntil(visit) ? ` until ${day(restsUntil(visit) ?? "")}` : ""}
                {visit.treatment ? ` · ${visit.treatment}` : ""}
                {visit.follow_up ? ` · Follow-up: ${visit.follow_up}` : ""}
              </li>
            ))}
            {data.visits.length === 0 && <li>No visit yet.</li>}
          </ul>
        </div>
      )}
    </Modal>
  );
}
