/**
 * D-039 / D-162 wording for the dues run: which classes are billed from last year's fees
 * because this year has no fee line for them yet. Pure, so the popup, the result and the
 * banner say the same thing.
 */
export type FallbackClass = { id: string; name: string };

/** Up to `max` names, then "and N more". */
export function classList(classes: readonly FallbackClass[], max = 5): string {
  const names = classes.slice(0, max).map((item) => item.name);
  const rest = classes.length - names.length;
  return rest > 0 ? `${names.join(", ")} and ${rest} more` : names.join(", ");
}

const plural = (count: number) => (count === 1 ? "class" : "classes");

/** Confirmation line; null when no class falls back. */
export function fallbackConfirmLine(
  classes: readonly FallbackClass[],
  fromYear: string | null,
): string | null {
  if (classes.length === 0) return null;
  return `${classes.length} ${plural(classes.length)} will use last year's fees${
    fromYear ? ` (${fromYear})` : ""
  } because this year has no fee lines for them yet: ${classList(classes)}. Run New-Year Setup to set this year's fees.`;
}

/** Result line after the run; null when no class fell back. */
export function fallbackResultLine(
  classes: readonly FallbackClass[],
  fromYear: string | null,
): string | null {
  if (classes.length === 0) return null;
  return `Billed from last year's fees${fromYear ? ` (${fromYear})` : ""}: ${classList(classes, 20)}.`;
}
