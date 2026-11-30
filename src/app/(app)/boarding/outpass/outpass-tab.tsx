"use client";

import { useEffect, useState } from "react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { useListParams } from "@/components/ui/use-list-params";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, bsToAd, formatBs, todayBs } from "@/lib/dates-bs";
import {
  OUTPASS_STATUSES,
  outpassStatusLabel,
  stepNeedsReason,
  stepsFor,
  type OutpassList,
  type OutpassRow,
  type OutpassStep,
} from "@/modules/outpass/schemas";
import { useHostelOptions } from "../hostel/hostel-options";

const bs = (ad: string) => formatBs(adToBs(ad), "D MMM YYYY");
const STEP_LABEL: Record<OutpassStep, string> = {
  approve: "Approve",
  reject: "Reject",
  out: "Mark out",
  returned: "Mark returned",
  cancel: "Cancel",
};
const tone = (row: OutpassRow) =>
  row.overdue || row.status === "rejected" || (row.status === "returned" && row.late)
    ? "alert"
    : row.status === "out" || row.status === "approved"
      ? "primary"
      : "neutral";

/**
 * Outpasses: the warden (or Owner / Manager) requests, the Owner or Manager approves or
 * rejects, the warden marks Out and Returned (late after the return date). Leaving date in
 * the range (Today by default) plus every open outpass, open first; server-paged.
 */
export function OutpassTab() {
  const toast = useToast();
  const hostels = useHostelOptions();
  const { params, update } = useListParams();
  const [hostelId, setHostelId] = useState("");
  const [status, setStatus] = useState("");
  const [data, setData] = useState<OutpassList | null>(null);
  const [load, setLoad] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [outBs, setOutBs] = useState(todayBs());
  const [backBs, setBackBs] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [pickupBy, setPickupBy] = useState("");
  const [pickupPhone, setPickupPhone] = useState("");
  const [confirmNew, setConfirmNew] = useState(false);
  /** D-147 (A3c): the pick-up person is not a saved guardian of the student. */
  const [pickupWarning, setPickupWarning] = useState<string | null>(null);
  const [acting, setActing] = useState<{ row: OutpassRow; step: OutpassStep } | null>(null);
  const [note, setNote] = useState("");

  useEffect(() => {
    if (hostels[0]) setHostelId((value) => value || hostels[0]?.id || "");
  }, [hostels]);
  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      page: String(params.page),
      pageSize: String(params.pageSize),
    });
    if (hostelId) query.set("hostelId", hostelId);
    if (status) query.set("status", status);
    if (params.q) query.set("q", params.q);
    setLoad("loading");
    apiFetch<{ data: OutpassList }>(`/api/v1/outpasses?${query.toString()}`, { signal: controller.signal })
      .then((body) => {
        setData(body.data);
        setLoad("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setLoad("error");
      });
    return () => controller.abort();
  }, [params.from, params.to, params.page, params.pageSize, params.q, hostelId, status, version]);

  /** Sends the request; UNSAVED_PICKUP opens the warning (nothing saved), other refusals throw. */
  async function requestOutpass(confirmPickup: boolean) {
    if (!student) return;
    try {
      await apiFetch("/api/v1/outpasses", {
        json: {
          hostelId,
          studentId: student.value,
          outDate: bsToAd(outBs),
          returnDate: bsToAd(backBs),
          reason: reason.trim(),
          pickupBy: pickupBy.trim() || undefined,
          pickupPhone: pickupPhone.trim() || undefined,
          confirmPickup,
        },
      });
    } catch (cause) {
      const code = cause instanceof ApiError ? cause.details.find((d) => d.path === "code")?.issue : null;
      if (code === "UNSAVED_PICKUP" && cause instanceof ApiError) {
        setConfirmNew(false);
        setPickupWarning(cause.message);
        return;
      }
      throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
    }
    setConfirmNew(false);
    setPickupWarning(null);
    setStudent(null);
    setReason("");
    setPickupBy("");
    setPickupPhone("");
    setVersion((value) => value + 1);
    toast.show("Outpass requested.");
  }

  const printQuery = new URLSearchParams({ from: params.from, to: params.to });
  if (hostelId) printQuery.set("hostelId", hostelId);
  if (status) printQuery.set("status", status);

  return (
    <section className="flex flex-col gap-3">
      <div className="grid gap-3 sm:grid-cols-3">
        <Select
          label="Hostel"
          value={hostelId}
          placeholder={hostels.length ? undefined : "No hostel to show"}
          options={hostels.map((row) => ({ value: row.id, label: row.name }))}
          onChange={(event) => {
            setHostelId(event.target.value);
            setStudent(null);
            update({ page: 1 });
          }}
        />
        <Select
          label="Status"
          value={status}
          placeholder="All"
          options={OUTPASS_STATUSES.map((item) => ({ value: item.value, label: item.label }))}
          onChange={(event) => {
            setStatus(event.target.value);
            update({ page: 1 });
          }}
        />
      </div>
      {hostelId && (
        <div className="grid gap-3 rounded border border-line p-3 sm:grid-cols-4">
          <div className="sm:col-span-2">
            <AsyncSelect
              key={hostelId}
              label="Student"
              endpoint={`/api/v1/hostel-students?hostelId=${hostelId}`}
              value={student}
              onChange={setStudent}
              placeholder="Type a name or room"
            />
          </div>
          <BsDatePicker label="Leaves on" value={outBs} onChange={setOutBs} min={todayBs()} required />
          <BsDatePicker label="Returns on" value={backBs} onChange={setBackBs} min={outBs || todayBs()} required />
          <div className="sm:col-span-2">
            <Input label="Reason" maxLength={200} value={reason} onChange={(event) => setReason(event.target.value)} />
          </div>
          <Input label="Picked up by" maxLength={100} value={pickupBy} onChange={(event) => setPickupBy(event.target.value)} />
          <Input label="Their phone" maxLength={20} value={pickupPhone} onChange={(event) => setPickupPhone(event.target.value)} />
          <Button
            className="self-end"
            disabled={!student || reason.trim().length < 3 || !outBs || !backBs}
            onClick={() => setConfirmNew(true)}
          >
            Request outpass
          </Button>
        </div>
      )}
      <ReportToolbar searchPlaceholder="Search student" />
      <div className="flex flex-wrap items-center justify-between gap-2 text-sm">
        <p>
          {data
            ? `${data.totals.requested} waiting for approval · ${data.totals.out} out (${data.totals.overdue} past the return date) · ${data.totals.returned} returned (${data.totals.late} late) · ${data.totals.expired ?? 0} expired (not used)`
            : ""}
        </p>
        <a className="text-primary underline" href={`/boarding/outpass/list-print?${printQuery.toString()}`} target="_blank" rel="noreferrer">
          Print list (A4)
        </a>
      </div>
      {data && !data.can_decide && (
        <p className="text-sm text-ink-muted">The Owner or Manager approves outpasses; you mark Out and Returned.</p>
      )}
      <DataTable
        caption="Outpasses"
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        status={load}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No outpass in this range and none open."
        columns={[
          { key: "student", header: "Student", primary: true, cell: (row) => `${row.full_name} (${row.student_no})` },
          { key: "hostel", header: "Hostel", lowPriority: true, cell: (row) => row.hostel_name },
          { key: "dates", header: "Away", cell: (row) => `${bs(row.out_date)} to ${bs(row.return_date)}` },
          { key: "reason", header: "Reason", lowPriority: true, cell: (row) => row.reason },
          {
            key: "pickup",
            header: "Picked up by",
            lowPriority: true,
            cell: (row) =>
              row.pickup_by || row.pickup_phone ? (
                <span className="flex flex-wrap items-center gap-1">
                  {[row.pickup_by, row.pickup_phone].filter(Boolean).join(" · ")}
                  {row.pickup_unregistered && <Badge tone="alert">Not a saved guardian</Badge>}
                </span>
              ) : (
                ""
              ),
          },
          {
            key: "status",
            header: "Status",
            cell: (row) => (
              <span className="flex flex-col items-start gap-1">
                <Badge tone={tone(row)}>
                  {row.overdue
                    ? "Out · past the return date"
                    : row.status === "returned" && row.late
                      ? `Returned late (${bs(row.returned_on ?? row.return_date)})`
                      : outpassStatusLabel(row.status)}
                </Badge>
                {row.return_note && <span className="text-sm text-ink-muted">{row.return_note}</span>}
                {row.status === "cancelled" && row.decision_note && (
                  <span className="text-sm text-ink-muted">{row.decision_note}</span>
                )}
              </span>
            ),
          },
          {
            key: "actions",
            header: "",
            cell: (row) => (
              <span className="flex flex-wrap gap-1">
                {stepsFor(row.status, Boolean(data?.can_decide)).map((step) => (
                  <Button
                    key={step}
                    size="sm"
                    variant={step === "approve" || step === "out" || step === "returned" ? "secondary" : "ghost"}
                    onClick={() => {
                      setActing({ row, step });
                      setNote("");
                    }}
                  >
                    {STEP_LABEL[step]}
                  </Button>
                ))}
                <a className="px-2 py-1 text-sm text-primary underline" href={`/boarding/outpass/slip?id=${row.id}`} target="_blank" rel="noreferrer">
                  Slip
                </a>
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
      <ConfirmDialog
        open={confirmNew}
        tone="primary"
        title="Request outpass"
        summary={`${student?.label ?? ""}: away from ${outBs ? bs(bsToAd(outBs)) : ""} to ${backBs ? bs(bsToAd(backBs)) : ""}. The Owner or Manager approves it.`}
        confirmLabel="Request"
        onCancel={() => setConfirmNew(false)}
        onConfirm={() => requestOutpass(false)}
      />
      <ConfirmDialog
        open={pickupWarning !== null}
        title="Pick-up person not saved as a guardian"
        summary={`${pickupWarning ?? ""} Check the person's identity before the student leaves with them.`}
        confirmLabel="Request anyway"
        onCancel={() => setPickupWarning(null)}
        onConfirm={() => requestOutpass(true)}
      />
      <ConfirmDialog
        open={acting !== null}
        tone={acting && (acting.step === "reject" || acting.step === "cancel") ? "danger" : "primary"}
        title={acting ? `${STEP_LABEL[acting.step]}: ${acting.row.full_name}` : ""}
        summary={
          <div className="flex flex-col gap-2">
            <p>
              Away {acting ? `${bs(acting.row.out_date)} to ${bs(acting.row.return_date)}` : ""} · {acting?.row.reason}
            </p>
            {acting?.step === "out" && <p>The night roll call shows &quot;On leave&quot; for this student until Returned.</p>}
            {acting && (stepNeedsReason(acting.step) || acting.step === "approve") && (
              <Input
                label={stepNeedsReason(acting.step) ? "Reason (required)" : "Note (optional)"}
                maxLength={200}
                value={note}
                onChange={(event) => setNote(event.target.value)}
              />
            )}
          </div>
        }
        confirmLabel={acting ? STEP_LABEL[acting.step] : "Confirm"}
        onCancel={() => setActing(null)}
        onConfirm={async () => {
          if (!acting) return;
          if (stepNeedsReason(acting.step) && note.trim().length < 3) {
            throw new Error("Give the reason (at least 3 characters).");
          }
          try {
            await apiFetch(`/api/v1/outpasses/${acting.row.id}`, {
              json: { step: acting.step, note: note.trim() || undefined },
            });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          setActing(null);
          setVersion((value) => value + 1);
          toast.show("Saved.");
        }}
      />
    </section>
  );
}
