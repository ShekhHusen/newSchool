import { MarksSetupPage } from "./marks-setup-page";

export const metadata = { title: "Marks Setup · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Marks Setup of one exam (T3.2, D-102): Owner and Manager. */
export default async function MarksSetupRoute({ params }: { params: Promise<{ id: string }> }) {
  return <MarksSetupPage examId={(await params).id} />;
}
