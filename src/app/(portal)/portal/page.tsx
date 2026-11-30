import { Suspense } from "react";
import { PortalLogin } from "./portal-login";

export const metadata = { title: "Parent Portal · SchoolFlow" };
export const dynamic = "force-dynamic";

/** /portal?school=<code>: sign in with the registered mobile number and an SMS code. */
export default function Page() {
  return (
    <Suspense>
      <PortalLogin />
    </Suspense>
  );
}
