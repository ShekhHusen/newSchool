"use client";

import { useSearchParams } from "next/navigation";
import { PartyLedger } from "@/components/money/party-ledger";

const ledgerEndpoint = (id: string) => `/api/v1/employees/${id}/ledger`;

/**
 * One employee's Employee Advances and Salary Payable lines with the running balance.
 * Debit − credit: a positive balance is what the employee owes, negative what the school owes.
 */
export function EmployeeLedger() {
  const search = useSearchParams();
  const id = search.get("employee");
  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Employee ledger</h1>
      <p className="text-sm text-ink-muted">Positive balance: the employee owes (advance). Negative: salary the school owes.</p>
      <PartyLedger
        label="Employee"
        lookupEndpoint="/api/v1/salary/employees"
        ledgerEndpoint={ledgerEndpoint}
        initial={id ? { value: id, label: search.get("name") ?? "Selected employee" } : null}
      />
    </div>
  );
}
