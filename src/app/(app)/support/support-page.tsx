"use client";

import { useEffect, useId, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DataTable } from "@/components/ui/data-table";
import { controlClass } from "@/components/ui/field";
import { Modal } from "@/components/ui/modal";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, formatBs } from "@/lib/dates-bs";
import { STATUS_LABEL, type SupportList, type SupportRequest, type SupportStatus } from "@/modules/support/schemas";

const FILTERS = [
  { value: "active", label: "Open and in progress" },
  { value: "fixed", label: "Fixed" },
  { value: "closed", label: "Closed" },
  { value: "all", label: "All" },
];
const when = (iso: string) => {
  try {
    return `${formatBs(adToBs(iso.slice(0, 10)), "D MMM")} ${new Date(iso).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit", timeZone: "Asia/Kathmandu" })}`;
  } catch {
    return iso;
  }
};
const tone = (row: SupportRequest) =>
  row.status === "fixed" || row.status === "closed" ? "primary" : row.urgency === "blocking" ? "alert" : "neutral";

/** Support requests (T7.7): report from any page with "Report a problem" in the top bar. */
export function SupportPage() {
  const toast = useToast();
  const resolutionId = useId();
  const [filter, setFilter] = useState("active");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(25);
  const [data, setData] = useState<SupportList | null>(null);
  const [state, setState] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [editing, setEditing] = useState<SupportRequest | null>(null);
  const [status, setStatus] = useState<SupportStatus>("in_progress");
  const [resolution, setResolution] = useState("");
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    setState("loading");
    apiFetch<{ data: SupportList }>(`/api/v1/support-requests?status=${filter}&page=${page}&pageSize=${pageSize}`)
      .then((body) => {
        setData(body.data);
        setState("ready");
      })
      .catch(() => setState("error"));
  }, [filter, page, pageSize, version]);

  async function save() {
    if (!editing) return;
    setBusy(true);
    try {
      await apiFetch(`/api/v1/support-requests/${editing.id}`, { method: "PATCH", json: { status, resolution } });
      setEditing(null);
      setVersion((count) => count + 1);
      toast.show(`SUP-${editing.requestNo} saved.`);
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="flex flex-col gap-4">
      <div>
        <h1 className="text-xl font-semibold">Support Requests</h1>
        <p className="text-sm text-ink-muted">
          {data?.owner ? "Every request of the school." : "Your requests."} Use &quot;Report a problem&quot; at the
          top of any page. Urgent and blocking: also phone the maintainer.
        </p>
      </div>
      <div className="flex flex-wrap items-end gap-3">
        <Select
          label="Show"
          value={filter}
          onChange={(event) => {
            setFilter(event.target.value);
            setPage(1);
          }}
          options={FILTERS}
        />
        {data && data.blocking > 0 && <Badge tone="alert">{data.blocking} blocking</Badge>}
      </div>
      <DataTable
        caption="Support requests"
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        status={state}
        onRetry={() => setVersion((count) => count + 1)}
        emptyMessage="No request."
        columns={[
          { key: "no", header: "No.", primary: true, cell: (row) => `SUP-${row.requestNo}` },
          {
            key: "summary",
            header: "Problem",
            cell: (row) => (
              <span className="flex flex-col">
                <span className="font-medium">{row.summary}</span>
                {row.details && <span className="text-ink-muted">{row.details}</span>}
                {row.page && <span className="text-xs text-ink-muted">Page {row.page}</span>}
              </span>
            ),
          },
          {
            key: "status",
            header: "Status",
            cell: (row) => (
              <Badge tone={tone(row)}>
                {STATUS_LABEL[row.status]}
                {row.urgency === "blocking" && row.status !== "fixed" && row.status !== "closed" ? " · blocking" : ""}
              </Badge>
            ),
          },
          { key: "resolution", header: "What was done", lowPriority: true, cell: (row) => row.resolution ?? "" },
          {
            key: "by",
            header: "Reported",
            lowPriority: true,
            cell: (row) => `${row.createdBy ?? ""} · ${when(row.createdAt)}`,
          },
          ...(data?.owner
            ? [
                {
                  key: "update",
                  header: "",
                  cell: (row: SupportRequest) => (
                    <Button
                      size="sm"
                      variant="secondary"
                      onClick={() => {
                        setEditing(row);
                        setStatus(row.status === "open" ? "in_progress" : row.status);
                        setResolution(row.resolution ?? "");
                      }}
                    >
                      Update
                    </Button>
                  ),
                },
              ]
            : []),
        ]}
      />
      {data && (
        <Pager
          mode="offset"
          total={data.total}
          page={page}
          pageSize={pageSize}
          onPageChange={setPage}
          onPageSizeChange={(size) => {
            setPageSize(size);
            setPage(1);
          }}
        />
      )}
      <Modal
        open={editing !== null}
        onClose={() => setEditing(null)}
        title={editing ? `Update SUP-${editing.requestNo}` : "Update"}
        footer={
          <>
            <Button variant="secondary" onClick={() => setEditing(null)}>
              Cancel
            </Button>
            <Button
              onClick={save}
              loading={busy}
              disabled={(status === "fixed" || status === "closed") && resolution.trim().length < 3}
            >
              Save
            </Button>
          </>
        }
      >
        <div className="flex flex-col gap-3">
          <p className="text-sm">{editing?.summary}</p>
          <Select
            label="Status"
            value={status}
            onChange={(event) => setStatus(event.target.value as SupportStatus)}
            options={(["open", "in_progress", "fixed", "closed"] as const).map((value) => ({
              value,
              label: STATUS_LABEL[value],
            }))}
          />
          <div className="flex flex-col gap-1">
            <label htmlFor={resolutionId} className="text-sm font-medium">
              What was done {(status === "fixed" || status === "closed") && <span className="text-alert">*</span>}
            </label>
            <textarea
              id={resolutionId}
              rows={3}
              maxLength={1000}
              value={resolution}
              onChange={(event) => setResolution(event.target.value)}
              className={`${controlClass(false)} h-auto py-2`}
            />
          </div>
        </div>
      </Modal>
    </div>
  );
}
