import { z } from "zod";

/*
 * T7.7 (D-145): "Report a problem" during go-live support. Anyone signed in reports; the
 * Owner sees every request and moves it on; others see their own.
 */
export const reportSchema = z.object({
  summary: z.string().trim().min(5, "Write what went wrong (at least 5 characters).").max(150),
  details: z.string().trim().max(2000).optional(),
  urgency: z.enum(["blocking", "normal"]).default("normal"),
  // The page the user was on: a path of this site only, without the query (it may hold names).
  page: z
    .string()
    .max(200)
    .regex(/^\/[A-Za-z0-9/_\-[\]]*$/, "A page of this site.")
    .optional(),
});

export const updateSchema = z
  .object({
    status: z.enum(["open", "in_progress", "fixed", "closed"]),
    resolution: z.string().trim().max(1000).optional(),
  })
  .refine((value) => !["fixed", "closed"].includes(value.status) || (value.resolution ?? "").length >= 3, {
    message: "Write what was done.",
    path: ["resolution"],
  });

export const listQuerySchema = z.object({
  status: z.enum(["active", "all", "open", "in_progress", "fixed", "closed"]).default("active"),
  page: z.coerce.number().int().min(1).default(1),
  pageSize: z.coerce.number().int().min(1).max(100).default(25),
});

export type SupportStatus = "open" | "in_progress" | "fixed" | "closed";
export type SupportRequest = {
  id: string;
  requestNo: number;
  page: string | null;
  summary: string;
  details: string | null;
  urgency: "blocking" | "normal";
  status: SupportStatus;
  resolution: string | null;
  createdBy: string | null;
  createdAt: string;
  updatedBy: string | null;
  updatedAt: string;
};
export type SupportList = { owner: boolean; total: number; blocking: number; rows: SupportRequest[] };

export const STATUS_LABEL: Record<SupportStatus, string> = {
  open: "Open",
  in_progress: "In progress",
  fixed: "Fixed",
  closed: "Closed",
};

/** The path only: a query string or hash can carry names or numbers (privacy). */
export const pagePath = (pathname: string) => pathname.split(/[?#]/)[0]!.slice(0, 200);
