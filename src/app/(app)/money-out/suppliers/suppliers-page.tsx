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

/**
 * Suppliers with what the school owes each (from the ledger). A supplier that has
 * entries is archived, never deleted (FR-34); an unused one can be deleted.
 */
export function SuppliersPage({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const [showArchived, setShowArchived] = useState(false);
  const [archiving, setArchiving] = useState<{ row: MasterRow; reload: () => void } | null>(null);

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Suppliers</h1>
        <label className="flex items-center gap-2 text-sm">
          <input
            type="checkbox"
            checked={showArchived}
            onChange={(event) => setShowArchived(event.target.checked)}
          />
          Show archived
        </label>
      </div>
      <MasterTable
        screen="suppliers"
        endpoint="/api/v1/suppliers"
        title="Suppliers"
        addLabel="Add supplier"
        canEdit={canEdit}
        canDelete
        deleteSummary="This supplier has no entries, so it is removed from the list."
        filters={showArchived ? { archived: "1" } : {}}
        emptyMessage="No supplier yet."
        rowActions={(row, reload) => (
          <>
            <Link
              className="px-2 text-sm text-primary underline"
              href={`/reports/supplier-ledger?supplier=${row.id}&name=${encodeURIComponent(String(row.name))}`}
            >
              Ledger
            </Link>
            {canEdit && (
              <Button size="sm" variant="ghost" onClick={() => setArchiving({ row, reload })}>
                {row.is_active ? "Archive" : "Restore"}
              </Button>
            )}
          </>
        )}
        columns={[
          { key: "name", header: "Supplier", primary: true, cell: (row) => String(row.name) },
          { key: "phone", header: "Phone", cell: (row) => String(row.phone ?? "—") },
          {
            key: "pan",
            header: "PAN / VAT",
            lowPriority: true,
            cell: (row) => String(row.pan_vat_no ?? "—"),
          },
          {
            key: "balance",
            header: "Payable",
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
        title={archiving?.row.is_active ? "Archive supplier" : "Restore supplier"}
        summary={
          archiving?.row.is_active
            ? "Archived suppliers keep their entries and ledger but cannot get new purchases."
            : "The supplier can get new purchases again."
        }
        confirmLabel={archiving?.row.is_active ? "Archive" : "Restore"}
        onCancel={() => setArchiving(null)}
        onConfirm={async () => {
          if (!archiving) return;
          try {
            await apiFetch(`/api/v1/suppliers/${archiving.row.id}/archive`, {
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
