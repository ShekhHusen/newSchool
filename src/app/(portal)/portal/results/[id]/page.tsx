import { Suspense } from "react";
import { PortalMarksheet } from "./portal-marksheet";

export const metadata = { title: "Marksheet · Parent Portal" };
export const dynamic = "force-dynamic";

/** One own child's published marksheet / report card, A4 print (GRADING §5). */
export default function Page() {
  return (
    <Suspense>
      <PortalMarksheet />
    </Suspense>
  );
}
