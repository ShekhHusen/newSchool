"use client";

import type { ReactNode } from "react";
import { accessOf, menuFor, shortcutsFor } from "@/config/modules";
import type { Role } from "@/lib/roles";
import { OfflineSyncProvider } from "@/modules/attendance/offline/sync-provider";
import { CalendarStatusProvider } from "@/components/ui/provisional-note";
import { PROVISIONAL_YEARS } from "@/lib/dates-bs-data";
import { AccessRefresh } from "./access-refresh";
import { AppShell } from "./app-shell";
import { ConnectionIndicator, OfflineBanner } from "./connection";
import { ReportProblem } from "./report-problem";
import { IdleLogout } from "./idle-logout";
import { UserMenu } from "./user-menu";
import { ViewYearSelect, type ViewYearOption } from "./view-year-select";
import { YearEndBanner, type Reminder } from "./year-end-banner";

/** Builds the menu from the module registry for these roles (icons stay on the client). */
export function AppFrame({
  roles,
  warden = false,
  health = false,
  schoolName,
  user,
  idleMinutes,
  years,
  viewYearId,
  provisionalYears = PROVISIONAL_YEARS,
  yearEndReminder = null,
  children,
}: {
  roles: readonly Role[];
  /** Warden of a hostel (T6.1): adds the Hostel menu item. */
  warden?: boolean;
  /** Health room staff (T6.5): adds the Health Room menu item. */
  health?: boolean;
  schoolName: string;
  user: { userId: string; fullName: string; username: string };
  /** Setting session_idle_minutes. */
  idleMinutes: number;
  years: readonly ViewYearOption[];
  viewYearId: string | null;
  /** D-150: the school's provisional BS years (notes on dates and years). */
  provisionalYears?: readonly number[];
  /** D-041: the year-end reminder the layout read (Owner, Manager, Accountant), or null. */
  yearEndReminder?: Reminder | null;
  children: ReactNode;
}) {
  return (
    <CalendarStatusProvider years={provisionalYears}>
    <OfflineSyncProvider userId={user.userId}>
      <AppShell
        schoolName={schoolName}
        nav={menuFor(accessOf({ roles, isWarden: warden, isHealthStaff: health }))}
        shortcuts={shortcutsFor(accessOf({ roles, isWarden: warden, isHealthStaff: health }))}
        topBarEnd={
          <>
            <ViewYearSelect years={years} selectedId={viewYearId} />
            <ConnectionIndicator />
            <ReportProblem />
            <UserMenu fullName={user.fullName} username={user.username} />
            <IdleLogout idleMinutes={idleMinutes} />
            <AccessRefresh roles={roles} warden={warden} health={health} />
          </>
        }
        banner={
          <>
            <OfflineBanner />
            {roles.some(
              (role) => role === "owner" || role === "manager" || role === "accountant",
            ) && (
              <YearEndBanner
                canOpenYearEnd={roles.some((role) => role === "owner" || role === "manager")}
                reminder={yearEndReminder}
              />
            )}
          </>
        }
      >
        {children}
      </AppShell>
    </OfflineSyncProvider>
    </CalendarStatusProvider>
  );
}
