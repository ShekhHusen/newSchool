import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../role";
import { AttendanceTypesPage } from "./attendance-types-page";

export const metadata = { title: "Attendance Types · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Setup > Attendance Types (O, A; the menu registry guards the path; PRD §4 and FR-41). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <AttendanceTypesPage canEdit={canEditMoney(me)} />;
}
