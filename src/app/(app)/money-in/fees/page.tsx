import { Suspense } from "react";
import { FeeCollection } from "./fee-collection";

export const metadata = { title: "Fee Collection · SchoolFlow" };

/** Fee collection (PRD §4: Owner and Accountant; the middleware shows 403 to others). */
export default function Page() {
  return (
    <Suspense>
      <FeeCollection />
    </Suspense>
  );
}
