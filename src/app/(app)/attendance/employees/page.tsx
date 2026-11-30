import { Suspense } from "react";
import { EmployeeAttendancePage } from "./employee-attendance-page";

export const metadata = { title: "Employee Attendance · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Employee attendance (O, M, A; the menu registry refuses a Teacher, FR-45). */
export default function Page() {
  return (
    <Suspense>
      <EmployeeAttendancePage />
    </Suspense>
  );
}
