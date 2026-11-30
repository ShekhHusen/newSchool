import Link from "@/components/ui/app-link";
import { ShieldAlert } from "lucide-react";

/**
 * 403: shown in place of a page the user's roles cannot open (the middleware rewrites
 * to here and keeps the address in the bar).
 */
export default function ForbiddenPage() {
  return (
    <div className="flex max-w-md flex-col gap-3 rounded border border-line bg-surface p-5">
      <div className="flex items-center gap-2">
        <ShieldAlert className="size-5 text-alert" aria-hidden />
        <h1 className="text-lg font-semibold text-ink">403 · No access</h1>
      </div>
      <p className="text-sm text-ink-muted">
        Your account does not have permission for this page. Ask the Owner if you need it.
      </p>
      <Link href="/" className="self-start text-sm text-primary hover:underline">
        Go to Dashboard
      </Link>
    </div>
  );
}
