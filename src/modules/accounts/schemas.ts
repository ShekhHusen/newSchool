import { z } from "zod";
import { ROLES } from "@/lib/roles";
import { USERNAME_PATTERN } from "@/modules/auth/identifier";
import type { LockPlace } from "./lock-places";

const optionalText = (max: number) =>
  z
    .string()
    .trim()
    .max(max)
    .transform((value) => (value === "" ? null : value))
    .nullable()
    .optional()
    .transform((value) => value ?? null);

const rolesSchema = z
  .array(z.enum(ROLES))
  .min(1, "Choose at least one role.")
  .transform((roles) => [...new Set(roles)]);

const accountFields = {
  fullName: z.string().trim().min(1, "Enter the full name.").max(200),
  email: optionalText(320).refine((value) => value === null || z.email().safeParse(value).success, {
    message: "Enter a valid email.",
  }),
  phone: optionalText(20).refine((value) => value === null || /^[0-9+\-\s()]{6,20}$/.test(value), {
    message: "Use digits, spaces, + or -.",
  }),
  roles: rolesSchema,
};

/** An Owner needs a real email (FR-8, FR-9a: reset by email and two-factor recovery). */
const ownerNeedsEmail = (value: { roles: string[]; email: string | null }) =>
  !value.roles.includes("owner") || value.email !== null;
const ownerEmailIssue = { path: ["email"], message: "An Owner needs a real email." };

export const createAccountSchema = z
  .object({
    username: z
      .string()
      .trim()
      .toLowerCase()
      .regex(
        USERNAME_PATTERN,
        "2-50 letters, digits, dot, dash or underscore; start with a letter or digit.",
      ),
    ...accountFields,
  })
  .refine(ownerNeedsEmail, ownerEmailIssue);

export const updateAccountSchema = z.object(accountFields).refine(ownerNeedsEmail, ownerEmailIssue);

export type CreateAccountInput = z.infer<typeof createAccountSchema>;
export type UpdateAccountInput = z.infer<typeof updateAccountSchema>;

/** Row of GET /users (from list_accounts). */
export type AccountRow = {
  userId: string;
  username: string;
  fullName: string;
  email: string | null;
  phone: string | null;
  status: "active" | "inactive";
  mustChangePassword: boolean;
  roles: ("owner" | "manager" | "accountant" | "teacher")[];
  lockedUntil: string | null;
  /** D-153: every active lock of the user, without the full IP. */
  lockPlaces: LockPlace[];
  lastSignInAt: string | null;
  createdAt: string;
};

export type AccountList = { rows: AccountRow[]; total: number; activeOwners: number };

/** SECURITY §2: warn when the school has fewer than two active Owners. */
export const needsSecondOwner = (activeOwners: number) => activeOwners < 2;
