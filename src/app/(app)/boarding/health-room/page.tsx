import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { HealthRoomPage } from "./health-room-page";

export const metadata = { title: "Health Room · SchoolFlow" };
export const dynamic = "force-dynamic";

/**
 * Health Room (T6.5, D-137, SECURITY §5): Owner, Manager and named health room staff only;
 * every read is logged by the database. The Owner names the staff.
 */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <Suspense>
      <HealthRoomPage isOwner={me.roles.includes("owner")} />
    </Suspense>
  );
}
