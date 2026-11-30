"use client";

import { useEffect, useState } from "react";
import { MoreHorizontal, UserPlus } from "lucide-react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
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
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import { ROLE_LABELS } from "@/modules/accounts/account-service";
import { lockPlacesText, lockedFromText } from "@/modules/accounts/lock-places";
import type { AccountList, AccountRow } from "@/modules/accounts/schemas";
import { AccountForm } from "./account-form";
import { OwnerWarning } from "@/components/shell/owner-warning";
import { TemporaryPasswordDialog } from "./temporary-password-dialog";

type Action = "deactivate" | "reactivate" | "reset-password" | "unlock" | "reset-mfa";

const ACTION_TEXT: Record<
  Action,
  {
    title: string;
    confirm: string;
    tone: "primary" | "danger";
    summary: (row: AccountRow) => string;
  }
> = {
  deactivate: {
    title: "Deactivate user",
    confirm: "Deactivate",
    tone: "danger",
    summary: (row) =>
      `${row.fullName} (${row.username}) will be signed out and cannot sign in until reactivated. Their records stay.`,
  },
  reactivate: {
    title: "Reactivate user",
    confirm: "Reactivate",
    tone: "primary",
    summary: (row) =>
      `${row.fullName} (${row.username}) can sign in again with their current password.`,
  },
  "reset-password": {
    title: "Reset password",
    confirm: "Reset password",
    tone: "danger",
    summary: (row) =>
      `A new temporary password is made for ${row.fullName} (${row.username}). The old password stops working. They must change it at the next login.`,
  },
  unlock: {
    title: "Unlock login",
    confirm: "Unlock",
    tone: "primary",
    summary: (row) =>
      `${row.fullName} (${row.username}) can try to sign in again now, from every place.`,
  },
  "reset-mfa": {
    title: "Reset two-factor",
    confirm: "Reset two-factor",
    tone: "danger",
    summary: (row) =>
      `${row.fullName}'s authenticator setup is removed. An Owner must set it up again at the next login; others may.`,
  },
};

const formatTime = (iso: string | null) =>
  iso
    ? new Intl.DateTimeFormat("en-GB", {
        dateStyle: "medium",
        timeStyle: "short",
        timeZone: "Asia/Kathmandu",
      }).format(new Date(iso))
    : "Never";

/** Account Access (T1.3): the school's logins, Owner only. */
export function AccountAccess({ currentUserId }: { currentUserId: string }) {
  const toast = useToast();
  const { config, replace } = useFormConfig("users");
  const [list, setList] = useState<AccountList | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [q, setQ] = useState("");
  const [search, setSearch] = useState("");
  const [statusFilter, setStatusFilter] = useState("");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [formOpen, setFormOpen] = useState(false);
  const [editing, setEditing] = useState<AccountRow | null>(null);
  const [pending, setPending] = useState<{ action: Action; row: AccountRow } | null>(null);
  const [password, setPassword] = useState<{ username: string; password: string } | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ page: String(page), pageSize: String(pageSize) });
    if (search) query.set("q", search);
    if (statusFilter) query.set("status", statusFilter);
    setStatus("loading");
    apiFetch<{ data: AccountList }>(`/api/v1/users?${query.toString()}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setList(body.data);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [page, pageSize, search, statusFilter, version]);

  const phoneField = config?.fields.find((field) => field.key === "phone" && field.enabled) ?? null;
  const refresh = () => setVersion((value) => value + 1);

  async function runAction(action: Action, row: AccountRow) {
    try {
      const body = await apiFetch<{
        data: { temporaryPassword?: string; unlocked?: boolean; removedFactors?: number };
      }>(`/api/v1/users/${row.userId}/${action}`, { method: "POST" });
      setPending(null);
      refresh();
      if (body.data.temporaryPassword) {
        setPassword({ username: row.username, password: body.data.temporaryPassword });
      } else if (action === "unlock" && body.data.unlocked === false) {
        toast.show("This login was not locked.");
      } else {
        toast.show(`${ACTION_TEXT[action].confirm} done for ${row.username}.`);
      }
    } catch (cause) {
      throw new Error(
        cause instanceof ApiError ? cause.message : "Could not complete this. Try again.",
      );
    }
  }

  const columns: Column<AccountRow>[] = [
    {
      key: "name",
      header: "Name",
      primary: true,
      cell: (row) => (
        <span>
          <span className="font-medium">{row.fullName}</span>
          <span className="block text-xs text-ink-muted">{row.username}</span>
        </span>
      ),
    },
    {
      key: "roles",
      header: "Roles",
      cell: (row) => row.roles.map((role) => ROLE_LABELS[role].split(" ")[0]).join(", "),
    },
    { key: "email", header: "Email", lowPriority: true, cell: (row) => row.email ?? "—" },
    ...(phoneField
      ? [
          {
            key: "phone",
            header: "Phone",
            lowPriority: true,
            cell: (row: AccountRow) => row.phone ?? "—",
          },
        ]
      : []),
    {
      key: "status",
      header: "Status",
      cell: (row) => (
        <span className="flex flex-wrap gap-1">
          {row.status === "inactive" ? (
            <Badge tone="alert">Inactive</Badge>
          ) : (
            <Badge tone="primary">Active</Badge>
          )}
          {row.lockedUntil && <Badge tone="alert">Locked</Badge>}
          {row.mustChangePassword && <Badge>Must change password</Badge>}
          {row.lockedUntil && (row.lockPlaces?.length ?? 0) > 0 && (
            <span className="block w-full text-xs text-ink-muted">
              {lockedFromText(row.lockPlaces)}: {lockPlacesText(row.lockPlaces)}
            </span>
          )}
        </span>
      ),
    },
    {
      key: "last",
      header: "Last login",
      lowPriority: true,
      cell: (row) => formatTime(row.lastSignInAt),
    },
    {
      key: "actions",
      header: "",
      cell: (row) => (
        <RowActions
          row={row}
          isSelf={row.userId === currentUserId}
          onEdit={() => {
            setEditing(row);
            setFormOpen(true);
          }}
          onAction={(action) => setPending({ action, row })}
        />
      ),
    },
  ];

  const text = pending ? ACTION_TEXT[pending.action] : null;
  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Account Access</h1>
        <div className="flex gap-2">
          {config && <ConfigureFields config={config} onSaved={replace} />}
          <Button
            onClick={() => {
              setEditing(null);
              setFormOpen(true);
            }}
          >
            <UserPlus className="size-4" aria-hidden />
            New user
          </Button>
        </div>
      </div>

      {list && <OwnerWarning activeOwners={list.activeOwners} showLink={false} />}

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
          placeholder="Name, username or email"
          value={q}
          onChange={(event) => setQ(event.target.value)}
          className="w-full sm:w-72"
        />
        <Select
          label="Status"
          value={statusFilter}
          onChange={(event) => {
            setPage(1);
            setStatusFilter(event.target.value);
          }}
          options={[
            { value: "", label: "All" },
            { value: "active", label: "Active" },
            { value: "inactive", label: "Inactive" },
          ]}
          className="w-36"
        />
        <Button type="submit" variant="secondary">
          Search
        </Button>
      </form>

      <DataTable
        caption="Users"
        columns={columns}
        rows={list?.rows ?? []}
        rowKey={(row) => row.userId}
        status={status}
        onRetry={refresh}
        emptyMessage="No users match."
        footer={
          <Pager
            mode="offset"
            total={list?.total ?? 0}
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

      <AccountForm
        open={formOpen}
        account={editing}
        phoneField={phoneField}
        onClose={() => setFormOpen(false)}
        onCreated={(username, temporaryPassword) => {
          setFormOpen(false);
          refresh();
          setPassword({ username, password: temporaryPassword });
        }}
        onSaved={() => {
          setFormOpen(false);
          refresh();
          toast.show("Saved.");
        }}
      />

      <ConfirmDialog
        open={pending !== null}
        title={text?.title ?? ""}
        summary={pending && text ? text.summary(pending.row) : ""}
        confirmLabel={text?.confirm ?? ""}
        tone={text?.tone ?? "danger"}
        onConfirm={() => (pending ? runAction(pending.action, pending.row) : undefined)}
        onCancel={() => setPending(null)}
      />

      <TemporaryPasswordDialog value={password} onClose={() => setPassword(null)} />
    </div>
  );
}

function RowActions({
  row,
  isSelf,
  onEdit,
  onAction,
}: {
  row: AccountRow;
  isSelf: boolean;
  onEdit: () => void;
  onAction: (action: Action) => void;
}) {
  const [open, setOpen] = useState(false);
  const items: { label: string; run: () => void }[] = [{ label: "Edit", run: onEdit }];
  if (!isSelf) items.push({ label: "Reset password", run: () => onAction("reset-password") });
  if (row.lockedUntil) items.push({ label: "Unlock", run: () => onAction("unlock") });
  if (!isSelf) items.push({ label: "Reset two-factor", run: () => onAction("reset-mfa") });
  if (!isSelf) {
    items.push(
      row.status === "active"
        ? { label: "Deactivate", run: () => onAction("deactivate") }
        : { label: "Reactivate", run: () => onAction("reactivate") },
    );
  }
  return (
    <Popover
      open={open}
      onOpenChange={setOpen}
      align="end"
      label={`Actions for ${row.username}`}
      anchor={
        <Button
          variant="ghost"
          size="icon"
          aria-label={`Actions for ${row.username}`}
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
