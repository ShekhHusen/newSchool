import { Suspense } from "react";
import { StudentLedger } from "./student-ledger";

export const metadata = { title: "Student ledger · SchoolFlow" };

export default function Page() {
  return (
    <Suspense>
      <StudentLedger />
    </Suspense>
  );
}
