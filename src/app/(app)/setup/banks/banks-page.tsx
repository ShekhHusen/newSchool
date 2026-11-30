"use client";

import { Badge } from "@/components/ui/badge";
import { MasterTable, nameOf } from "../master-table";

/** Bank accounts (FIELDS §22, FR-17): cash plus any number of banks, each with its own ledger account. */
export function BanksPage({ canEdit }: { canEdit: boolean }) {
  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Bank Accounts</h1>
      <p className="text-sm text-ink-muted">
        Cash in Hand (account 1000) always exists. Each bank added here gets its own ledger account
        under Bank (1100); receipts and payments name cash or one of these banks.
      </p>
      <MasterTable
        screen="bank_accounts"
        endpoint="/api/v1/bank-accounts"
        title="Banks"
        addLabel="Add bank account"
        canEdit={canEdit}
        emptyMessage="No bank account yet."
        columns={[
          { key: "name", header: "Account name", primary: true, cell: (row) => String(row.name) },
          { key: "bank", header: "Bank", cell: (row) => String(row.bank_name) },
          {
            key: "ref",
            header: "Account no.",
            cell: (row) => String(row.account_ref_masked ?? "—"),
          },
          {
            key: "code",
            header: "Ledger",
            lowPriority: true,
            cell: (row) => nameOf(row.accounts, "code"),
          },
          {
            key: "active",
            header: "Status",
            cell: (row) =>
              row.is_active ? <Badge tone="primary">Active</Badge> : <Badge>Off</Badge>,
          },
        ]}
      />
    </div>
  );
}
