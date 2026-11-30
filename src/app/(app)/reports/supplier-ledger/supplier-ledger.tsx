"use client";

import { useSearchParams } from "next/navigation";
import { PartyLedger } from "@/components/money/party-ledger";

const ledgerEndpoint = (id: string) => `/api/v1/suppliers/${id}/ledger`;

/** What the school owes one supplier, entry by entry (Supplier Payable, party = supplier). */
export function SupplierLedger() {
  const search = useSearchParams();
  const id = search.get("supplier");
  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Supplier ledger</h1>
      <PartyLedger
        label="Supplier"
        lookupEndpoint="/api/v1/suppliers/lookup?all=1"
        ledgerEndpoint={ledgerEndpoint}
        initial={id ? { value: id, label: search.get("name") ?? "Selected supplier" } : null}
        creditNormal
      />
    </div>
  );
}
