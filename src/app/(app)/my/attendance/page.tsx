import { Suspense } from "react";
import { MyAttendancePage } from "./my-attendance-page";

export const metadata = { title: "My Attendance · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Overview > My Attendance (FR-45): the signed-in user's own attendance. */
export default function Page() {
  return (
    <Suspense>
      <MyAttendancePage />
    </Suspense>
  );
}
