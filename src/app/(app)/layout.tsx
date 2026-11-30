import type { ReactNode } from "react";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { AppFrame } from "@/components/shell/app-frame";
import { NewYearFallbackBanner, type NewYearFallback } from "@/components/shell/new-year-fallback-banner";
import { YearNotice } from "@/components/shell/year-notice";
import type { Reminder } from "@/components/shell/year-end-banner";
import { resolveSettings } from "@/config/settings";
import { provisionalYearsOf, type CalendarStatus } from "@/lib/calendar-status";
import { todayAd } from "@/lib/dates-bs";
import { timed } from "@/lib/perf/request-timing";
import { createServerSupabase } from "@/lib/supabase/server";
import { currentMe } from "@/modules/auth/server/current-me";
import { VIEW_YEAR_COOKIE, pickViewYear, type YearRow } from "@/modules/organization/schemas";
import {
  ensureYearsOncePerDay,
  listYears,
  type YearsNotice,
} from "@/modules/organization/server/years";

export const dynamic = "force-dynamic";

/**
 * Signed-in area. The middleware already enforced sign-in, session limits, the forced
 * password change and the role guard; this builds the menu for the user's roles,
 * keeps the years ready (Owner and Accountant, D-039) and fills the View year list.
 */
export default async function AppLayout({ children }: { children: ReactNode }) {
  // Speed measuring: each await below is one "layout.*" step when PERF_TIMING=1 (timed()
  // passes the answer and errors on unchanged; with the switch off it just runs them).
  const supabase = await timed("layout.client", () => createServerSupabase());
  // Perf phase 2: the same get_me() as the page's (one per request, React cache).
  const me = await timed("layout.get_me", () => currentMe());
  if (!me) redirect("/login");
  if (me.mustChangePassword) redirect("/change-password");
  const settings = resolveSettings(me.settings);

  const today = todayAd();
  const rpc = supabase as unknown as { rpc: (fn: string) => PromiseLike<{ data: unknown }> };
  const office = me.roles.some((role) => role === "owner" || role === "manager" || role === "accountant");

  // Perf phase 2: the reads that do not depend on each other run at the same time. The
  // years list waits for the years check, because that check may create the next year.
  const yearsReady = async (): Promise<{ notice: YearsNotice; years: YearRow[] }> => {
    let notice: YearsNotice = null;
    if (me.roles.includes("owner") || me.roles.includes("accountant")) {
      // D-039: at most once a day per school while there is nothing to show.
      notice = (
        await timed("layout.ensureYearsToday", () =>
          ensureYearsOncePerDay(supabase, settings.next_year_create_days, me.school.id, today),
        )
      ).notice;
    }
    const years = await timed("layout.listYears", () => listYears(supabase, "fiscal")).catch(() => []);
    return { notice, years };
  };
  const [{ notice, years }, calendar, yearEndReminder, newYearFallback, cookieStore] = await Promise.all([
    yearsReady(),
    // D-150: the school's provisional BS years (the Owner's confirmed years left out).
    timed("layout.calendar_status", () =>
      rpc.rpc("calendar_status").then((answer) => answer.data as CalendarStatus | null, () => null),
    ),
    // D-041: the year-end reminder for the office roles (the database decides; null otherwise).
    office
      ? timed("layout.year_end_reminder", () =>
          rpc.rpc("year_end_reminder").then((answer) => (answer.data ?? null) as Reminder | null, () => null),
        )
      : Promise.resolve(null),
    // D-039 / D-162: what still runs on last year's set-up (office roles; the database decides).
    office
      ? timed("layout.new_year_fallback_status", () =>
          rpc
            .rpc("new_year_fallback_status")
            .then((answer) => (answer.data ?? null) as NewYearFallback, () => null),
        )
      : Promise.resolve(null),
    timed("layout.cookies", () => cookies()),
  ]);
  const chosen = cookieStore.get(VIEW_YEAR_COOKIE)?.value;
  const viewYear = pickViewYear(years, chosen, today);

  return (
    <AppFrame
      roles={me.roles}
      warden={me.isWarden}
      health={me.isHealthStaff}
      schoolName={me.school.name}
      user={{ userId: me.userId, fullName: me.fullName, username: me.username }}
      idleMinutes={settings.session_idle_minutes}
      years={years.map((year) => ({ id: year.id, label: year.label_bs, status: year.status }))}
      viewYearId={viewYear?.id ?? null}
      provisionalYears={provisionalYearsOf(calendar)}
      yearEndReminder={yearEndReminder}
    >
      <YearNotice notice={notice} />
      <NewYearFallbackBanner status={newYearFallback} />
      {children}
    </AppFrame>
  );
}
