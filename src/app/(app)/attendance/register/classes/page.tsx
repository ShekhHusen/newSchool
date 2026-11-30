import { Suspense } from "react";
import { ClassesPage } from "./classes-page";

export const metadata = { title: "Class-wise Attendance · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Class-wise attendance report (FR-43, PRD §8); opens on Today (D-046). */
export default function Page() {
  return (
    <Suspense>
      <ClassesPage />
    </Suspense>
  );
}
