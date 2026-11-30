import { z } from "zod";

// Server paging rules (D-047): 25/50/100 rows (default 50), offset for small
// tables, keyset on (date, id) for big ones. Cursors are opaque to the client.

export const PAGE_SIZES = [25, 50, 100] as const;
export const DEFAULT_PAGE_SIZE = 50;
export const MAX_PAGE_SIZE = 100;
export const LOOKUP_LIMIT = 20;

export const offsetQuerySchema = z.object({
  page: z.coerce.number().int().min(1).default(1),
  pageSize: z.coerce
    .number()
    .int()
    .refine((size) => (PAGE_SIZES as readonly number[]).includes(size), "Use 25, 50 or 100.")
    .default(DEFAULT_PAGE_SIZE),
});

export const keysetQuerySchema = z.object({
  cursor: z.string().max(200).optional(),
  limit: z.coerce.number().int().min(1).max(MAX_PAGE_SIZE).default(DEFAULT_PAGE_SIZE),
});

export function pageCount(total: number, pageSize: number): number {
  return Math.max(1, Math.ceil(total / pageSize));
}

export function offsetFor(page: number, pageSize: number): number {
  return (page - 1) * pageSize;
}

export type DateIdCursor = { date: string; id: number };

const cursorSchema = z.object({
  date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  id: z.number().int(),
});

/** Opaque cursor for keyset paging on (date, id). Base64url JSON. */
export function encodeCursor(cursor: DateIdCursor): string {
  return btoa(JSON.stringify(cursor)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/** Returns null for anything that is not a cursor we issued. */
export function decodeCursor(text: string): DateIdCursor | null {
  try {
    const padded = text.replace(/-/g, "+").replace(/_/g, "/");
    const parsed = cursorSchema.safeParse(JSON.parse(atob(padded)));
    return parsed.success ? parsed.data : null;
  } catch {
    return null;
  }
}

export type TimeIdCursor = { at: string; id: number };

const timeCursorSchema = z.object({
  at: z.string().min(10).max(40),
  id: z.number().int(),
});

/** Opaque cursor for keyset paging on (timestamp, id), newest first (audit trail). */
export function encodeTimeCursor(cursor: TimeIdCursor): string {
  return btoa(JSON.stringify(cursor)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export function decodeTimeCursor(text: string): TimeIdCursor | null {
  try {
    const parsed = timeCursorSchema.safeParse(
      JSON.parse(atob(text.replace(/-/g, "+").replace(/_/g, "/"))),
    );
    return parsed.success && !Number.isNaN(Date.parse(parsed.data.at)) ? parsed.data : null;
  } catch {
    return null;
  }
}
