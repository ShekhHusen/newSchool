import { History } from "lucide-react";
import AppLink from "@/components/ui/app-link";

/** `new_year_fallback_status()` (D-162): null when nothing runs on last year's set-up. */
export type NewYearFallback = {
  year: string | null;
  from_year: string | null;
  fee_classes: number;
  fee_class_names: string[];
  class_teacher_sections: number;
  /** D-163: class sections shown with last year's routine (0 or missing: none). */
  routine_sections?: number;
} | null;

const count = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`;

/** The parts of the banner text, in order; empty when nothing falls back. */
export function fallbackParts(status: NewYearFallback): string[] {
  if (!status) return [];
  const parts: string[] = [];
  if (status.fee_classes > 0) {
    const names = status.fee_class_names.join(", ");
    const more = status.fee_classes - status.fee_class_names.length;
    parts.push(
      `${count(status.fee_classes, "class is", "classes are")} billed from last year's fees (${names}${
        more > 0 ? ` and ${more} more` : ""
      })`,
    );
  }
  if (status.class_teacher_sections > 0) {
    parts.push(
      `${count(status.class_teacher_sections, "section keeps", "sections keep")} last year's class teacher`,
    );
  }
  const routine = status.routine_sections ?? 0;
  if (routine > 0) {
    parts.push(`the routine of ${count(routine, "class section", "class sections")} is last year's`);
  }
  return parts;
}

/**
 * D-039: until the new-year setup is done, fees, class teachers and the routine continue from the
 * previous year; this says so to the office (Owner, Manager, Accountant) on every page and
 * goes away once this year's fees, class teachers and routine are set. Never blocks work.
 */
export function NewYearFallbackBanner({ status }: { status: NewYearFallback }) {
  const parts = fallbackParts(status);
  if (!status || parts.length === 0) return null;
  return (
    <div
      role="status"
      className="mb-3 flex items-start gap-2 rounded border border-alert bg-alert-soft px-3 py-2 text-sm text-ink"
    >
      <History className="mt-0.5 size-4 shrink-0 text-alert" aria-hidden />
      <p>
        New-Year Setup {status.year ? `for ${status.year} ` : ""}is not done yet: {parts.join("; ")}
        {status.from_year ? ` (from ${status.from_year})` : ""}.{" "}
        <AppLink className="font-medium text-primary underline" href="/generation/new-year">
          Open New-Year Setup
        </AppLink>
      </p>
    </div>
  );
}
