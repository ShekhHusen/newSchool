"use client";

import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { Select } from "@/components/ui/select";
import { useListParams } from "@/components/ui/use-list-params";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, formatBs } from "@/lib/dates-bs";
import { ApplyForm } from "./apply-form";

type Row = {
  id: string;
  applicant_kind: "student" | "employee";
  applicant: string;
  type_name: string;
  from_date: string;
  to_date: string;
  reason: string;
  status: "pending" | "approved" | "rejected";
  decision_note: string | null;
};
type Decision = { row: Row; approve: boolean };

const bs = (ad: string) => formatBs(adToBs(ad));
const TONE = { pending: "neutral", approved: "primary", rejected: "alert" } as const;

/** Leave applications (FR-44): opens on Today; Pending shows every waiting application. */
export function LeavePage({ canDecide, office }: { canDecide: boolean; office: boolean }) {
  const toast = useToast();
  const { params, update } = useListParams();
  const [statusFilter, setStatusFilter] = useState("");
  const [rows, setRows] = useState<Row[]>([]);
  const [total, setTotal] = useState(0);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [applying, setApplying] = useState(false);
  const [deciding, setDeciding] = useState<Decision | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      page: String(params.page),
      pageSize: String(params.pageSize),
    });
    if (statusFilter) query.set("status", statusFilter);
    setStatus("loading");
    apiFetch<{ data: { rows: Row[]; total: number } }>(`/api/v1/leave?${query.toString()}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [params.from, params.to, params.page, params.pageSize, statusFilter, version]);

  async function decide(decision: Decision, note: string) {
    try {
      const body = await apiFetch<{ data: { daysMarked: number } }>(
        `/api/v1/leave/${decision.row.id}/decide`,
        { method: "POST", json: { approve: decision.approve, note: note || undefined } },
      );
      toast.show(
        decision.approve
          ? `Approved. ${body.data.daysMarked} day(s) marked as leave.`
          : "Rejected. Attendance is unchanged.",
      );
      setVersion((value) => value + 1);
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
    } finally {
      setDeciding(null);
    }
  }

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Leave Applications</h1>
        <Button onClick={() => setApplying(true)}>Apply for leave</Button>
      </div>
      <ReportToolbar search={false} />
      <Select
        label="Status"
        className="w-48"
        value={statusFilter}
        onChange={(event) => {
          setStatusFilter(event.target.value);
          update({ page: 1 });
        }}
        options={[
          { value: "", label: "All" },
          { value: "pending", label: "Pending (all dates)" },
          { value: "approved", label: "Approved" },
          { value: "rejected", label: "Rejected" },
        ]}
      />
      <DataTable
        caption="Leave applications"
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No leave application in this range."
        rows={rows}
        rowKey={(row) => row.id}
        columns={[
          { key: "applicant", header: "Applicant", primary: true, cell: (row) => row.applicant },
          { key: "type", header: "Type", cell: (row) => row.type_name },
          {
            key: "dates",
            header: "Dates (BS)",
            cell: (row) =>
              row.from_date === row.to_date
                ? bs(row.from_date)
                : `${bs(row.from_date)} – ${bs(row.to_date)}`,
          },
          { key: "reason", header: "Reason", lowPriority: true, cell: (row) => row.reason },
          {
            key: "status",
            header: "Status",
            cell: (row) => <Badge tone={TONE[row.status]}>{row.status}</Badge>,
          },
          ...(canDecide
            ? [
                {
                  key: "actions",
                  header: "",
                  cell: (row: Row) =>
                    row.status === "pending" ? (
                      <span className="flex gap-1">
                        <Button size="sm" onClick={() => setDeciding({ row, approve: true })}>
                          Approve
                        </Button>
                        <Button
                          size="sm"
                          variant="ghost"
                          onClick={() => setDeciding({ row, approve: false })}
                        >
                          Reject
                        </Button>
                      </span>
                    ) : null,
                },
              ]
            : []),
        ]}
        footer={
          <Pager
            mode="offset"
            total={total}
            page={params.page}
            pageSize={params.pageSize}
            onPageChange={(page) => update({ page })}
            onPageSizeChange={(pageSize) => update({ pageSize })}
          />
        }
      />
      {applying && (
        <ApplyForm
          open
          office={office}
          onClose={() => setApplying(false)}
          onDone={() => {
            setApplying(false);
            setVersion((value) => value + 1);
          }}
        />
      )}
      <ConfirmDialog
        open={deciding !== null}
        title={deciding?.approve ? "Approve leave" : "Reject leave"}
        summary={
          deciding
            ? deciding.approve
              ? `${deciding.row.applicant}: every day from ${bs(deciding.row.from_date)} to ${bs(deciding.row.to_date)} (except holidays and weekly offs) is marked as ${deciding.row.type_name}, replacing what was marked.`
              : `${deciding.row.applicant}: the application is rejected and attendance stays as it is.`
            : ""
        }
        confirmLabel={deciding?.approve ? "Approve" : "Reject"}
        tone={deciding?.approve ? "primary" : "danger"}
        onConfirm={(note) => (deciding ? decide(deciding, note) : undefined)}
        onCancel={() => setDeciding(null)}
      />
    </div>
  );
}
