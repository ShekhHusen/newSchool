import { redirect } from "next/navigation";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { TwoFactorForm } from "./two-factor-form";

export const dynamic = "force-dynamic";

/** T7.4 (D-142): Owners set up an authenticator app; everyone with one enters its code. */
export default async function TwoFactorPage() {
  const me = await fetchMe(await createServerSupabase());
  if (!me) redirect("/login");
  if (me.twoFactor === "ok") redirect("/");
  if (me.twoFactor === "enroll" && me.mustChangePassword) redirect("/change-password");
  return (
    <div className="flex flex-col gap-4">
      <div>
        <h1 className="text-lg font-semibold text-ink">
          {me.twoFactor === "enroll" ? "Set up two-factor" : "Two-factor code"}
        </h1>
        <p className="mt-1 text-sm text-ink-muted">Signed in as {me.username}.</p>
      </div>
      <TwoFactorForm mode={me.twoFactor} />
    </div>
  );
}
