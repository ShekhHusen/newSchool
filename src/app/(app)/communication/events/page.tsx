import { redirect } from "next/navigation";
import { Suspense } from "react";
import { currentMe } from "@/modules/auth/server/current-me";
import { EventsPage } from "./events-page";

export const metadata = { title: "Events and Holidays · SchoolFlow" };
export const dynamic = "force-dynamic";

/**
 * Communication > Events (T5.1): BS month view, Upcoming and List. Holidays feed
 * attendance (FR-80). O/M edit; everyone signed in reads the events meant for them.
 */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  const canEdit = me.roles.some((role) => role === "owner" || role === "manager");
  return (
    <Suspense>
      <EventsPage canEdit={canEdit} />
    </Suspense>
  );
}
