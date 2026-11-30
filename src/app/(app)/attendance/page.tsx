import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { StudentAttendancePage } from "./student-attendance-page";

export const metadata = { title: "Attendance · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Academics > Attendance: students by section and day (O/M mark, A views, T own class). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  const office = me.roles.some(
    (role) => role === "owner" || role === "manager" || role === "accountant",
  );
  return <StudentAttendancePage showEmployeeLink={office} />;
}
