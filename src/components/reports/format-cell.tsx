import { Badge } from "@/components/ui/badge";
import { formatCount, formatRs } from "@/lib/format";
import { showBs } from "@/app/(app)/people/students/student-labels";
import type { CellKind } from "@/modules/reports/registry";

/** Screen and print formatting of one report cell (no arithmetic: values come from the database). */
export function formatCell(kind: CellKind, value: string | number | null, print = false) {
  if (value === null || value === undefined || value === "") return print ? "" : "—";
  switch (kind) {
    case "money":
      return formatRs(Number(value));
    case "count":
      return formatCount(Number(value));
    case "pct":
      return `${String(value)}%`;
    case "date":
      return showBs(String(value));
    case "status":
      if (value === "posted") return "";
      return print ? "REVERSED" : <Badge tone="alert">REVERSED</Badge>;
    default:
      return String(value);
  }
}
