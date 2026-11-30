"use client";

import { useEffect, useState } from "react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { RecordForm } from "@/components/form-config/record-form";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { bsToAd } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import { CERTIFICATE_KINDS, kindLabel, type CertificateRow } from "@/modules/certificates/schemas";
import type { FieldValue } from "@/modules/form-config/field-config";
import { bsDate } from "@/modules/exams/schemas";
import { RowActions } from "../row-actions";

/** Certificate register (paged) with issue, print / reprint and void. */
export function CertificatesPage({ isOwner }: { isOwner: boolean }) {
  const toast = useToast();
  const { config, replace } = useFormConfig("certificates");
  const [kind, setKind] = useState("");
  const [q, setQ] = useState("");
  const [search, setSearch] = useState("");
  const [rows, setRows] = useState<CertificateRow[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [form, setForm] = useState<"character" | "transfer" | null>(null);
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [leaving, setLeaving] = useState("");
  const [reason, setReason] = useState("");
  const [confirmText, setConfirmText] = useState("");
  const [dues, setDues] = useState<number | null>(null);
  const [issueAnyway, setIssueAnyway] = useState(false);
  const [voiding, setVoiding] = useState<CertificateRow | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ page: String(page), pageSize: String(pageSize) });
    if (kind) query.set("kind", kind);
    if (search) query.set("q", search);
    setStatus("loading");
    apiFetch<{ data: { rows: CertificateRow[]; total: number } }>(
      `/api/v1/certificates?${query.toString()}`,
      {
        signal: controller.signal,
      },
    )
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [kind, search, page, pageSize, version]);

  function open(which: "character" | "transfer") {
    setStudent(null);
    setLeaving("");
    setReason("");
    setConfirmText("");
    setDues(null);
    setIssueAnyway(false);
    setForm(which);
  }

  useEffect(() => {
    setDues(null);
    setIssueAnyway(false);
    if (form !== "transfer" || !student) return;
    apiFetch<{ data: { duesPaisa: number } }>(
      `/api/v1/certificates/tc/dues?studentId=${student.value}`,
    )
      .then((body) => setDues(body.data.duesPaisa))
      .catch(() => setDues(null));
  }, [form, student]);

  const columns: Column<CertificateRow>[] = [
    { key: "no", header: "Number", primary: true, cell: (row) => row.certificate_no },
    { key: "kind", header: "Kind", cell: (row) => kindLabel(row.kind) },
    { key: "student", header: "Student", cell: (row) => `${row.full_name} (${row.student_no})` },
    { key: "class", header: "Class", lowPriority: true, cell: (row) => row.class_name },
    { key: "issued", header: "Issued on", cell: (row) => bsDate(row.issued_on) },
    {
      key: "prints",
      header: "Prints",
      numeric: true,
      lowPriority: true,
      cell: (row) => String(row.prints),
    },
    {
      key: "status",
      header: "Status",
      cell: (row) => (
        <Badge tone={row.status === "void" ? "alert" : "neutral"}>
          {row.status === "void" ? "Void" : "Issued"}
        </Badge>
      ),
    },
    {
      key: "actions",
      header: "",
      cell: (row) => (
        <RowActions
          label={`Actions for ${row.certificate_no}`}
          items={[
            {
              label: row.prints > 0 ? "Reprint" : "Print",
              run: () => window.open(`/academics/certificates/${row.id}`, "_blank", "noopener"),
            },
            ...(isOwner && row.status === "issued"
              ? [{ label: "Void", run: () => setVoiding(row) }]
              : []),
          ]}
        />
      ),
    },
  ];

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Certificates</h1>
        <div className="flex flex-wrap gap-2">
          {config && <ConfigureFields config={config} onSaved={replace} />}
          <Button onClick={() => open("character")} disabled={!config}>
            Character certificate
          </Button>
          {isOwner && (
            <Button variant="secondary" onClick={() => open("transfer")} disabled={!config}>
              Transfer certificate
            </Button>
          )}
        </div>
      </div>
      <form
        className="flex flex-wrap items-end gap-3"
        onSubmit={(event) => {
          event.preventDefault();
          setPage(1);
          setSearch(q.trim());
        }}
      >
        <Select
          label="Kind"
          className="w-full sm:w-56"
          options={CERTIFICATE_KINDS}
          placeholder="All"
          value={kind}
          onChange={(event) => {
            setPage(1);
            setKind(event.target.value);
          }}
        />
        <Input
          label="Search number or student"
          value={q}
          onChange={(event) => setQ(event.target.value)}
          className="w-full sm:w-64"
        />
        <Button type="submit" variant="secondary">
          Search
        </Button>
      </form>
      <DataTable
        caption="Certificate register"
        columns={columns}
        rows={rows}
        rowKey={(row) => row.id}
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No certificates issued yet."
        footer={
          <Pager
            mode="offset"
            total={total}
            page={page}
            pageSize={pageSize}
            onPageChange={setPage}
            onPageSizeChange={(size) => {
              setPageSize(size);
              setPage(1);
            }}
          />
        }
      />

      {config && form && (
        <RecordForm
          open
          title={form === "character" ? "Character certificate" : "Transfer certificate (TC)"}
          fields={config.fields}
          record={null}
          submitLabel={form === "character" ? "Issue" : "Issue TC and make inactive"}
          onClose={() => setForm(null)}
          extraBody={(): Record<string, FieldValue> =>
            form === "character"
              ? { student_id: student?.value ?? "" }
              : {
                  student_id: student?.value ?? "",
                  date_of_leaving: leaving ? bsToAd(leaving) : "",
                  reason,
                  confirm: confirmText,
                  issue_anyway: issueAnyway,
                }
          }
          onSubmit={async (body) => {
            const created = await apiFetch<{ data: { id: string } }>(
              form === "character" ? "/api/v1/certificates" : "/api/v1/certificates/tc",
              { json: body },
            );
            setForm(null);
            setVersion((value) => value + 1);
            toast.show(
              form === "character"
                ? "Certificate issued."
                : "TC issued. The student is now inactive.",
            );
            window.open(`/academics/certificates/${created.data.id}`, "_blank", "noopener");
          }}
        >
          <div className="sm:col-span-2">
            <AsyncSelect
              label="Student"
              endpoint="/api/v1/students/lookup"
              value={student}
              onChange={setStudent}
            />
          </div>
          {form === "transfer" && (
            <>
              <BsDatePicker
                label="Date of leaving"
                required
                value={leaving}
                onChange={setLeaving}
              />
              <Input
                label="Reason for leaving"
                required
                value={reason}
                maxLength={300}
                onChange={(event) => setReason(event.target.value)}
              />
              {dues !== null && (
                <div className="flex flex-col gap-1 text-sm sm:col-span-2">
                  <p className={dues > 0 ? "text-alert" : "text-ink-muted"}>
                    Outstanding dues: {formatRs(dues)}
                  </p>
                  {dues > 0 && (
                    <label className="flex items-center gap-2">
                      <input
                        type="checkbox"
                        className="size-4 accent-primary"
                        checked={issueAnyway}
                        onChange={(event) => setIssueAnyway(event.target.checked)}
                      />
                      Issue anyway (the reason above is kept in the audit trail)
                    </label>
                  )}
                </div>
              )}
              <p className="text-sm text-alert sm:col-span-2">
                The TC makes this student inactive and cannot be undone here. Type the student
                number to confirm.
              </p>
              <Input
                label="Type the student number"
                required
                value={confirmText}
                maxLength={40}
                onChange={(event) => setConfirmText(event.target.value)}
              />
            </>
          )}
        </RecordForm>
      )}

      <ConfirmDialog
        open={voiding !== null}
        title="Void certificate"
        tone="danger"
        summary={
          voiding
            ? `Void ${voiding.certificate_no}? The number stays used. A voided TC does not re-admit the student.`
            : ""
        }
        confirmLabel="Void"
        reasonRequired
        onCancel={() => setVoiding(null)}
        onConfirm={async (text) => {
          if (!voiding) return;
          try {
            await apiFetch(`/api/v1/certificates/${voiding.id}/void`, { json: { reason: text } });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not void.");
          }
          setVoiding(null);
          setVersion((value) => value + 1);
          toast.show("Certificate voided.");
        }}
      />
    </div>
  );
}
