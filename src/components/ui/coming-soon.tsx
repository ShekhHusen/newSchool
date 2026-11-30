import Link from "@/components/ui/app-link";
import { ArrowLeft, Hourglass } from "lucide-react";

/** Page for modules marked "Updated soon" in the module registry (D-011). */
export function ComingSoon({
  moduleName,
  backHref = "/",
}: {
  moduleName: string;
  backHref?: string;
}) {
  return (
    <div className="mx-auto flex max-w-md flex-col items-center gap-3 px-4 py-12 text-center">
      <Hourglass className="size-8 text-primary" aria-hidden />
      <h1 className="text-xl font-semibold text-ink">{moduleName}</h1>
      <p className="text-base text-ink-muted">Updated soon. This module is not available yet.</p>
      <Link
        href={backHref}
        className="inline-flex h-tap items-center gap-1 text-primary hover:underline sm:h-row"
      >
        <ArrowLeft className="size-4" aria-hidden />
        Back
      </Link>
    </div>
  );
}
