import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { ReceiptPrintMark } from "@/components/money/receipt-data";

// receipt_print_mark is not in the generated types yet (`pnpm db:types` on the owner's PC).
const admin = () => createAdminSupabase() as unknown as SupabaseClient;

/**
 * D-147 (A2): records one print of a receipt (the print page opened) and says which print it
 * is. Service role with the signed-in user as the actor; the database checks that the actor
 * is the Owner, Manager or Accountant of the receipt's school, logs it (insert-only) and
 * audits it. Throws when the print could not be recorded, so no copy leaves unlogged.
 */
export async function markReceiptPrinted(
  actor: string,
  kind: "student" | "journal",
  receiptId: string,
): Promise<ReceiptPrintMark> {
  const { data, error } = await admin().rpc("receipt_print_mark", {
    p_actor: actor,
    p_kind: kind,
    p_id: receiptId,
  });
  if (error || !data) throw new Error(`receipt print not recorded: ${error?.message ?? "no answer"}`);
  return data as ReceiptPrintMark;
}
