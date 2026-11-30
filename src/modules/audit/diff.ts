/** One changed field of an audit entry: before and after as display text. */
export type AuditChange = { field: string; before: string; after: string };

const show = (value: unknown): string => {
  if (value === undefined || value === null) return "—";
  if (typeof value === "string") return value;
  return JSON.stringify(value);
};

/**
 * Before/after of an audit entry as a list of changed fields (T1.5). A create shows
 * every new value, a delete every old one; equal values are left out.
 */
export function auditChanges(before: unknown, after: unknown): AuditChange[] {
  const objectOrEmpty = (value: unknown) =>
    value && typeof value === "object" && !Array.isArray(value)
      ? (value as Record<string, unknown>)
      : {};
  const a = objectOrEmpty(before);
  const b = objectOrEmpty(after);
  const keys = [...new Set([...Object.keys(a), ...Object.keys(b)])].sort();
  const changes = keys
    // A missing value and null mean the same here.
    .filter((key) => JSON.stringify(a[key] ?? null) !== JSON.stringify(b[key] ?? null))
    .map((key) => ({ field: key, before: show(a[key]), after: show(b[key]) }));
  // Non-object payloads (rare) are shown whole.
  if (
    keys.length === 0 &&
    (before != null || after != null) &&
    JSON.stringify(before) !== JSON.stringify(after)
  ) {
    return [{ field: "value", before: show(before), after: show(after) }];
  }
  return changes;
}

export type AuditRow = {
  id: number;
  at: string;
  userId: string | null;
  userName: string;
  action: string;
  table: string;
  recordId: string | null;
  before: unknown;
  after: unknown;
  ip: string | null;
};

/** "school_settings" -> "School settings", "reset_password" -> "Reset password". */
export const humanize = (key: string) =>
  key.replace(/_/g, " ").replace(/^./, (first) => first.toUpperCase());
