import type { ReactNode } from "react";
import { Inbox, type LucideIcon } from "lucide-react";

/** One line, an icon and an optional action (DESIGN §1: empty states are one line). */
export function EmptyState({
  message,
  icon: Icon = Inbox,
  action,
}: {
  message: string;
  icon?: LucideIcon;
  action?: ReactNode;
}) {
  return (
    <div className="flex flex-col items-center gap-2 px-4 py-8 text-center text-ink-muted">
      <Icon className="size-6" aria-hidden />
      <p className="text-base">{message}</p>
      {action}
    </div>
  );
}
