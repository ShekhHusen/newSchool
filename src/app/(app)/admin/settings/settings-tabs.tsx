import Link from "@/components/ui/app-link";
import { cn } from "@/lib/cn";

const TABS = [
  { key: "general", label: "General", href: "/admin/settings" },
  { key: "academics", label: "Academics", href: "/admin/settings/academics" },
] as const;

/** Settings areas: General (Owner edits) and Academics (Owner and Manager edit). */
export function SettingsTabs({ active }: { active: (typeof TABS)[number]["key"] }) {
  return (
    <nav aria-label="Settings areas" className="mb-4 flex gap-1 border-b border-line">
      {TABS.map((tab) => (
        <Link
          key={tab.key}
          href={tab.href}
          aria-current={tab.key === active ? "page" : undefined}
          className={cn(
            "-mb-px border-b-2 px-3 py-2 text-sm font-medium",
            tab.key === active
              ? "border-primary text-primary"
              : "border-transparent text-ink-muted hover:text-ink",
          )}
        >
          {tab.label}
        </Link>
      ))}
    </nav>
  );
}
