"use client";

import { useEffect, useState } from "react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { useListParams } from "@/components/ui/use-list-params";
import { useRequestId } from "@/components/ui/use-request-id";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, formatBs } from "@/lib/dates-bs";
import type { VisitList, VisitRow } from "@/modules/outpass/schemas";
import { useHostelOptions } from "../hostel/hostel-options";

const when = (iso: string) => {
  const date = new Date(iso);
  const ad = date.toLocaleDateString("en-CA", { timeZone: "Asia/Kathmandu" });
  const time = date.toLocaleTimeString("en-GB", { timeZone: "Asia/Kathmandu", hour: "2-digit", minute: "2-digit" });
  return `${formatBs(adToBs(ad), "D MMM")} ${time}`;
};

/**
 * Guardian visits: visitor, relation, phone, purpose, time in (now) and time out. A visitor
 * who is not saved as a guardian of the student asks for a confirm (logged as unregistered).
 */
export function VisitsTab() {
  const toast = useToast();
  const hostels = useHostelOptions();
  const { params, update } = useListParams();
  const [hostelId, setHostelId] = useState("");
  const [data, setData] = useState<VisitList | null>(null);
  const [load, setLoad] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [name, setName] = useState("");
  const [relation, setRelation] = useState("");
  const [phone, setPhone] = useState("");
  const [purpose, setPurpose] = useState("");
  const [warning, setWarning] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [closing, setClosing] = useState<VisitRow | null>(null);
  const request = useRequestId();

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
    if (params.q) query.set("q", params.q);
    setLoad("loading");
    apiFetch<{ data: VisitList }>(`/api/v1/guardian-visits?${query.toString()}`, { signal: controller.signal })
      .then((body) => {
        setData(body.data);
        setLoad("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setLoad("error");
      });
    return () => controller.abort();
  }, [params.from, params.to, params.page, params.pageSize, params.q, hostelId, version]);

  // D-147: one request id per visit (the confirm after the warning sends the same one, as the
  // warning saved nothing); a double click or a retry logs one visit.
  const add = (confirmUnregistered: boolean) => request.guard(() => save(confirmUnregistered));
  async function save(confirmUnregistered: boolean) {
    if (!student) return;
    setSaving(true);
    const values = {
      hostelId,
      studentId: student.value,
      visitorName: name.trim(),
      relation: relation.trim() || undefined,
      phone: phone.trim() || undefined,
      purpose: purpose.trim() || undefined,
    };
    const requestId = request.idFor(values);
    try {
      const answer = await apiFetch<{ data: { registered: boolean } }>("/api/v1/guardian-visits", {
        json: { ...values, confirmUnregistered, requestId },
        idempotencyKey: requestId,
      });
      request.renew();
      setWarning(null);
      setStudent(null);
      setName("");
      setRelation("");
      setPhone("");
      setPurpose("");
      setVersion((value) => value + 1);
      toast.show(answer.data.registered ? "Visit logged." : "Visit logged as a visitor not saved as a guardian.");
    } catch (cause) {
      const code = cause instanceof ApiError ? cause.details.find((d) => d.path === "code")?.issue : null;
      if (code === "UNREGISTERED_VISITOR" && cause instanceof ApiError) setWarning(cause.message);
      else {
        setWarning(null);
        toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
      }
    } finally {
      setSaving(false);
    }
  }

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
      </div>
      {hostelId && (
        <div className="grid gap-3 rounded border border-line p-3 sm:grid-cols-4">
          <div className="sm:col-span-2">
            <AsyncSelect
              key={hostelId}
              label="Student visited"
              endpoint={`/api/v1/hostel-students?hostelId=${hostelId}`}
              value={student}
              onChange={setStudent}
              placeholder="Type a name or room"
            />
          </div>
          <Input label="Visitor name" maxLength={100} value={name} onChange={(event) => setName(event.target.value)} />
          <Input label="Relation" maxLength={50} value={relation} onChange={(event) => setRelation(event.target.value)} />
          <Input label="Phone" maxLength={20} value={phone} onChange={(event) => setPhone(event.target.value)} />
          <div className="sm:col-span-2">
            <Input label="Purpose" maxLength={200} value={purpose} onChange={(event) => setPurpose(event.target.value)} />
          </div>
          <Button className="self-end" loading={saving} disabled={!student || !name.trim()} onClick={() => add(false)}>
            Log visit (time in now)
          </Button>
        </div>
      )}
      <ReportToolbar searchPlaceholder="Search student or visitor" />
      <p className="text-sm">
        {data ? `${data.total} visits · ${data.totals.inside} still inside · ${data.totals.unregistered} not saved as guardians` : ""}
      </p>
      <DataTable
        caption="Guardian visits"
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        status={load}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No visit in this range."
        columns={[
          { key: "in", header: "In", cell: (row) => when(row.time_in) },
          { key: "student", header: "Student", primary: true, cell: (row) => `${row.full_name} (${row.student_no})` },
          {
            key: "visitor",
            header: "Visitor",
            cell: (row) => (
              <span className="flex flex-wrap items-center gap-1">
                {row.visitor_name}
                {row.relation ? ` (${row.relation})` : ""}
                {!row.guardian_id && <Badge tone="alert">Not a saved guardian</Badge>}
              </span>
            ),
          },
          { key: "phone", header: "Phone", lowPriority: true, cell: (row) => row.phone ?? "" },
          { key: "purpose", header: "Purpose", lowPriority: true, cell: (row) => row.purpose ?? "" },
          {
            key: "out",
            header: "Out",
            cell: (row) =>
              row.time_out ? (
                when(row.time_out)
              ) : (
                <Button size="sm" variant="secondary" onClick={() => setClosing(row)}>
                  Left now
                </Button>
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
        open={warning !== null}
        title="Visitor not saved as a guardian"
        summary={`${warning ?? ""} Check the visitor's identity before letting the visit go ahead.`}
        confirmLabel="Log visit anyway"
        onCancel={() => setWarning(null)}
        onConfirm={() => add(true)}
      />
      <ConfirmDialog
        open={closing !== null}
        tone="primary"
        title="Visitor left"
        summary={`${closing?.visitor_name ?? ""} left now (visiting ${closing?.full_name ?? ""}).`}
        confirmLabel="Save time out"
        onCancel={() => setClosing(null)}
        onConfirm={async () => {
          if (!closing) return;
          try {
            await apiFetch(`/api/v1/guardian-visits/${closing.id}/close`, { json: {} });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          setClosing(null);
          setVersion((value) => value + 1);
          toast.show("Saved.");
        }}
      />
    </section>
  );
}
