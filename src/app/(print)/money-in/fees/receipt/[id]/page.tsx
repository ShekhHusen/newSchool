import { notFound, redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { ReceiptSheet } from "@/components/money/receipt-copy";
import { studentReceiptData, withPrintMark, type StudentReceipt } from "@/components/money/receipt-data";
import { resolveSettings } from "@/config/settings";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { markReceiptPrinted } from "@/modules/money/server/receipt-print";

export const metadata = { title: "Receipt · SchoolFlow" };
export const dynamic = "force-dynamic";

const NOT_RECORDED = "This print could not be recorded. Check the connection and open the receipt again.";

/**
 * A4 student receipt, one or two copies per page (setting receipt_copies_per_page). Each
 * opening is logged (D-147): the first print is the original, later ones say DUPLICATE.
 */
export default async function ReceiptPage({ params }: { params: Promise<{ id: string }> }) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const { id } = await params;
  const client = supabase as unknown as SupabaseClient;
  const [{ data }, settings] = await Promise.all([
    client.rpc("receipt_print", { p_payment: id }),
    supabase.rpc("my_settings", {}),
  ]);
  if (!data) notFound();
  const copies = resolveSettings(
    settings.data as Record<string, unknown> | null,
  ).receipt_copies_per_page;
  const receipt = data as StudentReceipt;
  const mark = await markReceiptPrinted(me.userId, "student", id).catch(() => null);
  if (!mark) return <p>{NOT_RECORDED}</p>;
  return (
    <div>
      <PrintButton />
      <ReceiptSheet data={withPrintMark(studentReceiptData(receipt), mark)} copies={copies} payerLabel="Student copy" />
    </div>
  );
}
