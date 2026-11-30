import { useId, type ReactNode } from "react";
import { cn } from "@/lib/cn";

export type FieldProps = {
  label: string;
  hint?: string;
  error?: string;
  required?: boolean;
  className?: string;
};

export type FieldIds = { id: string; describedBy: string | undefined; invalid: boolean };

/** Label, control, then the hint or the error beside the field (DESIGN §4). */
export function Field({
  label,
  hint,
  error,
  required,
  className,
  children,
}: FieldProps & { children: (ids: FieldIds) => ReactNode }) {
  const id = useId();
  const messageId = `${id}-message`;
  const message = error ?? hint;
  return (
    <div className={cn("flex flex-col gap-1", className)}>
      <label htmlFor={id} className="text-sm font-medium text-ink">
        {label}
        {required && <span className="text-alert"> *</span>}
      </label>
      {children({ id, describedBy: message ? messageId : undefined, invalid: Boolean(error) })}
      {message && (
        <p id={messageId} className={cn("text-xs", error ? "text-alert" : "text-ink-muted")}>
          {message}
        </p>
      )}
    </div>
  );
}

export const controlClass = (invalid: boolean) =>
  cn(
    "h-tap w-full rounded border bg-surface px-3 text-base text-ink sm:h-row",
    "placeholder:text-ink-muted focus:border-primary focus:outline-none",
    "disabled:cursor-not-allowed disabled:bg-bg disabled:text-ink-muted",
    invalid ? "border-alert" : "border-line-strong",
  );
