import Link from "@/components/ui/app-link";
import { cn } from "@/lib/cn";

const TABS = [
  { href: "/attendance/register", label: "Monthly register" },
  { href: "/attendance/register/report", label: "Attendance report" },
  { href: "/attendance/register/classes", label: "Class-wise" },
] as const;

/** Links between the three attendance reports (FR-43). */
export function ReportTabs({ active }: { active: (typeof TABS)[number]["href"] }) {
  return (
    <nav aria-label="Attendance reports" className="flex flex-wrap gap-1 print:hidden">
      {TABS.map((tab) => (
        <Link
          key={tab.href}
          href={tab.href}
          aria-current={tab.href === active ? "page" : undefined}
          className={cn(
            "rounded border px-2 py-1 text-sm",
            tab.href === active
              ? "border-primary bg-primary-soft text-primary"
              : "border-line bg-surface text-ink hover:bg-bg",
          )}
        >
          {tab.label}
        </Link>
      ))}
    </nav>
  );
}
