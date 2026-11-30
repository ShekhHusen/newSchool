import { notFound } from "next/navigation";
import { isDevelopment } from "@/lib/dev-only";
import { ResilienceDemo } from "./resilience-demo";

export const metadata = { title: "Resilience demo · SchoolFlow" };

/** Draft, retry and idempotency checks against /api/dev/echo; development only (D-066). */
export default function ResiliencePage() {
  if (!isDevelopment()) notFound();
  return <ResilienceDemo />;
}
