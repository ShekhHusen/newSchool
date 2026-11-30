import { redirect } from "next/navigation";
import { PrintButton } from "@/components/money/print-button";
import { PrinterTestSheet } from "@/components/print/printer-test-sheet";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";

export const metadata = { title: "Printer test sheet · SchoolFlow" };
export const dynamic = "force-dynamic";

/** T7.5 (D-143): printer calibration sheet (rulers, text, lines, dialog settings). */
export default async function PrinterTestSheetPage() {
  const me = await fetchMe(await createServerSupabase());
  if (!me) redirect("/login");
  return (
    <div>
      <PrintButton />
      <PrinterTestSheet schoolName={me.school.name} />
    </div>
  );
}
