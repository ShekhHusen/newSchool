import { Suspense } from "react";
import { SupplierLedger } from "./supplier-ledger";

export const metadata = { title: "Supplier ledger · SchoolFlow" };

/** Supplier ledger (O, M, A): opening, purchases, payments, TDS, reversals. */
export default function Page() {
  return (
    <Suspense>
      <SupplierLedger />
    </Suspense>
  );
}
