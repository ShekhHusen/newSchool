// Speed measuring (owner's perf request 2026-11-29): the Server-Timing header, switched on
// only with PERF_TIMING=1 (default off; production never sets it). Pure helpers, safe in
// the Edge middleware and in Node. The header carries step names and milliseconds only:
// function or table names of the database calls, never their arguments, ids, cookies,
// user data or secrets.

export type TimingEntry = { name: string; dur: number };

/** True only when the environment says PERF_TIMING=1. */
export function perfTimingOn(env: Record<string, string | undefined> = process.env): boolean {
  return env.PERF_TIMING === "1";
}

/** Most entries one header carries (the rest are counted in "more"). */
export const MAX_ENTRIES = 40;

/** A Server-Timing metric name: letters, digits, ".", "_" and "-" only, at most 48. */
export function metricName(label: string): string {
  const clean = label.replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 48);
  return clean.length > 0 ? clean : "step";
}

/** `name;dur=12.3, …` in the order the steps ended; null when there is nothing. */
export function formatServerTiming(entries: readonly TimingEntry[], max = MAX_ENTRIES): string | null {
  if (entries.length === 0) return null;
  const shown = entries.slice(0, max).map((entry) => `${metricName(entry.name)};dur=${round(entry.dur)}`);
  if (entries.length > max) shown.push(`more;desc="${entries.length - max} steps"`);
  return shown.join(", ");
}

const round = (ms: number) => (Number.isFinite(ms) && ms > 0 ? Math.round(ms * 10) / 10 : 0);

/**
 * The step name of a call to the Supabase URL, or null for any other URL. Only the
 * function or table name (PostgREST) or the first path part (Auth) is kept, so no id,
 * filter or token ever reaches the header: `/rest/v1/rpc/get_me?x=1` → `db.get_me`,
 * `/rest/v1/profiles?id=eq.…` → `db.table.profiles`, `/auth/v1/admin/users/<id>` → `auth.admin`.
 */
export function supabaseStep(url: string, supabaseUrl: string): string | null {
  if (!supabaseUrl || !url.startsWith(supabaseUrl)) return null;
  let path: string;
  try {
    path = new URL(url).pathname;
  } catch {
    return null;
  }
  const rpc = /^\/rest\/v1\/rpc\/([A-Za-z0-9_]+)/.exec(path);
  if (rpc) return `db.${rpc[1]}`;
  const table = /^\/rest\/v1\/([A-Za-z0-9_]+)/.exec(path);
  if (table) return `db.table.${table[1]}`;
  const auth = /^\/auth\/v1\/([A-Za-z0-9_.-]+)/.exec(path);
  if (auth) return `auth.${auth[1]}`;
  return "supabase.other";
}

/** Joins the middleware's header (if any) and the server's own steps into one header. */
export function mergeServerTiming(existing: string | null | undefined, own: string | null): string | null {
  const parts = [existing, own].filter((part): part is string => Boolean(part && part.trim()));
  return parts.length > 0 ? parts.join(", ") : null;
}
