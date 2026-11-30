"use client";

import { useEffect, useState } from "react";
import { MoreHorizontal, UserPlus } from "lucide-react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { ImportDialog } from "@/components/import/import-dialog";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { Popover } from "@/components/ui/popover";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { EMPLOYMENT_TYPES } from "@/config/form-fields";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, formatBs } from "@/lib/dates-bs";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import type { EmployeeRow } from "@/modules/employees/schemas";
import { EmployeeForm } from "./employee-form";
import { LoginDialog } from "./login-dialog";
import { StatusDialog } from "./status-dialog";

const TYPE_LABEL = Object.fromEntries(EMPLOYMENT_TYPES.map((type) => [type.value, type.label]));
const showBs = (ad: string | null) => {
  try {
    return ad ? formatBs(adToBs(ad), "D MMM YYYY") : "—";
  } catch {
    return ad ?? "—";
  }
};

/**
 * Employees list (T1.7): server-paged (D-047), search, type filter. `status` fixes the
 * list to active employees (People > Employees) or inactive ones (Inactive lists).
 */
export function EmployeesList({
  canEdit,
  canLinkLogin,
  canEditPrivate,
  status,
}: {
  canEdit: boolean;
  canLinkLogin: boolean;
  /** PAN, bank and SSF/PF in the form (D-081): Owner only among the editors. */
  canEditPrivate: boolean;
  status: "active" | "inactive";
}) {
  const toast = useToast();
  const { config, replace } = useFormConfig("employees");
  const [rows, setRows] = useState<EmployeeRow[]>([]);
  const [total, setTotal] = useState(0);
  const [listStatus, setListStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [q, setQ] = useState("");
  const [search, setSearch] = useState("");
  const [type, setType] = useState("");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [formOpen, setFormOpen] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [statusFor, setStatusFor] = useState<EmployeeRow | null>(null);
  const [loginFor, setLoginFor] = useState<EmployeeRow | null>(null);
  const [deleting, setDeleting] = useState<EmployeeRow | null>(null);
  const [importing, setImporting] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ page: String(page), pageSize: String(pageSize), status });
    if (search) query.set("q", search);
    if (type) query.set("type", type);
    setListStatus("loading");
    apiFetch<{ data: { rows: EmployeeRow[]; total: number } }>(
      `/api/v1/employees?${query.toString()}`,
      {
        signal: controller.signal,
      },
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
  }, [page, pageSize, search, type, status, version, config]);

  const refresh = (message?: string) => {
    setVersion((value) => value + 1);
    if (message) toast.show(message);
  };
  const visible = new Set(
    config?.fields.filter((field) => field.enabled).map((field) => field.key),
  );

  const columns: Column<EmployeeRow>[] = [
    { key: "code", header: "Code", cell: (row) => row.code },
    {
      key: "name",
      header: "Name",
      primary: true,
      cell: (row) => (
        <span>
          <span className="font-medium">{row.full_name}</span>
          <span className="block text-xs text-ink-muted">{row.designation}</span>
        </span>
      ),
    },
    {
      key: "type",
      header: "Type",
      cell: (row) => TYPE_LABEL[row.employment_type] ?? row.employment_type,
    },
    { key: "phone", header: "Phone", lowPriority: true, cell: (row) => row.phone ?? "—" },
    status === "active"
      ? { key: "joined", header: "Joined", lowPriority: true, cell: (row) => showBs(row.joined_on) }
      : {
          key: "left",
          header: "Inactive since",
          cell: (row) => (
            <span>
              {showBs(row.status_date)}
              <span className="block text-xs text-ink-muted">{row.status_reason}</span>
            </span>
          ),
        },
    {
      key: "login",
      header: "Login",
      lowPriority: true,
      cell: (row) =>
        row.login_username ? <Badge tone="primary">{row.login_username}</Badge> : "—",
    },
    ...(canEdit
      ? [
          {
            key: "actions",
            header: "",
            cell: (row: EmployeeRow) => (
              <RowActions
                row={row}
                canLinkLogin={canLinkLogin}
                onEdit={() => {
                  setEditingId(row.id);
                  setFormOpen(true);
                }}
                onStatus={() => setStatusFor(row)}
                onLogin={() => setLoginFor(row)}
                onDelete={() => setDeleting(row)}
              />
            ),
          },
        ]
      : []),
  ];

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">
          {status === "active" ? "Employees" : "Inactive employees"}
        </h1>
        {canEdit && status === "active" && (
          <div className="flex gap-2">
            {config && <ConfigureFields config={config} onSaved={replace} />}
            <Button variant="secondary" onClick={() => setImporting(true)}>
              Import CSV
            </Button>
            <Button
              onClick={() => {
                setEditingId(null);
                setFormOpen(true);
              }}
              disabled={!config}
            >
              <UserPlus className="size-4" aria-hidden />
              New employee
            </Button>
          </div>
        )}
      </div>

      <form
        className="flex flex-wrap items-end gap-3"
        onSubmit={(event) => {
          event.preventDefault();
          setPage(1);
          setSearch(q.trim());
        }}
      >
        <Input
          label="Search"
          placeholder="Name, code, phone or designation"
          value={q}
          onChange={(event) => setQ(event.target.value)}
          className="w-full sm:w-72"
        />
        <Select
          label="Type"
          className="w-40"
          value={type}
          onChange={(event) => {
            setPage(1);
            setType(event.target.value);
          }}
          options={[{ value: "", label: "All" }, ...EMPLOYMENT_TYPES]}
        />
        <Button type="submit" variant="secondary">
          Search
        </Button>
      </form>

      <DataTable
        caption={status === "active" ? "Employees" : "Inactive employees"}
        columns={columns.filter((column) => column.key !== "phone" || visible.has("phone"))}
        rows={rows}
        rowKey={(row) => row.id}
        status={listStatus}
        onRetry={() => refresh()}
        emptyMessage={status === "active" ? "No employees yet." : "No inactive employees."}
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
        <EmployeeForm
          open={formOpen}
          employeeId={editingId}
          config={config}
          canEditPrivate={canEditPrivate}
          onClose={() => setFormOpen(false)}
          onSaved={(message) => {
            setFormOpen(false);
            refresh(message);
          }}
        />
      )}
      <ImportDialog
        kind="employees"
        open={importing}
        onClose={() => setImporting(false)}
        onImported={(message) => {
          setImporting(false);
          refresh(message);
        }}
      />
      <StatusDialog
        employee={statusFor}
        onClose={() => setStatusFor(null)}
        onDone={(message) => {
          setStatusFor(null);
          refresh(message);
        }}
      />
      <LoginDialog
        employee={loginFor}
        onClose={() => setLoginFor(null)}
        onDone={(message) => {
          setLoginFor(null);
          refresh(message);
        }}
      />
      <ConfirmDialog
        open={deleting !== null}
        title="Delete employee"
        summary={
          deleting
            ? `Delete ${deleting.full_name} (${deleting.code})? Only an employee that was never used can be deleted; otherwise deactivate.`
            : ""
        }
        confirmLabel="Delete"
        onCancel={() => setDeleting(null)}
        onConfirm={async () => {
          if (!deleting) return;
          try {
            await apiFetch(`/api/v1/employees/${deleting.id}`, { method: "DELETE" });
          } catch (cause) {
            throw new Error(
              cause instanceof ApiError ? cause.message : "Could not delete. Try again.",
            );
          }
          setDeleting(null);
          refresh("Employee deleted.");
        }}
      />
    </div>
  );
}

function RowActions({
  row,
  canLinkLogin,
  onEdit,
  onStatus,
  onLogin,
  onDelete,
}: {
  row: EmployeeRow;
  canLinkLogin: boolean;
  onEdit: () => void;
  onStatus: () => void;
  onLogin: () => void;
  onDelete: () => void;
}) {
  const [open, setOpen] = useState(false);
  const items = [
    { label: "Edit", run: onEdit },
    { label: row.status === "active" ? "Deactivate" : "Reactivate", run: onStatus },
    ...(canLinkLogin ? [{ label: "Linked login", run: onLogin }] : []),
    ...(row.login_username ? [] : [{ label: "Delete", run: onDelete }]),
  ];
  return (
    <Popover
      open={open}
      onOpenChange={setOpen}
      align="end"
      label={`Actions for ${row.full_name}`}
      anchor={
        <Button
          variant="ghost"
          size="icon"
          aria-label={`Actions for ${row.full_name}`}
          aria-expanded={open}
          onClick={() => setOpen((value) => !value)}
        >
          <MoreHorizontal className="size-4" aria-hidden />
        </Button>
      }
    >
      <ul className="flex min-w-40 flex-col py-1">
        {items.map((item) => (
          <li key={item.label}>
            <button
              type="button"
              className="w-full px-3 py-2 text-left text-sm hover:bg-bg"
              onClick={() => {
                setOpen(false);
                item.run();
              }}
            >
              {item.label}
            </button>
          </li>
        ))}
      </ul>
    </Popover>
  );
}
