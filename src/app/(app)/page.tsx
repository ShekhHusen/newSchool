import type { SupabaseClient } from "@supabase/supabase-js";
import { redirect } from "next/navigation";
import { OwnerWarning } from "@/components/shell/owner-warning";
import { bsMonthRange, currentBsMonth, formatBs, todayBs } from "@/lib/dates-bs";
import { createServerSupabase } from "@/lib/supabase/server";
import { currentMe } from "@/modules/auth/server/current-me";
import type { Dashboard } from "@/modules/dashboard/types";
import type { NightSummary } from "@/modules/hostel/schemas";
import { HostelNightWidgets, OfficeWidgets, TeacherWidgets } from "./dashboard-widgets";

export const dynamic = "force-dynamic";

/**
 * Dashboard v1 (T1.20): role-based widgets from real data (dashboard() in the
 * database). Owner and Accountant: collection and balances with links; Manager: the
 * same, view-only; Teacher: own classes and subjects. The Owner also sees the
 * two-Owner warning (SECURITY §2).
 */
export default async function HomePage() {
  const supabase = await createServerSupabase();
  const me = await currentMe();
  if (!me) redirect("/login");
  const { year, month } = currentBsMonth();
  const range = bsMonthRange(year, month);
  // dashboard() is newer than the generated types (pnpm db:types regenerates them).
  // T6.2: tonight's hostel roll calls for the Owner and Manager (null for everyone else).
  const ownerOrManager = me.roles.includes("owner") || me.roles.includes("manager");
  const [owners, dashboard, night] = await Promise.all([
    supabase.rpc("active_owner_count"),
    (supabase as unknown as SupabaseClient).rpc("dashboard", {
      p_month_from: range.from,
      p_month_to: range.to,
    }),
    ownerOrManager
      ? (supabase as unknown as SupabaseClient).rpc("night_summary", {})
      : Promise.resolve({ data: null }),
  ]);
  const nightSummary = (night.data ?? null) as NightSummary | null;
  const data = (dashboard.data ?? null) as Dashboard | null;
  const canPost = me.roles.includes("owner") || me.roles.includes("accountant");
  return (
    <div className="flex flex-col gap-4">
      {typeof owners.data === "number" && <OwnerWarning activeOwners={owners.data} showLink />}
      <div>
        <h1 className="text-xl font-semibold">Dashboard</h1>
        <p className="text-sm text-ink-muted">
          {me.fullName} · {formatBs(todayBs(), "D MMMM YYYY")}
          {data?.role === "office" && !canPost ? " · view only" : ""}
        </p>
      </div>
      {dashboard.error && (
        <p className="text-sm text-alert">Could not load the dashboard. Reload the page.</p>
      )}
      {data?.role === "office" && <OfficeWidgets data={data} canPost={canPost} />}
      {data?.role === "teacher" && <TeacherWidgets data={data} />}
      {nightSummary && <HostelNightWidgets data={nightSummary} />}
    </div>
  );
}
