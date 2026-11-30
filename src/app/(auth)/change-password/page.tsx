import { redirect } from "next/navigation";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { ChangePasswordForm } from "./change-password-form";

export const dynamic = "force-dynamic";

/** First login and after a reset link (DESIGN §11). Nothing else opens until done. */
export default async function ChangePasswordPage() {
  const me = await fetchMe(await createServerSupabase());
  if (!me) redirect("/login");
  if (!me.mustChangePassword) redirect("/");
  return (
    <div className="flex flex-col gap-4">
      <div>
        <h1 className="text-lg font-semibold text-ink">Set your password</h1>
        <p className="mt-1 text-sm text-ink-muted">Signed in as {me.username}.</p>
      </div>
      <ChangePasswordForm username={me.username} email={me.email} />
    </div>
  );
}
