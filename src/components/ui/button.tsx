import { forwardRef, type ButtonHTMLAttributes } from "react";
import { Loader2 } from "lucide-react";
import { cn } from "@/lib/cn";

type Variant = "primary" | "secondary" | "ghost" | "danger";
type Size = "md" | "sm" | "icon";

const variants: Record<Variant, string> = {
  primary: "bg-primary text-on-primary hover:bg-primary-strong",
  secondary: "border border-line-strong bg-surface text-ink hover:bg-bg",
  ghost: "text-ink hover:bg-bg",
  danger: "bg-alert text-on-primary hover:bg-alert-strong",
};

// Phones get 44 px tap targets; larger screens the compact 36 px row height.
const sizes: Record<Size, string> = {
  md: "h-tap px-4 sm:h-row",
  sm: "h-tap px-3 text-sm sm:h-8",
  icon: "h-tap w-11 sm:h-row sm:w-9",
};

export type ButtonProps = ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: Variant;
  size?: Size;
  loading?: boolean;
  /** Shown on hover when the button is disabled (DESIGN §4). */
  disabledReason?: string;
};

export const Button = forwardRef<HTMLButtonElement, ButtonProps>(function Button(
  {
    variant = "primary",
    size = "md",
    loading = false,
    disabledReason,
    className,
    children,
    disabled,
    type,
    ...rest
  },
  ref,
) {
  const isDisabled = disabled || loading;
  return (
    <button
      ref={ref}
      type={type ?? "button"}
      disabled={isDisabled}
      aria-busy={loading || undefined}
      title={isDisabled && disabledReason ? disabledReason : rest.title}
      className={cn(
        "inline-flex select-none items-center justify-center gap-2 rounded font-medium transition-colors",
        "disabled:cursor-not-allowed disabled:opacity-50",
        variants[variant],
        sizes[size],
        className,
      )}
      {...rest}
    >
      {loading && <Loader2 className="size-4 animate-spin" aria-hidden />}
      {children}
    </button>
  );
});
