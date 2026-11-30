import Link from "@/components/ui/app-link";
import { ShieldAlert } from "lucide-react";

/** SECURITY §2 / FR-9a: the school should keep at least two active Owners. */
export function OwnerWarning({
  activeOwners,
  showLink,
}: {
  activeOwners: number;
  showLink: boolean;
}) {
  if (activeOwners >= 2) return null;
  return (
    <div
      role="alert"
      className="flex items-start gap-2 rounded border border-alert bg-alert-soft px-3 py-2 text-sm text-ink"
    >
      <ShieldAlert className="mt-0.5 size-4 shrink-0 text-alert" aria-hidden />
      <p>
        Only {activeOwners} active Owner. Add a second Owner so someone can still sign in and reset
        two-factor if one Owner is locked out.{" "}
        {showLink && (
          <Link href="/admin/account-access" className="text-primary hover:underline">
            Open Account Access
          </Link>
        )}
      </p>
    </div>
  );
}
