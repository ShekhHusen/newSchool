import { notFound } from "next/navigation";
import { Suspense } from "react";
import { isDevelopment } from "@/lib/dev-only";
import { ListDemo } from "./list-demo";

export const metadata = { title: "List demo · SchoolFlow" };

/** 5,000-row demo list for report toolbar and paging; development only (D-066). */
export default function ListDemoPage() {
  if (!isDevelopment()) notFound();
  return (
    <Suspense>
      <ListDemo />
    </Suspense>
  );
}
