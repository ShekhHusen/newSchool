import type { ReactNode } from "react";
import { formatBs, todayBs } from "@/lib/dates-bs";

/**
 * One A4 portrait sheet for a routine (C2, D-121). The page margin is 0 so the browser
 * has no room for its own header or footer; the sheet carries its own 10 mm padding,
 * header (school, title, year) and footer (printed on), so nothing depends on the
 * browser's print settings. Black on white only. The page itself adds the Print button.
 */
export function RoutineSheet({
  school,
  title,
  subtitle,
  children,
}: {
  school: string;
  title: string;
  subtitle: string;
  children: ReactNode;
}) {
  return (
    <div className="text-xs text-ink">
      <style>{"@page { size: A4 portrait; margin: 0; }"}</style>
      <div className="print:p-[10mm]">
        <header className="mb-3 border-b border-ink pb-2 text-center">
          <p className="text-base font-semibold">{school}</p>
          <p className="font-medium">{title}</p>
          <p>{subtitle}</p>
        </header>
        <div className="break-inside-avoid">{children}</div>
        <footer className="mt-3 flex justify-between border-t border-ink pt-1">
          <span>SchoolFlow · class routine</span>
          <span>Printed on {formatBs(todayBs(), "D MMMM YYYY")}</span>
        </footer>
      </div>
    </div>
  );
}
