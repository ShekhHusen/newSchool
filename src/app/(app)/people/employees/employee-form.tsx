"use client";

import { useEffect, useState, type FormEvent } from "react";
import { AddressPicker, type AddressValue } from "@/components/form-config/address-picker";
import { ConfiguredInput } from "@/components/form-config/configured-input";
import { bodyFrom, formValuesFrom } from "@/components/form-config/form-values";
import { ImageField } from "@/components/form-config/image-field";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { PRIVATE_EMPLOYEE_FIELDS, type EmployeeRow } from "@/modules/employees/schemas";
import type { ScreenConfig } from "@/modules/form-config/field-config";

/** New or edit employee, built from the school's Configure settings (FIELDS §18). */
export function EmployeeForm({
  open,
  employeeId,
  config,
  canEditPrivate,
  onClose,
  onSaved,
}: {
  open: boolean;
  /** null = new employee. */
  employeeId: string | null;
  config: ScreenConfig;
  /** Owner: PAN, bank and SSF/PF are shown and editable (D-081); hidden for others. */
  canEditPrivate: boolean;
  onClose: () => void;
  onSaved: (message: string) => void;
}) {
  const [values, setValues] = useState<Record<string, string>>({});
  const [original, setOriginal] = useState<Record<string, string>>({});
  const [photoUrl, setPhotoUrl] = useState<string | null>(null);
  const [taught, setTaught] = useState<{ class: string; subject: string }[]>([]);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);
  const visible = config.fields.filter(
    (field) => field.enabled && (canEditPrivate || !PRIVATE_EMPLOYEE_FIELDS.includes(field.key)),
  );

  useEffect(() => {
    if (!open) return;
    setErrors({});
    setFormError(null);
    setPhotoUrl(null);
    setTaught([]);
    if (!employeeId) {
      setValues({});
      setOriginal({});
      apiFetch<{ data: { code: string } }>("/api/v1/employees/next-code")
        .then((body) => setValues((current) => ({ code: body.data.code, ...current })))
        .catch(() => undefined);
      return;
    }
    setLoading(true);
    apiFetch<{ data: EmployeeRow }>(`/api/v1/employees/${employeeId}`)
      .then((body) => {
        const loaded = formValuesFrom(config.fields, body.data);
        setValues(loaded);
        setOriginal(loaded);
        setPhotoUrl(body.data.photoUrl ?? null);
        setTaught(body.data.subjectsTaught ?? []);
      })
      .catch(() => setFormError("Could not load this employee. Close and try again."))
      .finally(() => setLoading(false));
  }, [open, employeeId, config.fields]);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setSaving(true);
    setErrors({});
    setFormError(null);
    // New: every visible field. Edit: only what changed (hidden fields never sent).
    const body = bodyFrom(visible, values, employeeId ? original : null);
    try {
      if (employeeId) {
        await apiFetch(`/api/v1/employees/${employeeId}`, { method: "PATCH", json: body });
        onSaved("Employee saved.");
      } else {
        await apiFetch("/api/v1/employees", { json: body });
        onSaved("Employee added.");
      }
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
      title={employeeId ? "Edit employee" : "New employee"}
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button type="submit" form="employee-form" loading={saving} disabled={loading}>
            {employeeId ? "Save" : "Add employee"}
          </Button>
        </>
      }
    >
      {loading ? (
        <p className="text-sm text-ink-muted">Loading…</p>
      ) : (
        <form id="employee-form" onSubmit={submit} className="grid gap-3 sm:grid-cols-2" noValidate>
          {visible.map((field) =>
            field.type === "image" ? (
              <ImageField
                key={field.key}
                label={field.label}
                uploadEndpoint="/api/v1/employees/photo-upload"
                previewUrl={photoUrl}
                disabled={false}
                onUploaded={(path, localUrl) => {
                  setValues((current) => ({ ...current, [field.key]: path }));
                  setPhotoUrl(localUrl);
                }}
                onCleared={() => {
                  setValues((current) => ({ ...current, [field.key]: "" }));
                  setPhotoUrl(null);
                }}
              />
            ) : field.type === "address" ? (
              <AddressPicker
                key={field.key}
                label={field.label}
                required={field.required}
                value={{
                  province_id: values.province_id ?? "",
                  district_id: values.district_id ?? "",
                  municipality_id: values.municipality_id ?? "",
                  ward_no: values.ward_no ?? "",
                  tole: values.tole ?? "",
                }}
                errors={errors as Partial<Record<keyof AddressValue, string>>}
                onChange={(address) => setValues((current) => ({ ...current, ...address }))}
              />
            ) : (
              <ConfiguredInput
                key={field.key}
                field={field}
                value={values[field.key] ?? ""}
                error={errors[field.key]}
                onChange={(value) => setValues((current) => ({ ...current, [field.key]: value }))}
              />
            ),
          )}
          <p className="text-xs text-ink-muted sm:col-span-2">
            Subjects taught (from the class-subject-teacher mapping):{" "}
            {taught.length === 0
              ? "none yet"
              : taught.map((item) => `${item.class} ${item.subject}`).join(", ")}
          </p>
          {formError && (
            <p role="alert" className="text-sm text-alert sm:col-span-2">
              {formError}
            </p>
          )}
        </form>
      )}
    </Modal>
  );
}
