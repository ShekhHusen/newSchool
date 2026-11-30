import { Suspense } from "react";
import { AuditTrail } from "./audit-trail";

export const metadata = { title: "Audit Trail · SchoolFlow" };

/** Audit trail (SECURITY §7): Owner only; the middleware shows 403 to others. */
export default function AuditPage() {
  return (
    <Suspense>
      <AuditTrail />
    </Suspense>
  );
}
