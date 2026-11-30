import type { Settings } from "@/config/settings";

export type EntryDateCheck =
  | { ok: true; backdated: boolean }
  | {
      ok: false;
      code: "BACKDATE_BLOCKED" | "TOO_FAR_BACK" | "REASON_REQUIRED" | "FUTURE_DATE";
      message: string;
    };

/**
 * Back-dating rules for every posting (D-040, D-056, ARCHITECTURE §18). Pure: posting
 * tasks (T1.13 onward) call it on the server with the school's settings. Dates are
 * ISO AD strings in Nepal time. Closed days and closed years are checked separately.
 */
export function checkEntryDate(input: {
  entryDate: string;
  today: string;
  /** The entry moves cash or a bank account. */
  cashOrBank: boolean;
  reason?: string | null;
  settings: Pick<
    Settings,
    "block_backdated_cash_bank" | "backdating_requires_reason" | "backdating_max_days"
  >;
}): EntryDateCheck {
  const { entryDate, today, settings } = input;
  if (entryDate > today) {
    return { ok: false, code: "FUTURE_DATE", message: "The date cannot be after today." };
  }
  if (entryDate === today) return { ok: true, backdated: false };

  if (input.cashOrBank && settings.block_backdated_cash_bank) {
    return {
      ok: false,
      code: "BACKDATE_BLOCKED",
      message: "Back-dated cash and bank entries are switched off. Date it today.",
    };
  }
  const daysBack = Math.round((Date.parse(today) - Date.parse(entryDate)) / 86_400_000);
  if (settings.backdating_max_days !== null && daysBack > settings.backdating_max_days) {
    return {
      ok: false,
      code: "TOO_FAR_BACK",
      message: `Entries can be at most ${settings.backdating_max_days} days back.`,
    };
  }
  if (settings.backdating_requires_reason && (input.reason ?? "").trim().length < 3) {
    return { ok: false, code: "REASON_REQUIRED", message: "Give a reason for the earlier date." };
  }
  return { ok: true, backdated: true };
}
