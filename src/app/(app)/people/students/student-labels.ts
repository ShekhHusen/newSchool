import { adToBs, formatBs } from "@/lib/dates-bs";
import { INACTIVE_REASONS } from "@/modules/students/schemas";

export const REASON_LABEL: Record<string, string> = Object.fromEntries(
  INACTIVE_REASONS.map((reason) => [reason.value, reason.label]),
);

export const EVENT_LABEL: Record<string, string> = {
  admitted: "Admitted",
  deactivated: "Made inactive",
  readmitted: "Re-admitted",
};

export const showBs = (ad: string | null | undefined) => {
  try {
    return ad ? formatBs(adToBs(ad), "D MMM YYYY") : "—";
  } catch {
    return ad ?? "—";
  }
};

export const classLabel = (className: string, sectionName: string | null | undefined) =>
  sectionName ? `${className} ${sectionName}` : className;
