import { Suspense } from "react";
import { JournalReceipts } from "./journal-receipts";

export const metadata = { title: "Journal Receipts · SchoolFlow" };

/** Journal receipts (O/A): money from anyone who is not a student (FR-15). */
export default function Page() {
  return (
    <Suspense>
      <JournalReceipts />
    </Suspense>
  );
}
