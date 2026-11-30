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
import { useRequestId } from "@/components/ui/use-request-id";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, bsToAd, formatBs, todayBs } from "@/lib/dates-bs";
import type { LaundryList, LaundryRow } from "@/modules/mess/schemas";
import { useHostelOptions } from "../hostel/hostel-options";

const bs = (ad: string) => formatBs(adToBs(ad), "D MMM YYYY");
const STATUS = { given: "With the laundry", returned: "Returned", cancelled: "Cancelled" } as const;
type Closing = { row: LaundryRow; action: "return" | "cancel" };

/**
 * Laundry log (no fee): clothes given (date, items, note), returned (date, count back,
 * missing / damaged note) or cancelled with a reason. Owner and Manager any hostel; a warden
 * their own. Opens on Today with the presets; filters hostel and status; server-paged.
 */
export function LaundryTab() {
  const toast = useToast();
  const hostels = useHostelOptions();
  const { params, update } = useListParams();
  const [hostelId, setHostelId] = useState("");
  const [status, setStatus] = useState("");
  const [data, setData] = useState<LaundryList | null>(null);
  const [load, setLoad] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [givenBs, setGivenBs] = useState(todayBs());
  const [items, setItems] = useState("");
  const [note, setNote] = useState("");
  const [adding, setAdding] = useState(false);
  const [closing, setClosing] = useState<Closing | null>(null);
  const [backBs, setBackBs] = useState(todayBs());
  const [count, setCount] = useState("");
  const [text, setText] = useState("");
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
    if (status) query.set("status", status);
    if (params.q) query.set("q", params.q);
    setLoad("loading");
    apiFetch<{ data: LaundryList }>(`/api/v1/laundry?${query.toString()}`, { signal: controller.signal })
      .then((body) => {
        setData(body.data);
        setLoad("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setLoad("error");
      });
    return () => controller.abort();
  }, [params.from, params.to, params.page, params.pageSize, params.q, hostelId, status, version]);

  // D-147: one request id per entry; a double click or a retry saves one row.
  const add = () => request.guard(save);
  async function save() {
    if (!student || !hostelId) return;
    setAdding(true);
    const values = {
      hostelId,
      studentId: student.value,
      givenOn: bsToAd(givenBs),
      items: Number(items),
      note: note.trim() || undefined,
    };
    const requestId = request.idFor(values);
    try {
      await apiFetch("/api/v1/laundry", { json: { ...values, requestId }, idempotencyKey: requestId });
      request.renew();
      setStudent(null);
      setItems("");
      setNote("");
      setVersion((value) => value + 1);
      toast.show("Laundry entry saved.");
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
    } finally {
      setAdding(false);
    }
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
          options={Object.entries(STATUS).map(([value, label]) => ({ value, label }))}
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
          <BsDatePicker label="Given on" value={givenBs} onChange={setGivenBs} max={todayBs()} required />
          <Input label="Items" inputMode="numeric" value={items} onChange={(event) => setItems(event.target.value)} />
          <div className="sm:col-span-3">
            <Input label="Note (optional)" maxLength={200} value={note} onChange={(event) => setNote(event.target.value)} />
          </div>
          <Button
            className="self-end"
            loading={adding}
            disabled={!student || !/^\d{1,3}$/.test(items) || Number(items) < 1}
            onClick={add}
          >
            Add to laundry
          </Button>
        </div>
      )}
      <ReportToolbar searchPlaceholder="Search student" />
      <div className="flex flex-wrap items-center justify-between gap-2 text-sm">
        <p>
          {data
            ? `${data.totals.given} with the laundry (${data.totals.items_out} items) · ${data.totals.returned} returned · ${data.totals.with_issue} with missing or damaged items`
            : ""}
        </p>
        <a className="text-primary underline" href={`/boarding/mess-laundry/laundry-print?${printQuery.toString()}`} target="_blank" rel="noreferrer">
          Print list (A4)
        </a>
      </div>
      <DataTable
        caption="Laundry log"
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        status={load}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No laundry entry in this range."
        columns={[
          { key: "given", header: "Given", cell: (row) => bs(row.given_on) },
          { key: "student", header: "Student", primary: true, cell: (row) => `${row.full_name} (${row.student_no})` },
          { key: "hostel", header: "Hostel", lowPriority: true, cell: (row) => row.hostel_name },
          { key: "items", header: "Items", numeric: true, cell: (row) => String(row.items_count) },
          {
            key: "status",
            header: "Status",
            cell: (row) =>
              row.status === "returned" ? (
                <span className="flex flex-wrap items-center gap-1">
                  {bs(row.returned_on ?? row.given_on)} · {row.returned_count} back
                  {(row.issue || (row.returned_count ?? 0) < row.items_count) && (
                    <Badge tone="alert">{row.issue ?? "Missing items"}</Badge>
                  )}
                </span>
              ) : row.status === "cancelled" ? (
                <Badge>Cancelled: {row.cancel_reason}</Badge>
              ) : (
                <Badge tone="primary">{STATUS.given}</Badge>
              ),
          },
          { key: "note", header: "Note", lowPriority: true, cell: (row) => row.note ?? "" },
          {
            key: "actions",
            header: "",
            cell: (row) =>
              row.status === "given" && (
                <span className="flex gap-1">
                  <Button
                    size="sm"
                    variant="secondary"
                    onClick={() => {
                      setClosing({ row, action: "return" });
                      setCount(String(row.items_count));
                      setText("");
                      setBackBs(todayBs());
                    }}
                  >
                    Returned
                  </Button>
                  <Button
                    size="sm"
                    variant="ghost"
                    onClick={() => {
                      setClosing({ row, action: "cancel" });
                      setText("");
                    }}
                  >
                    Cancel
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
      <ConfirmDialog
        open={closing !== null}
        tone={closing?.action === "return" ? "primary" : "danger"}
        title={closing?.action === "return" ? "Clothes returned" : "Cancel laundry entry"}
        summary={
          closing?.action === "return" ? (
            <div className="flex flex-col gap-2">
              <p>
                {closing.row.full_name}: {closing.row.items_count} item(s) given on {bs(closing.row.given_on)}.
              </p>
              <BsDatePicker label="Returned on" value={backBs} onChange={setBackBs} max={todayBs()} required />
              <Input label="Items back" inputMode="numeric" value={count} onChange={(event) => setCount(event.target.value)} />
              <Input
                label="Missing or damaged (needed when fewer items came back)"
                maxLength={200}
                value={text}
                onChange={(event) => setText(event.target.value)}
              />
            </div>
          ) : (
            <div className="flex flex-col gap-2">
              <p>Cancel a wrong entry. It stays in the log as cancelled.</p>
              <Input label="Reason" maxLength={200} value={text} onChange={(event) => setText(event.target.value)} />
            </div>
          )
        }
        confirmLabel={closing?.action === "return" ? "Save return" : "Cancel entry"}
        onCancel={() => setClosing(null)}
        onConfirm={async () => {
          if (!closing) return;
          try {
            await apiFetch(`/api/v1/laundry/${closing.row.id}`, {
              json:
                closing.action === "return"
                  ? { action: "return", returnedOn: bsToAd(backBs), count: Number(count), issue: text.trim() || undefined }
                  : { action: "cancel", reason: text.trim() },
            });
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
