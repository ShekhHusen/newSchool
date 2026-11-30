import { BS_MONTHS_EN } from "@/lib/dates-bs";
import type { MessStay } from "@/modules/mess/schemas";
import type { StayRow } from "./schemas";

/**
 * D-149 (B5): the read-only "Hostel and mess" lines on a student's form and detail view
 * (office roles only). Pure, unit-tested; nothing here writes.
 */
export function currentStay(history: readonly StayRow[] | undefined): string | null {
  const stay = history?.find((row) => row.status === "active");
  if (!stay) return null;
  return `${stay.hostel_name} · Room ${stay.room_no} · Bed ${stay.bed_no}`;
}

export function currentMess(history: readonly MessStay[] | undefined): string | null {
  const plan = history?.find((row) => row.status === "active");
  if (!plan) return null;
  return `${plan.plan_name} (from ${BS_MONTHS_EN[plan.start_bs_month - 1]} ${plan.start_bs_year})`;
}
