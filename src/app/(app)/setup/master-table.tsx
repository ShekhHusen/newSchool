"use client";

import { useEffect, useState, type ReactNode } from "react";
import { Plus } from "lucide-react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { RecordForm } from "@/components/form-config/record-form";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import type { FieldValue } from "@/modules/form-config/field-config";

export type MasterRow = { id: string } & Record<string, unknown>;

/**
 * Server-paged list (D-047) of one money master with a create/edit form built from its
 * Configure screen (D-045). `filters` are sent as query parameters; `refs` adds the ids
 * chosen on the page (class, head, student) to every save; `formExtra` renders their
 * pickers inside the form. Delete asks for confirmation (lines and concessions only).
 */
export function MasterTable({
  screen,
  endpoint,
  title,
  columns,
  canEdit,
  filters = {},
  refs,
  formExtra,
  canDelete = false,
  addLabel = "Add",
  emptyMessage,
  ready = true,
  onChanged,
  rowActions,
  itemEndpoint,
  deleteSummary = "This line stops applying from the next dues run. Dues already generated stay as they are.",
}: {
  screen: string;
  endpoint: string;
  title: string;
  columns: Column<MasterRow>[];
  canEdit: boolean;
  filters?: Record<string, string>;
  refs?: (editing: MasterRow | null) => Record<string, FieldValue>;
  formExtra?: (editing: MasterRow | null) => ReactNode;
  canDelete?: boolean;
  addLabel?: string;
  emptyMessage: string;
  /** false hides the Add button until the page has its filters (e.g. a class). */
  ready?: boolean;
  onChanged?: () => void;
  /** Extra buttons per row (archive, ledger link…); `reload` refreshes the list. */
  rowActions?: (row: MasterRow, reload: () => void) => ReactNode;
  deleteSummary?: string;
  /** Where PATCH and DELETE of one row go (default `${endpoint}/${id}`). */
  itemEndpoint?: (id: string) => string;
}) {
  const toast = useToast();
  const { config, replace } = useFormConfig(screen);
  const [rows, setRows] = useState<MasterRow[]>([]);
  const [total, setTotal] = useState(0);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [editing, setEditing] = useState<MasterRow | null>(null);
  const [formOpen, setFormOpen] = useState(false);
  const [deleting, setDeleting] = useState<MasterRow | null>(null);
  const filterKey = JSON.stringify(filters);
  const rowUrl = (id: string) => (itemEndpoint ? itemEndpoint(id) : `${endpoint}/${id}`);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({
      page: String(page),
      pageSize: String(pageSize),
      ...(JSON.parse(filterKey) as Record<string, string>),
    });
    setStatus("loading");
    apiFetch<{ data: { rows: MasterRow[]; total: number } }>(`${endpoint}?${query.toString()}`, {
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
  }, [endpoint, page, pageSize, filterKey, version]);

  const changed = (message: string) => {
    setVersion((value) => value + 1);
    toast.show(message);
    onChanged?.();
  };

  const allColumns: Column<MasterRow>[] = canEdit
    ? [
        ...columns,
        {
          key: "actions",
          header: "",
          cell: (row) => (
            <span className="flex gap-1">
              <Button
                size="sm"
                variant="ghost"
                onClick={() => {
                  setEditing(row);
                  setFormOpen(true);
                }}
              >
                Edit
              </Button>
              {rowActions?.(row, () => setVersion((value) => value + 1))}
              {canDelete && row.used !== true && (
                <Button size="sm" variant="ghost" onClick={() => setDeleting(row)}>
                  Delete
                </Button>
              )}
            </span>
          ),
        },
      ]
    : rowActions
      ? [
          ...columns,
          {
            key: "actions",
            header: "",
            cell: (row) => (
              <span className="flex gap-1">
                {rowActions(row, () => setVersion((value) => value + 1))}
              </span>
            ),
          },
        ]
      : columns;

  return (
    <section className="flex flex-col gap-2">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-base font-medium">{title}</h2>
        {canEdit && (
          <div className="flex gap-2">
            {config && <ConfigureFields config={config} onSaved={replace} />}
            <Button
              size="sm"
              disabled={!config || !ready}
              onClick={() => {
                setEditing(null);
                setFormOpen(true);
              }}
            >
              <Plus className="size-4" aria-hidden />
              {addLabel}
            </Button>
          </div>
        )}
      </div>
      <DataTable
        caption={title}
        columns={allColumns}
        rows={rows}
        rowKey={(row) => row.id}
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage={emptyMessage}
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
      {config && (
        <RecordForm
          open={formOpen}
          title={editing ? `Edit: ${title}` : `${addLabel}: ${title}`}
          fields={config.fields}
          record={editing}
          submitLabel={editing ? "Save" : addLabel}
          onClose={() => setFormOpen(false)}
          extraBody={refs ? () => refs(editing) : undefined}
          onSubmit={async (body) => {
            if (editing) {
              await apiFetch(rowUrl(editing.id), { method: "PATCH", json: body });
            } else {
              await apiFetch(endpoint, { json: body });
            }
            setFormOpen(false);
            changed(editing ? "Saved." : "Added.");
          }}
        >
          {formExtra?.(editing)}
        </RecordForm>
      )}
      <ConfirmDialog
        open={deleting !== null}
        title={`Delete from ${title}`}
        summary={deleteSummary}
        confirmLabel="Delete"
        onCancel={() => setDeleting(null)}
        onConfirm={async () => {
          if (!deleting) return;
          try {
            await apiFetch(rowUrl(deleting.id), { method: "DELETE" });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not delete.");
          }
          setDeleting(null);
          changed("Deleted.");
        }}
      />
    </section>
  );
}

/** Rupees text for an amount stored as paisa (lists). */
export function rupees(row: MasterRow, key = "amount_paisa"): string {
  const paisa = row[key];
  return typeof paisa === "number" ? formatRs(paisa) : "—";
}

export const yesNo = (value: unknown) => (value === true ? "Yes" : value === false ? "No" : "—");
export const nameOf = (value: unknown, key = "name") =>
  value && typeof value === "object" && key in value
    ? String((value as Record<string, unknown>)[key])
    : "—";
