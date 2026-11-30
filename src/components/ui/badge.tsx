import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

type Tone = "neutral" | "primary" | "alert";

const tones: Record<Tone, string> = {
  neutral: "border-line bg-bg text-ink-muted",
  primary: "border-transparent bg-primary-soft text-primary",
  alert: "border-transparent bg-alert-soft text-alert",
};

export function Badge({ tone = "neutral", children }: { tone?: Tone; children: ReactNode }) {
  return (
    <span
      className={cn(
        "inline-flex items-center rounded border px-1.5 py-px text-xs font-medium",
        tones[tone],
      )}
    >
      {children}
    </span>
  );
}
