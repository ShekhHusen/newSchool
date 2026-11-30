"use client";

import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Input } from "@/components/ui/input";
import { Field, controlClass } from "@/components/ui/field";
import { Select } from "@/components/ui/select";
import { adToBs, bsToAd, isValidAd } from "@/lib/dates-bs";
import type { ConfiguredField } from "@/modules/form-config/field-config";

const INPUT_TYPES = {
  text: "text",
  email: "email",
  phone: "tel",
  textarea: "text",
  url: "url",
  image: "text",
  date: "text",
  select: "text",
  number: "number",
  boolean: "text",
  address: "text",
  checklist: "text",
} as const;

const toBs = (ad: string) => {
  try {
    return isValidAd(ad) ? adToBs(ad) : "";
  } catch {
    return "";
  }
};

/**
 * One form control rendered from a configured field (label, required, length).
 * Dates travel as AD "YYYY-MM-DD" and are entered in BS (AGENT.md: store AD, show BS).
 */
export function ConfiguredInput({
  field,
  value,
  onChange,
  error,
  disabled,
}: {
  field: ConfiguredField;
  value: string;
  onChange: (value: string) => void;
  error?: string;
  disabled?: boolean;
}) {
  if (field.type === "date") {
    return (
      <BsDatePicker
        label={field.label}
        value={toBs(value)}
        onChange={(bs) => {
          try {
            onChange(bs ? bsToAd(bs) : "");
          } catch {
            onChange("");
          }
        }}
        required={field.required}
        error={error}
        disabled={disabled}
      />
    );
  }
  if (field.type === "boolean") {
    // The form keeps "true" / "" as text; the page sends a boolean.
    return (
      <label className="flex items-center gap-2 self-end pb-2 text-sm text-ink">
        <input
          type="checkbox"
          className="size-4 accent-primary"
          checked={value === "true"}
          disabled={disabled}
          onChange={(event) => onChange(event.target.checked ? "true" : "")}
        />
        {field.label}
        {error && <span className="text-xs text-alert">{error}</span>}
      </label>
    );
  }
  if (field.type === "checklist") {
    // Stored as comma-separated option values.
    const chosen = new Set(value ? value.split(",") : []);
    return (
      <fieldset className="flex flex-col gap-1 sm:col-span-2">
        <legend className="text-sm font-medium text-ink">{field.label}</legend>
        <div className="flex flex-wrap gap-x-4 gap-y-1">
          {(field.options ?? []).map((option) => (
            <label key={option.value} className="flex items-center gap-2 text-sm text-ink">
              <input
                type="checkbox"
                className="size-4 accent-primary"
                checked={chosen.has(option.value)}
                disabled={disabled}
                onChange={(event) => {
                  const next = new Set(chosen);
                  if (event.target.checked) next.add(option.value);
                  else next.delete(option.value);
                  onChange(
                    (field.options ?? [])
                      .map((item) => item.value)
                      .filter((item) => next.has(item))
                      .join(","),
                  );
                }}
              />
              {option.label}
            </label>
          ))}
        </div>
        {error && <span className="text-xs text-alert">{error}</span>}
      </fieldset>
    );
  }
  if (field.type === "number") {
    return (
      <Input
        label={field.label}
        type="number"
        inputMode="decimal"
        min={field.min}
        max={field.max}
        step={field.decimals ? 1 / 10 ** field.decimals : 1}
        required={field.required}
        value={value}
        error={error}
        disabled={disabled}
        onChange={(event) => onChange(event.target.value)}
      />
    );
  }
  if (field.type === "select") {
    return (
      <Select
        label={field.label}
        value={value}
        onChange={(event) => onChange(event.target.value)}
        options={field.options ?? []}
        placeholder={field.required ? "Choose…" : "—"}
        required={field.required}
        error={error}
        disabled={disabled}
      />
    );
  }
  if (field.type === "textarea") {
    return (
      <Field label={field.label} required={field.required} error={error}>
        {({ id, describedBy, invalid }) => (
          <textarea
            id={id}
            aria-describedby={describedBy}
            aria-invalid={invalid || undefined}
            maxLength={field.maxLength}
            rows={2}
            disabled={disabled}
            value={value}
            onChange={(event) => onChange(event.target.value)}
            className={`${controlClass(invalid)} h-auto py-2 sm:h-auto`}
          />
        )}
      </Field>
    );
  }
  return (
    <Input
      label={field.label}
      type={INPUT_TYPES[field.type]}
      required={field.required}
      maxLength={field.maxLength}
      value={value}
      error={error}
      disabled={disabled}
      onChange={(event) => onChange(event.target.value)}
    />
  );
}
