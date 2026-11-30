"use client";

import { useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Select } from "@/components/ui/select";
import { HEAD_KINDS, PAYMENT_METHODS } from "@/config/form-fields";
import { MasterTable, nameOf } from "../master-table";

const METHOD = Object.fromEntries(PAYMENT_METHODS.map((item) => [item.value, item.label]));

/** Income and expense heads (FIELDS §21) for journal receipts and vouchers. */
export function HeadsPage({ canEdit }: { canEdit: boolean }) {
  const [kind, setKind] = useState("");
  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Income and Expense Heads</h1>
      <Select
        label="Kind"
        className="w-40"
        value={kind}
        onChange={(event) => setKind(event.target.value)}
        options={[{ value: "", label: "All" }, ...HEAD_KINDS]}
      />
      <MasterTable
        screen="income_expense_heads"
        endpoint="/api/v1/income-expense-heads"
        title="Heads"
        addLabel="Add head"
        canEdit={canEdit}
        filters={kind ? { kind } : {}}
        emptyMessage="No head yet."
        columns={[
          { key: "name", header: "Head", primary: true, cell: (row) => String(row.name) },
          {
            key: "kind",
            header: "Kind",
            cell: (row) => (row.kind === "income" ? "Income" : "Expense"),
          },
          {
            key: "group",
            header: "Group",
            lowPriority: true,
            cell: (row) => String(row.head_group ?? "—"),
          },
          {
            key: "method",
            header: "Default method",
            lowPriority: true,
            cell: (row) => METHOD[String(row.default_payment_method)] ?? "—",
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
