"use client";

import { useEffect, useState, type FormEvent, type ReactNode } from "react";
import { ConfiguredInput } from "@/components/form-config/configured-input";
import { bodyFrom, formValuesFrom } from "@/components/form-config/form-values";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";
import { ApiError } from "@/lib/api-fetch";
import type { ConfiguredField, FieldValue } from "@/modules/form-config/field-config";

/**
 * Create/edit modal built from configured fields (D-045): visible fields only; an edit
 * sends only what changed. `children` adds fields that are not in the registry (for
 * example the teacher of a class subject); their values go in through `extraBody`.
 */
export function RecordForm({
  open,
  title,
  fields,
  record,
  submitLabel,
  onClose,
  onSubmit,
  extraBody,
  children,
}: {
  open: boolean;
  title: string;
  /** All configured fields; hidden ones are skipped. */
  fields: readonly ConfiguredField[];
  /** The stored record when editing; null for new. */
  record: Record<string, unknown> | null;
  submitLabel: string;
  onClose: () => void;
  onSubmit: (body: Record<string, FieldValue>) => Promise<void>;
  extraBody?: () => Record<string, FieldValue>;
  children?: ReactNode;
}) {
  const [values, setValues] = useState<Record<string, string>>({});
  const [original, setOriginal] = useState<Record<string, string>>({});
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const visible = fields.filter((field) => field.enabled);

  useEffect(() => {
    if (!open) return;
    const loaded = formValuesFrom(fields, record ?? {});
    setValues(loaded);
    setOriginal(loaded);
    setErrors({});
    setFormError(null);
  }, [open, record, fields]);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setSaving(true);
    setErrors({});
    setFormError(null);
    try {
      await onSubmit({ ...bodyFrom(visible, values, record ? original : null), ...extraBody?.() });
    } catch (cause) {
      if (cause instanceof ApiError && cause.details.length > 0) {
        setErrors(Object.fromEntries(cause.details.map((detail) => [detail.path, detail.issue])));
      }
      setFormError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal
      open={open}
      onClose={onClose}
      dismissible={!saving}
      size="lg"
      title={title}
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button type="submit" form="record-form" loading={saving}>
            {submitLabel}
          </Button>
        </>
      }
    >
      <form id="record-form" onSubmit={submit} className="grid gap-3 sm:grid-cols-2" noValidate>
        {children}
        {visible.map((field) => (
          <ConfiguredInput
            key={field.key}
            field={field}
            value={values[field.key] ?? ""}
            error={errors[field.key]}
            onChange={(value) => setValues((current) => ({ ...current, [field.key]: value }))}
          />
        ))}
        {formError && (
          <p role="alert" className="text-sm text-alert sm:col-span-2">
            {formError}
          </p>
        )}
      </form>
    </Modal>
  );
}
