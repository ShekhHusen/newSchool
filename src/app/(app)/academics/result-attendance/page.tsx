import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { ResultAttendancePage } from "./result-attendance-page";

export const metadata = { title: "Result Attendance · SchoolFlow" };
export const dynamic = "force-dynamic";

/**
 * Result-card attendance, "Entered" mode (C4, D-121): the class teacher types working and
 * present days for own sections; Owner and Manager for any section.
 */
export default async function ResultAttendanceRoute() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <ResultAttendancePage isOffice={me.roles.includes("owner") || me.roles.includes("manager")} />
  );
}
