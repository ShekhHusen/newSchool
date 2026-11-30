"use client";

import { useEffect, useState, type FormEvent } from "react";
import { Plus } from "lucide-react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { ConfiguredInput } from "@/components/form-config/configured-input";
import { bodyFrom, formValuesFrom } from "@/components/form-config/form-values";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DataTable } from "@/components/ui/data-table";
import { Modal } from "@/components/ui/modal";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { showBs } from "../../people/students/student-labels";
import {
  DOCUMENT_TYPES,
  formatSeriesNo,
  seriesProblems,
  type SeriesDesign,
} from "@/modules/money-setup/series";

type Series = {
  id: string;
  document_type: string;
  kind: SeriesDesign["kind"];
  prefix: string;
  suffix: string;
  body_length: number;
  total_length: number | null;
  start_no: number;
  end_no: number | null;
  valid_from: string | null;
  valid_to: string | null;
  restart_each_year: boolean;
  /** A changed "restart each year" waiting for the first use in the next fiscal year (D-119). */
  restart_each_year_next?: boolean | null;
  is_active: boolean;
  last_used: number;
  next_no: string | null;
};
const TYPE = Object.fromEntries(DOCUMENT_TYPES.map((item) => [item.value, item.label]));

/**
 * Number series (T1.11b, D-048): one row per series with its next number. A series
 * without a design uses the default {prefix}-{FY}-{6 digits} on first use (D-084).
 */
export function NumberSeriesPage({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const { config, replace } = useFormConfig("number_series");
  const [rows, setRows] = useState<Series[]>([]);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [editing, setEditing] = useState<Series | null>(null);
  const [open, setOpen] = useState(false);

  useEffect(() => {
    setStatus("loading");
    apiFetch<{ data: { rows: Series[] } }>("/api/v1/number-series")
      .then((body) => {
        setRows(body.data.rows);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [version]);

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Number Series</h1>
        {canEdit && (
          <div className="flex gap-2">
            {config && <ConfigureFields config={config} onSaved={replace} />}
            <Button
              disabled={!config}
              onClick={() => {
                setEditing(null);
                setOpen(true);
              }}
            >
              <Plus className="size-4" aria-hidden />
              New series
            </Button>
          </div>
        )}
      </div>
      <p className="text-sm text-ink-muted">
        Numbers only go up. Once a series is used, its start number can only be raised above the
        last used number. Receipts without a series use SR-{"{FY}"}-000001 and JR-{"{FY}"}-000001.
      </p>
      <DataTable
        caption="Number series"
        status={status}
        rows={rows}
        rowKey={(row) => row.id}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No series yet; defaults are made on first use."
        columns={[
          {
            key: "type",
            header: "Document",
            primary: true,
            cell: (row) => TYPE[row.document_type] ?? row.document_type,
          },
          {
            key: "next",
            header: "Next number",
            cell: (row) => <span className="font-medium">{row.next_no ?? "—"}</span>,
          },
          { key: "used", header: "Last used", numeric: true, cell: (row) => row.last_used || "—" },
          {
            key: "valid",
            header: "Valid",
            lowPriority: true,
            cell: (row) =>
              row.valid_from || row.valid_to
                ? `${row.valid_from ? showBs(row.valid_from) : "…"} – ${row.valid_to ? showBs(row.valid_to) : "…"}`
                : "Always",
          },
          {
            key: "end",
            header: "End no.",
            lowPriority: true,
            numeric: true,
            cell: (row) => row.end_no ?? "—",
          },
          {
            key: "state",
            header: "Status",
            cell: (row) =>
              row.is_active ? <Badge tone="primary">Active</Badge> : <Badge>Off</Badge>,
          },
          ...(canEdit
            ? [
                {
                  key: "edit",
                  header: "",
                  cell: (row: Series) => (
                    <Button
                      size="sm"
                      variant="ghost"
                      onClick={() => {
                        setEditing(row);
                        setOpen(true);
                      }}
                    >
                      Edit
                    </Button>
                  ),
                },
              ]
            : []),
        ]}
      />
      {config && (
        <SeriesForm
          open={open}
          series={editing}
          fields={config.fields}
          onClose={() => setOpen(false)}
          onSaved={(message) => {
            setOpen(false);
            setVersion((value) => value + 1);
            toast.show(message);
          }}
        />
      )}
    </div>
  );
}

function SeriesForm({
  open,
  series,
  fields,
  onClose,
  onSaved,
}: {
  open: boolean;
  series: Series | null;
  fields: import("@/modules/form-config/field-config").ConfiguredField[];
  onClose: () => void;
  onSaved: (message: string) => void;
}) {
  const [values, setValues] = useState<Record<string, string>>({});
  const [original, setOriginal] = useState<Record<string, string>>({});
  const [documentType, setDocumentType] = useState("student_receipt");
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const visible = fields.filter((field) => field.enabled);

  useEffect(() => {
    if (!open) return;
    const loaded = formValuesFrom(
      fields,
      series ?? {
        kind: "alphanumeric",
        body_length: 6,
        start_no: 1,
        restart_each_year: true,
        is_active: true,
      },
    );
    setValues(loaded);
    setOriginal(series ? loaded : {});
    setError(null);
  }, [open, series, fields]);

  const design: SeriesDesign = {
    kind: (values.kind || "auto") as SeriesDesign["kind"],
    prefix: values.prefix ?? "",
    suffix: values.suffix ?? "",
    bodyLength: Number(values.body_length) || 6,
    totalLength: values.total_length ? Number(values.total_length) : null,
  };
  const start = Math.max(Number(values.start_no) || 1, (series?.last_used ?? 0) + 1);
  const problems = seriesProblems(
    design,
    Number(values.start_no) || 0,
    values.end_no ? Number(values.end_no) : null,
  );

  async function submit(event: FormEvent) {
    event.preventDefault();
    setSaving(true);
    setError(null);
    const body = bodyFrom(visible, values, series ? original : null);
    try {
      if (series)
        await apiFetch(`/api/v1/number-series/${series.id}`, { method: "PATCH", json: body });
      else
        await apiFetch("/api/v1/number-series", { json: { ...body, document_type: documentType } });
      onSaved(series ? "Series saved." : "Series added.");
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal
      open={open}
      onClose={onClose}
      dismissible={!saving}
      size="lg"
      title={series ? `Edit series: ${TYPE[series.document_type] ?? ""}` : "New number series"}
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button type="submit" form="series-form" loading={saving} disabled={problems.length > 0}>
            Save
          </Button>
        </>
      }
    >
      <form id="series-form" onSubmit={submit} className="grid gap-3 sm:grid-cols-2" noValidate>
        {!series && (
          <Select
            label="Document"
            required
            value={documentType}
            onChange={(event) => setDocumentType(event.target.value)}
            options={DOCUMENT_TYPES}
          />
        )}
        {visible.map((field) => (
          <ConfiguredInput
            key={field.key}
            field={field}
            value={values[field.key] ?? ""}
            onChange={(value) => setValues((current) => ({ ...current, [field.key]: value }))}
          />
        ))}
        {series &&
          series.restart_each_year_next !== null &&
          series.restart_each_year_next !== undefined && (
            <p className="text-sm text-alert sm:col-span-2">
              &quot;Restart each year&quot; changes to{" "}
              {series.restart_each_year_next ? "on" : "off"} at the first number of the next fiscal
              year. Numbers in this year go on without a gap.
            </p>
          )}
        <p className="text-xs text-ink-muted sm:col-span-2">
          A change of &quot;Restart each year&quot; on a series already used this year waits for the
          next fiscal year. Numbers are never reused or skipped.
        </p>
        <div className="rounded border border-line p-3 text-sm sm:col-span-2">
          Sample: <span className="font-semibold">{formatSeriesNo(design, start, "2083/84")}</span>,
          then {formatSeriesNo(design, start + 1, "2083/84")}
          {series?.last_used ? ` · last used ${series.last_used}` : ""}
        </div>
        {problems.map((problem) => (
          <p key={problem} className="text-sm text-alert sm:col-span-2">
            {problem}
          </p>
        ))}
        {error && (
          <p role="alert" className="text-sm text-alert sm:col-span-2">
            {error}
          </p>
        )}
      </form>
    </Modal>
  );
}
