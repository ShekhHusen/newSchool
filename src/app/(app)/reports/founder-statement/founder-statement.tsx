"use client";

import { useState } from "react";
import { useSearchParams } from "next/navigation";
import { PartyLedger } from "@/components/money/party-ledger";
import type { AsyncOption } from "@/components/ui/async-select";
import { useListParams } from "@/components/ui/use-list-params";

const ledgerEndpoint = (id: string) => `/api/v1/founders/${id}/statement`;

/**
 * One founder's capital in and withdrawals (Founder Capital and Drawings, party =
 * founder) with opening, running and closing balance; CSV and A4 print of the same range.
 */
export function FounderStatement() {
  const search = useSearchParams();
  const { params } = useListParams();
  const id = search.get("founder");
  const [founder, setFounder] = useState<AsyncOption | null>(
    id ? { value: id, label: search.get("name") ?? "Selected founder" } : null,
  );
  const range = new URLSearchParams({ from: params.from, to: params.to }).toString();

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Founder statement</h1>
        {founder && (
          <div className="flex gap-3 text-sm">
            <a
              className="text-primary underline"
              href={`/api/v1/founders/${founder.value}/statement?${range}&format=csv`}
            >
              Export CSV
            </a>
            <a
              className="text-primary underline"
              href={`/reports/founder-statement/print?founder=${founder.value}&${range}`}
              target="_blank"
              rel="noreferrer"
            >
              Print A4
            </a>
          </div>
        )}
      </div>
      <PartyLedger
        label="Founder"
        lookupEndpoint="/api/v1/founders/lookup?all=1"
        ledgerEndpoint={ledgerEndpoint}
        initial={founder}
        creditNormal
        balanceLabel="Balance"
        debitLabel="Withdrawal"
        creditLabel="Capital in"
        onPartyChange={setFounder}
      />
    </div>
  );
}
