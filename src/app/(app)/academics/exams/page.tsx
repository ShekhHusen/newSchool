import { ExamsPage } from "./exams-page";

export const metadata = { title: "Exams and Tests · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Exams and Tests (T3.2): Owner and Manager; others get 403 from the module guard. */
export default function ExamsRoute() {
  return <ExamsPage />;
}
