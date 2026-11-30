"use client";

import Link from "@/components/ui/app-link";
import { usePathname } from "next/navigation";
import { useState, type ReactNode } from "react";
import { Menu, PanelLeftClose, PanelLeftOpen, X, type LucideIcon } from "lucide-react";
import { formatBs, todayBs } from "@/lib/dates-bs";
import { cn } from "@/lib/cn";

export type NavItem = { href: string; label: string; icon: LucideIcon; soon?: boolean };
export type NavGroup = { label: string; items: readonly NavItem[] };

type AppShellProps = {
  schoolName: string;
  nav: readonly NavGroup[];
  /** Phone bottom bar, 3-4 items (DESIGN §3). */
  shortcuts?: readonly NavItem[];
  /** Right side of the top bar: connection indicator (T0.7), user menu (T1.2). */
  topBarEnd?: ReactNode;
  /** Full-width line under the top bar, e.g. the offline banner (D-067). */
  banner?: ReactNode;
  children: ReactNode;
};

/**
 * Large (1024 px+): fixed sidebar. Medium (640-1023 px): icon sidebar that can
 * expand. Phone: top bar with a drawer and a bottom bar of shortcuts.
 */
export function AppShell({
  schoolName,
  nav,
  shortcuts = [],
  topBarEnd,
  banner,
  children,
}: AppShellProps) {
  const pathname = usePathname();
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [expanded, setExpanded] = useState(false);

  return (
    <div className="min-h-screen bg-bg print:min-h-0 print:bg-surface">
      <header className="fixed inset-x-0 top-0 z-30 flex h-topbar print:hidden items-center gap-2 border-b border-line bg-surface px-2 sm:px-3">
        <button
          type="button"
          aria-label="Open menu"
          onClick={() => setDrawerOpen(true)}
          className="flex h-tap w-11 items-center justify-center rounded hover:bg-bg sm:hidden"
        >
          <Menu className="size-5" aria-hidden />
        </button>
        <button
          type="button"
          aria-label={expanded ? "Collapse menu" : "Expand menu"}
          onClick={() => setExpanded((value) => !value)}
          className="hidden h-row w-9 items-center justify-center rounded hover:bg-bg sm:flex lg:hidden"
        >
          {expanded ? (
            <PanelLeftClose className="size-4" aria-hidden />
          ) : (
            <PanelLeftOpen className="size-4" aria-hidden />
          )}
        </button>
        <span className="truncate font-medium text-ink">{schoolName}</span>
        <span className="ml-auto whitespace-nowrap text-sm text-ink-muted" suppressHydrationWarning>
          {todayLabel()}
        </span>
        {topBarEnd}
      </header>

      <aside
        className={cn(
          "fixed bottom-0 left-0 top-topbar z-20 hidden overflow-y-auto border-r border-line bg-surface sm:block print:hidden",
          expanded ? "w-sidebar shadow-pop lg:shadow-none" : "w-sidebar-collapsed lg:w-sidebar",
        )}
      >
        <NavList
          nav={nav}
          pathname={pathname}
          compact={!expanded}
          onNavigate={() => setExpanded(false)}
        />
      </aside>

      {drawerOpen && (
        <div className="fixed inset-0 z-40 sm:hidden print:hidden">
          <div
            className="absolute inset-0 bg-overlay"
            onClick={() => setDrawerOpen(false)}
            aria-hidden
          />
          <nav
            aria-label="Main menu"
            className="absolute inset-y-0 left-0 flex w-sidebar max-w-[85vw] flex-col overflow-y-auto bg-surface shadow-pop"
          >
            <div className="flex h-topbar items-center justify-between border-b border-line px-3">
              <span className="truncate font-medium">{schoolName}</span>
              <button
                type="button"
                aria-label="Close menu"
                onClick={() => setDrawerOpen(false)}
                className="flex h-tap w-11 items-center justify-center rounded hover:bg-bg"
              >
                <X className="size-5" aria-hidden />
              </button>
            </div>
            <NavList
              nav={nav}
              pathname={pathname}
              compact={false}
              onNavigate={() => setDrawerOpen(false)}
            />
          </nav>
        </div>
      )}

      <main
        className={cn(
          "px-3 pb-20 pt-topbar sm:pb-6 sm:pl-[calc(var(--sidebar-w-collapsed)+0.75rem)] lg:pl-[calc(var(--sidebar-w)+1rem)]",
          // T7.5: on paper only the page itself (the Day Book prints from here).
          "print:!p-0",
        )}
      >
        <div className="print:hidden">{banner}</div>
        <div className="mx-auto max-w-screen-xl py-3 print:max-w-none print:py-0">{children}</div>
      </main>

      {shortcuts.length > 0 && (
        <nav
          aria-label="Shortcuts"
          className="fixed inset-x-0 bottom-0 z-30 flex border-t border-line bg-surface sm:hidden print:hidden"
        >
          {shortcuts.map((item) => (
            <Link
              key={item.href}
              href={item.href}
              className={cn(
                "flex h-14 flex-1 flex-col items-center justify-center gap-0.5 text-xs",
                isActive(pathname, item.href) ? "text-primary" : "text-ink-muted",
              )}
            >
              <item.icon className="size-5" aria-hidden />
              {item.label}
            </Link>
          ))}
        </nav>
      )}
    </div>
  );
}

function NavList({
  nav,
  pathname,
  compact,
  onNavigate,
}: {
  nav: readonly NavGroup[];
  pathname: string;
  compact: boolean;
  onNavigate: () => void;
}) {
  return (
    <div className="flex flex-col gap-3 p-2">
      {nav.map((group) => (
        <div key={group.label} className="flex flex-col gap-0.5">
          <div
            className={cn("px-2 pb-1 text-xs text-ink-muted", compact && "sr-only lg:not-sr-only")}
          >
            {group.label}
          </div>
          {group.items.map((item) => {
            const active = isActive(pathname, item.href);
            return (
              <Link
                key={item.href}
                href={item.href}
                onClick={onNavigate}
                title={compact ? item.label : undefined}
                aria-current={active ? "page" : undefined}
                className={cn(
                  "flex h-tap items-center gap-2 rounded px-2 sm:h-row",
                  active ? "bg-primary-soft text-primary" : "text-ink hover:bg-bg",
                )}
              >
                <item.icon className="size-4 shrink-0" aria-hidden />
                <span className={cn("truncate", compact && "sr-only lg:not-sr-only")}>
                  {item.label}
                </span>
                {item.soon && (
                  <span
                    className={cn("ml-auto text-xs text-ink-muted", compact && "hidden lg:inline")}
                  >
                    Soon
                  </span>
                )}
              </Link>
            );
          })}
        </div>
      ))}
    </div>
  );
}

function isActive(pathname: string, href: string): boolean {
  return pathname === href || (href !== "/" && pathname.startsWith(`${href}/`));
}

/** "9 Mangsir 2083" for the top bar; falls back to AD after the supported calendar (D-060). */
function todayLabel(): string {
  try {
    return formatBs(todayBs());
  } catch {
    return new Date().toDateString();
  }
}
