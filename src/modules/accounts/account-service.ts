import type { Role } from "@/lib/roles";
import { placeholderEmail } from "@/modules/auth/identifier";
import type { CreateAccountInput, UpdateAccountInput } from "./schemas";
import { generateTemporaryPassword } from "./temp-password";

/** A rule broken in the database or the login service, in words for the Owner. */
export class AccountError extends Error {
  constructor(
    readonly kind: "forbidden" | "not_found" | "conflict" | "invalid" | "auth_service",
    message: string,
  ) {
    super(message);
    this.name = "AccountError";
  }
}

export type Actor = { userId: string; schoolId: string; ip: string };

/** Supabase Auth admin calls (service role) and the account database functions. */
export type AccountDeps = {
  auth: {
    createUser(input: {
      email: string;
      password: string;
      username: string;
      displayName: string;
    }): Promise<string>;
    deleteUser(userId: string): Promise<void>;
    setPassword(userId: string, password: string): Promise<void>;
    setEmail(userId: string, email: string): Promise<void>;
    setBanned(userId: string, banned: boolean): Promise<void>;
    removeTwoFactor(userId: string): Promise<number>;
  };
  db: {
    create(actor: Actor, userId: string, input: CreateAccountInput): Promise<void>;
    update(actor: Actor, userId: string, input: UpdateAccountInput): Promise<void>;
    current(
      actor: Actor,
      userId: string,
    ): Promise<{ username: string; email: string | null; phone: string | null } | null>;
    setStatus(actor: Actor, userId: string, status: "active" | "inactive"): Promise<void>;
    markPasswordReset(actor: Actor, userId: string): Promise<void>;
    unlock(actor: Actor, userId: string): Promise<boolean>;
    markTwoFactorReset(actor: Actor, userId: string): Promise<void>;
  };
  newPassword?: () => string;
  log?: (message: string) => void;
};

const loginEmail = (actor: Actor, username: string, email: string | null) =>
  email ?? placeholderEmail(username, actor.schoolId);

/**
 * Creates the login in Supabase Auth, then the profile and roles. If the database
 * step fails the new login is deleted again, so no half-made account stays behind.
 * Returns the temporary password exactly once.
 */
export async function createAccount(deps: AccountDeps, actor: Actor, input: CreateAccountInput) {
  const password = (deps.newPassword ?? generateTemporaryPassword)();
  const userId = await deps.auth.createUser({
    email: loginEmail(actor, input.username, input.email),
    password,
    username: input.username,
    displayName: input.fullName,
  });
  try {
    await deps.db.create(actor, userId, input);
  } catch (cause) {
    await deps.auth.deleteUser(userId).catch((error: unknown) => {
      deps.log?.(`rollback of new login ${userId} failed: ${String(error)}`);
    });
    throw cause;
  }
  return { userId, temporaryPassword: password };
}

/** Edit input; `phone` undefined = the field is hidden, keep the stored value (D-045). */
export type AccountEdit = Omit<UpdateAccountInput, "phone"> & { phone?: string | null };

/** Name, email, phone, roles. The login address follows the email (or the placeholder). */
export async function updateAccount(
  deps: AccountDeps,
  actor: Actor,
  userId: string,
  edit: AccountEdit,
) {
  const current = await deps.db.current(actor, userId);
  if (!current) throw new AccountError("not_found", "This user was not found.");
  const input: UpdateAccountInput = {
    ...edit,
    phone: edit.phone === undefined ? current.phone : edit.phone,
  };
  const before = loginEmail(actor, current.username, current.email);
  const after = loginEmail(actor, current.username, input.email);
  if (after !== before) await deps.auth.setEmail(userId, after);
  try {
    await deps.db.update(actor, userId, input);
  } catch (cause) {
    if (after !== before) await deps.auth.setEmail(userId, before).catch(() => undefined);
    throw cause;
  }
}

/** Marks the forced change first, then sets the password: a temporary password never stays. */
export async function resetPassword(deps: AccountDeps, actor: Actor, userId: string) {
  await deps.db.markPasswordReset(actor, userId);
  const password = (deps.newPassword ?? generateTemporaryPassword)();
  await deps.auth.setPassword(userId, password);
  return { temporaryPassword: password };
}

/**
 * Deactivate: the database decides (RLS and login refuse inactive users at once); the
 * Auth ban is extra protection and its failure is only logged. Reactivate: lifting the
 * ban must work, otherwise the Owner is told to try again (the call is repeatable).
 */
export async function setAccountStatus(
  deps: AccountDeps,
  actor: Actor,
  userId: string,
  status: "active" | "inactive",
) {
  await deps.db.setStatus(actor, userId, status);
  if (status === "inactive") {
    await deps.auth.setBanned(userId, true).catch((error: unknown) => {
      deps.log?.(`ban of ${userId} failed (still blocked by the database): ${String(error)}`);
    });
  } else {
    try {
      await deps.auth.setBanned(userId, false);
    } catch {
      throw new AccountError(
        "auth_service",
        "The account is active again but the login is still blocked. Try again.",
      );
    }
  }
}

export async function unlockAccount(deps: AccountDeps, actor: Actor, userId: string) {
  return { unlocked: await deps.db.unlock(actor, userId) };
}

/** Another Owner's two-factor (FR-9a): the person enrols again at the next login. */
export async function resetTwoFactor(deps: AccountDeps, actor: Actor, userId: string) {
  await deps.db.markTwoFactorReset(actor, userId);
  return { removedFactors: await deps.auth.removeTwoFactor(userId) };
}

export const ROLE_LABELS: Record<Role, string> = {
  owner: "Owner",
  manager: "Manager (Principal)",
  accountant: "Accountant",
  teacher: "Teacher",
};
