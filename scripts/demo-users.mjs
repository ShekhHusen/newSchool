// Demo accounts and the checks the seed script runs before touching the database
// (D-065). Fake people only. Passwords never appear here: they come from .env.local.

/** @typedef {"owner" | "manager" | "accountant" | "teacher"} Role */

/** @type {ReadonlyArray<{ email: string; username: string; displayName: string; role: Role }>} */
export const DEMO_USERS = [
  { email: "owner@demo.school", username: "owner", displayName: "Demo Owner", role: "owner" },
  {
    email: "manager@demo.school",
    username: "manager",
    displayName: "Demo Manager",
    role: "manager",
  },
  {
    email: "accountant@demo.school",
    username: "accountant",
    displayName: "Demo Accountant",
    role: "accountant",
  },
  {
    email: "teacher@demo.school",
    username: "teacher",
    displayName: "Demo Teacher",
    role: "teacher",
  },
];

export const MIN_PASSWORD_LENGTH = 12;

/** The fake school from supabase/seed.sql (T1.1). The demo users belong to it. */
export const DEMO_SCHOOL_ID = "d0000000-0000-4000-8000-000000000001";

/**
 * Validates the settings the seed needs. Throws with a plain message; never echoes secrets.
 * @param {Record<string, string | undefined>} env
 * @param {string | null} linkedRef project ref from `supabase link` (supabase/.temp/project-ref)
 */
export function checkSeedEnv(env, linkedRef) {
  const url = env.NEXT_PUBLIC_SUPABASE_URL ?? "";
  const serviceKey = env.SUPABASE_SERVICE_ROLE_KEY ?? "";
  const password = env.SEED_DEMO_PASSWORD ?? "";

  if (env.NODE_ENV === "production") throw new Error("Refusing to seed demo users in production.");
  if (!url) throw new Error("NEXT_PUBLIC_SUPABASE_URL is missing in .env.local.");
  if (!serviceKey) throw new Error("SUPABASE_SERVICE_ROLE_KEY is missing in .env.local.");
  if (password.length < MIN_PASSWORD_LENGTH) {
    throw new Error(
      `SEED_DEMO_PASSWORD in .env.local must be at least ${MIN_PASSWORD_LENGTH} characters.`,
    );
  }

  const urlRef = /^https:\/\/([a-z0-9]+)\.supabase\.co\/?$/.exec(url)?.[1] ?? null;
  if (!linkedRef) throw new Error("No linked project. Run `pnpm db:link <project-ref>` first.");
  if (urlRef !== linkedRef) {
    throw new Error(
      "NEXT_PUBLIC_SUPABASE_URL does not point at the linked dev project. Fix .env.local or the link.",
    );
  }
  return { url, serviceKey, password };
}

/**
 * Decides, per demo user, whether to create it or update the existing account.
 * @param {ReadonlyArray<{ id: string; email?: string | null }>} existing
 */
export function planDemoUsers(existing) {
  const byEmail = new Map(
    existing
      .filter((user) => user.email)
      .map((user) => [String(user.email).toLowerCase(), user.id]),
  );
  return DEMO_USERS.map((demo) => {
    const id = byEmail.get(demo.email);
    return id
      ? { ...demo, action: /** @type {const} */ ("update"), id }
      : { ...demo, action: /** @type {const} */ ("create") };
  });
}

/**
 * Rows for public.profiles and public.user_roles of the demo users (T1.1).
 * Upserted on (user_id) and (user_id, role), so running again changes nothing.
 * @param {ReadonlyArray<{ id: string; email?: string | null }>} authUsers users after create/update
 */
export function planDemoAccessRows(authUsers) {
  const byEmail = new Map(
    authUsers
      .filter((user) => user.email)
      .map((user) => [String(user.email).toLowerCase(), user.id]),
  );
  const pairs = DEMO_USERS.map((demo) => {
    const id = byEmail.get(demo.email);
    if (!id) throw new Error(`${demo.email} is missing in Supabase Auth.`);
    return { demo, id };
  });
  return {
    profiles: pairs.map(({ demo, id }) => ({
      user_id: id,
      school_id: DEMO_SCHOOL_ID,
      full_name: demo.displayName,
      username: demo.username,
      email: demo.email,
      status: "active",
    })),
    roles: pairs.map(({ demo, id }) => ({
      user_id: id,
      school_id: DEMO_SCHOOL_ID,
      role: demo.role,
    })),
  };
}

/**
 * D-156: whether the demo seed may touch this project. Returns a plain refusal message,
 * or null when it may continue. Never includes a key or password.
 * - NODE_ENV production → refuse.
 * - The database says it is production (bootstrap ran) or has any school besides the
 *   demo school → refuse (a real school's project).
 * - The person must type the linked project ref exactly (the confirmation).
 * @param {{ nodeEnv?: string; guard: { isProduction?: boolean; otherSchools?: number } | null;
 *   linkedRef: string | null; typedRef: string | null }} input
 * @returns {string | null}
 */
export function seedRefusal({ nodeEnv, guard, linkedRef, typedRef }) {
  if (nodeEnv === "production") return "Refusing to seed demo users in production.";
  if (!linkedRef) return "No linked project. Run `pnpm db:link <project-ref>` first.";
  if (!guard) {
    return "Could not ask the database whether this is a development project (run `pnpm db:push` first). Nothing was changed.";
  }
  if (guard.isProduction) {
    return "This project is marked as production (D-156). Demo data is never added there. Nothing was changed.";
  }
  const others = Number(guard.otherSchools ?? 0);
  if (others > 0) {
    return `This project has ${others} school(s) besides the demo school: it is not a development project. Nothing was changed.`;
  }
  if ((typedRef ?? "").trim() !== linkedRef) {
    return "The project ref you typed does not match the linked project. Nothing was changed.";
  }
  return null;
}
