import { z } from "zod";

/*
 * T7.4 (D-142, SECURITY §2): authenticator-app (TOTP) two-factor through Supabase Auth.
 * Owners must enrol; anyone else may. The database refuses the session until it is at
 * aal2 (auth_school_id), so these steps are the only way in. Pure logic over ports so it
 * is unit-tested; the server adapter is server/two-factor.ts.
 */
export type TwoFactorState = "ok" | "enroll" | "verify";
export type FactorInfo = { id: string; type: string; status: "verified" | "unverified" };
export type Enrolment = { factorId: string; qrCode: string; secret: string };

export type TwoFactorPorts = {
  listFactors(): Promise<FactorInfo[]>;
  enroll(): Promise<Enrolment>;
  unenroll(factorId: string): Promise<void>;
  /** "wrong" for a wrong or expired code. */
  verify(factorId: string, code: string): Promise<"ok" | "wrong">;
  /** The account's login lock (shared with the password login), or null. */
  lockedUntil(): Promise<string | null>;
  /** Records the attempt (audit, lockout); returns the new lock, if any. */
  record(success: boolean, enrolled: boolean): Promise<string | null>;
  signOut(): Promise<void>;
};

export type TwoFactorErrorCode = "NOT_NEEDED" | "LOCKED" | "WRONG_CODE" | "NO_FACTOR";

export class TwoFactorError extends Error {
  constructor(
    readonly code: TwoFactorErrorCode,
    message: string,
  ) {
    super(message);
  }
}

export const TWO_FACTOR_MESSAGES: Record<TwoFactorErrorCode, string> = {
  NOT_NEEDED: "Two-factor is already done for this session.",
  LOCKED: "Too many wrong codes. Try again in 15 minutes or ask the Owner.",
  WRONG_CODE: "This code is not correct or has expired. Enter the new code from the app.",
  NO_FACTOR: "Start the setup again: the QR code has expired.",
};

/** Six digits; spaces typed from the app ("123 456") are removed. */
export const codeSchema = z
  .string()
  .transform((value) => value.replace(/\s+/g, ""))
  .pipe(z.string().regex(/^\d{6}$/, "Enter the 6-digit code from the app."));

export const verifyInputSchema = z.object({
  code: codeSchema,
  factorId: z.uuid().optional(),
});

/** A new authenticator for an Owner (or user) who has none: old unfinished ones are removed. */
export async function startEnrolment(ports: TwoFactorPorts, state: TwoFactorState): Promise<Enrolment> {
  if (state !== "enroll") {
    throw new TwoFactorError(
      "NOT_NEEDED",
      state === "verify" ? "An authenticator is already set up. Enter its code." : TWO_FACTOR_MESSAGES.NOT_NEEDED,
    );
  }
  for (const factor of await ports.listFactors()) {
    if (factor.type === "totp" && factor.status === "unverified") await ports.unenroll(factor.id);
  }
  return ports.enroll();
}

/**
 * Checks a code: the user's verified authenticator ("verify"), or the one just set up
 * ("enroll", which also finishes the setup). Wrong codes count towards the lockout; at
 * the lock the session is ended.
 */
export async function verifyCode(
  ports: TwoFactorPorts,
  state: TwoFactorState,
  input: { code: string; factorId?: string | undefined },
): Promise<{ enrolled: boolean }> {
  if (state === "ok") throw new TwoFactorError("NOT_NEEDED", TWO_FACTOR_MESSAGES.NOT_NEEDED);
  if (await ports.lockedUntil()) {
    await ports.signOut();
    throw new TwoFactorError("LOCKED", TWO_FACTOR_MESSAGES.LOCKED);
  }
  const factors = (await ports.listFactors()).filter((factor) => factor.type === "totp");
  const target =
    state === "verify"
      ? factors.find((factor) => factor.status === "verified")
      : factors.find((factor) => factor.status === "unverified" && factor.id === input.factorId);
  if (!target) throw new TwoFactorError("NO_FACTOR", TWO_FACTOR_MESSAGES.NO_FACTOR);

  const enrolled = state === "enroll";
  if ((await ports.verify(target.id, input.code)) === "ok") {
    await ports.record(true, enrolled);
    return { enrolled };
  }
  if (await ports.record(false, enrolled)) {
    await ports.signOut();
    throw new TwoFactorError("LOCKED", TWO_FACTOR_MESSAGES.LOCKED);
  }
  throw new TwoFactorError("WRONG_CODE", TWO_FACTOR_MESSAGES.WRONG_CODE);
}
