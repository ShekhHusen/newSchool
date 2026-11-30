// Creates or updates the four demo users in the linked dev project (D-065).
// Run with `pnpm db:seed` (it loads .env.local). Safe to run again: existing users
// are updated, never duplicated. Prints emails only, never the password or keys.

// D-156: refuses production, a project with a real school, and runs without the typed ref.

import { createClient } from "@supabase/supabase-js";
import { checkSeedEnv, planDemoAccessRows, planDemoUsers } from "./demo-users.mjs";
import { confirmDevProject, readLinkedRef } from "./dev-project-guard.mjs";

async function main() {
  const { url, serviceKey, password } = checkSeedEnv(process.env, readLinkedRef());
  await confirmDevProject(process.env);
  const supabase = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data, error } = await supabase.auth.admin.listUsers({ page: 1, perPage: 1000 });
  if (error) throw new Error(`Could not list users: ${error.message}`);

  for (const user of planDemoUsers(data.users)) {
    const attributes = {
      password,
      email_confirm: true,
      user_metadata: { username: user.username, display_name: user.displayName },
    };
    const result =
      user.action === "create"
        ? await supabase.auth.admin.createUser({ email: user.email, ...attributes })
        : await supabase.auth.admin.updateUserById(user.id, attributes);
    if (result.error) throw new Error(`${user.email}: ${result.error.message}`);
    console.log(
      `${user.action === "create" ? "created" : "updated"}  ${user.email}  (${user.role})`,
    );
  }

  const { data: after, error: afterError } = await supabase.auth.admin.listUsers({
    page: 1,
    perPage: 1000,
  });
  if (afterError) throw new Error(`Could not list users: ${afterError.message}`);

  // Profiles and roles in the fake school from supabase/seed.sql (T1.1).
  const { profiles, roles } = planDemoAccessRows(after.users);
  const profileResult = await supabase.from("profiles").upsert(profiles, { onConflict: "user_id" });
  if (profileResult.error)
    throw new Error(`Could not save profiles: ${profileResult.error.message}`);
  const roleResult = await supabase
    .from("user_roles")
    .upsert(roles, { onConflict: "user_id,role", ignoreDuplicates: true });
  if (roleResult.error) throw new Error(`Could not save roles: ${roleResult.error.message}`);
  console.log(`Profiles and roles saved: ${profiles.length} users in the demo school.`);
  const demoCount = after.users.filter((user) => user.email?.endsWith("@demo.school")).length;
  console.log(`Done. Demo users in the project: ${demoCount}.`);
}

main().catch((cause) => {
  console.error(`Seed failed: ${cause instanceof Error ? cause.message : String(cause)}`);
  process.exit(1);
});
