"use client";

import { useState } from "react";
import Link from "@/components/ui/app-link";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { MasterTable, type MasterRow } from "../../setup/master-table";

const statementHref = (row: MasterRow) =>
  `/reports/founder-statement?founder=${row.id}&name=${encodeURIComponent(String(row.name))}`;

/**
 * Founders with capital in, withdrawals and what the school holds for each (from the
 * ledger). A founder with entries is archived, never deleted; an unused one can be.
 */
export function FoundersPage({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const [showArchived, setShowArchived] = useState(false);
  const [archiving, setArchiving] = useState<{ row: MasterRow; reload: () => void } | null>(null);

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Founders</h1>
        <div className="flex flex-wrap items-center gap-3">
          <Link className="text-sm text-primary underline" href="/money-out/founders">
            Capital in and withdrawals
          </Link>
          <label className="flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={showArchived}
              onChange={(event) => setShowArchived(event.target.checked)}
            />
            Show archived
          </label>
        </div>
      </div>
      {!canEdit && (
        <p className="text-sm text-ink-muted">View only. The Owner adds and edits founders.</p>
      )}
      <MasterTable
        screen="founders"
        endpoint="/api/v1/founders"
        title="Founders"
        addLabel="Add founder"
        canEdit={canEdit}
        canDelete
        deleteSummary="This founder has no entries, so it is removed from the list."
        filters={showArchived ? { archived: "1" } : {}}
        emptyMessage="No founder yet."
        rowActions={(row, reload) => (
          <>
            <Link className="px-2 text-sm text-primary underline" href={statementHref(row)}>
              Statement
            </Link>
            {canEdit && (
              <Button size="sm" variant="ghost" onClick={() => setArchiving({ row, reload })}>
                {row.is_active ? "Archive" : "Restore"}
              </Button>
            )}
          </>
        )}
        columns={[
          { key: "name", header: "Founder", primary: true, cell: (row) => String(row.name) },
          { key: "phone", header: "Phone", cell: (row) => String(row.phone ?? "—") },
          {
            key: "share",
            header: "Share",
            lowPriority: true,
            cell: (row) => (row.share_percent == null ? "—" : `${String(row.share_percent)}%`),
          },
          {
            key: "in",
            header: "Capital in",
            numeric: true,
            lowPriority: true,
            cell: (row) => formatRs(Number(row.capital_in_paisa ?? 0)),
          },
          {
            key: "out",
            header: "Withdrawn",
            numeric: true,
            lowPriority: true,
            cell: (row) => formatRs(Number(row.withdrawn_paisa ?? 0)),
          },
          {
            key: "balance",
            header: "Balance",
            numeric: true,
            cell: (row) => formatRs(Number(row.balance_paisa ?? 0)),
          },
          {
            key: "status",
            header: "Status",
            cell: (row) =>
              row.is_active ? <Badge tone="primary">Active</Badge> : <Badge>Archived</Badge>,
          },
        ]}
      />
      <ConfirmDialog
        open={archiving !== null}
        title={archiving?.row.is_active ? "Archive founder" : "Restore founder"}
        summary={
          archiving?.row.is_active
            ? "Archived founders keep their entries and statement but get no new capital in or withdrawal."
            : "The founder can get new entries again."
        }
        confirmLabel={archiving?.row.is_active ? "Archive" : "Restore"}
        onCancel={() => setArchiving(null)}
        onConfirm={async () => {
          if (!archiving) return;
          try {
            await apiFetch(`/api/v1/founders/${archiving.row.id}/archive`, {
              json: { active: !archiving.row.is_active },
            });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          archiving.reload();
          setArchiving(null);
          toast.show("Saved.");
        }}
      />
    </div>
  );
}
