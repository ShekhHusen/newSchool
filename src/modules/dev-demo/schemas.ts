import { z } from "zod";
import { isValidAd } from "@/lib/dates-bs";
import { keysetQuerySchema, offsetQuerySchema } from "@/lib/paging";

const adDate = z.string().refine(isValidAd, "Use a date as YYYY-MM-DD.");

/** Query for GET /api/dev/demo-entries (D-066). Offset by default; keyset with mode=keyset. */
export const demoListQuerySchema = z
  .object({
    from: adDate,
    to: adDate,
    q: z.string().trim().max(50).optional(),
    mode: z.enum(["offset", "keyset"]).default("offset"),
    ...offsetQuerySchema.shape,
    ...keysetQuerySchema.shape,
  })
  .refine((query) => query.from <= query.to, {
    message: "The start date is after the end date.",
    path: ["from"],
  });

export type DemoListQuery = z.infer<typeof demoListQuerySchema>;

export const demoLookupQuerySchema = z.object({ q: z.string().trim().max(50).default("") });

/** Shape returned by the SQL function dev_demo_entries. */
export const demoRpcResultSchema = z.object({
  rows: z.array(
    z.object({
      id: z.number().int(),
      entry_date: z.string(),
      party: z.string(),
      amount_paisa: z.string().regex(/^\d+$/),
    }),
  ),
  total: z.number().int(),
  total_paisa: z.string().regex(/^\d+$/),
});

export type DemoRow = { id: number; entryDate: string; party: string; amountPaisa: string };
