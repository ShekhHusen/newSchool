"use client";

import { useEffect, useState, type FormEvent } from "react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { ConfiguredInput } from "@/components/form-config/configured-input";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { Button } from "@/components/ui/button";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import type { ConfiguredField } from "@/modules/form-config/field-config";

type Row = { id: string } & Record<string, string | null | undefined>;
const SCREEN = "dev_demo_contact";

export function FieldConfigDemo() {
  const toast = useToast();
  const { config, status: configStatus, reload, replace } = useFormConfig(SCREEN);
  const [rows, setRows] = useState<Row[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [listStatus, setListStatus] = useState<"loading" | "error" | "ready">("loading");
  const [listVersion, setListVersion] = useState(0);
  const [editing, setEditing] = useState<Row | null>(null);
  const [values, setValues] = useState<Record<string, string>>({});
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    setListStatus("loading");
    apiFetch<{ data: { rows: Row[]; total: number } }>(
      `/api/dev/demo-contacts?page=${page}&pageSize=${pageSize}`,
      { signal: controller.signal },
    )
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setListStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setListStatus("error");
      });
    return () => controller.abort();
    // The list reloads after Configure too, so a hidden column also leaves the data.
  }, [page, pageSize, listVersion, config]);

  if (!config) {
    return configStatus === "error" ? (
      <Button variant="secondary" onClick={reload}>
        Could not load the form. Try again
      </Button>
    ) : (
      <p className="text-sm text-ink-muted">Loading…</p>
    );
  }

  const visible = config.fields.filter((field) => field.enabled);
  const columns: Column<Row>[] = visible.map((field, index) => ({
    key: field.key,
    header: field.label,
    primary: index === 0,
    cell: (row) => row[field.key] ?? "",
  }));
  columns.push({
    key: "edit",
    header: "",
    cell: (row) => (
      <Button variant="ghost" size="sm" onClick={() => startEdit(row)}>
        Edit
      </Button>
    ),
  });

  function startEdit(row: Row) {
    setEditing(row);
    setErrors({});
    setValues(Object.fromEntries(visible.map((field) => [field.key, row[field.key] ?? ""])));
  }

  function resetForm() {
    setEditing(null);
    setValues({});
    setErrors({});
  }

  async function submit(event: FormEvent) {
    event.preventDefault();
    setSaving(true);
    setErrors({});
    // Only visible fields are sent; the server refuses hidden ones and keeps their data.
    const body = Object.fromEntries(visible.map((field) => [field.key, values[field.key] ?? ""]));
    try {
      await apiFetch(editing ? `/api/dev/demo-contacts/${editing.id}` : "/api/dev/demo-contacts", {
        method: editing ? "PATCH" : "POST",
        json: body,
      });
      toast.show(editing ? "Saved." : "Added.");
      resetForm();
      setListVersion((value) => value + 1);
    } catch (cause) {
      if (cause instanceof ApiError && cause.details.length > 0) {
        setErrors(Object.fromEntries(cause.details.map((detail) => [detail.path, detail.issue])));
      } else {
        toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
      }
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="flex max-w-3xl flex-col gap-4">
      <div className="flex items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Field configuration demo</h1>
        <ConfigureFields config={config} onSaved={replace} />
      </div>

      <form
        onSubmit={submit}
        className="grid gap-3 rounded border border-line bg-surface p-4 sm:grid-cols-2"
        noValidate
      >
        {visible.map((field: ConfiguredField) => (
          <ConfiguredInput
            key={field.key}
            field={field}
            value={values[field.key] ?? ""}
            error={errors[field.key]}
            onChange={(value) => setValues((current) => ({ ...current, [field.key]: value }))}
          />
        ))}
        <div className="flex gap-2 sm:col-span-2">
          <Button type="submit" loading={saving}>
            {editing ? "Save changes" : "Add contact"}
          </Button>
          {editing && (
            <Button variant="secondary" onClick={resetForm} disabled={saving}>
              Cancel
            </Button>
          )}
        </div>
      </form>

      <DataTable
        caption="Demo contacts"
        columns={columns}
        rows={rows}
        rowKey={(row) => row.id}
        status={listStatus}
        onRetry={() => setListVersion((value) => value + 1)}
        emptyMessage="No contacts yet. Add one above."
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
    </div>
  );
}
