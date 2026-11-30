import { Suspense } from "react";
import { Vouchers } from "./vouchers";

export const metadata = { title: "Payments and Expenses · SchoolFlow" };

/** Payment and expense vouchers (O/A, FR-16). */
export default function Page() {
  return (
    <Suspense>
      <Vouchers />
    </Suspense>
  );
}
