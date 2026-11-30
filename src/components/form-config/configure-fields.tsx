"use client";

import { useState } from "react";
import { Lock, SlidersHorizontal } from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import type { ConfiguredField, ScreenConfig } from "@/modules/form-config/field-config";

type Draft = Record<string, { enabled: boolean; required: boolean }>;

const toDraft = (fields: readonly ConfiguredField[]): Draft =>
  Object.fromEntries(
    fields.map((field) => [field.key, { enabled: field.enabled, required: field.required }]),
  );

/**
 * Configure button and modal (D-045, ARCHITECTURE §20): one row per field with Show
 * and Required. Core fields are locked on. Hidden fields keep their data. Shown only
 * to roles that may configure this screen; the server checks again.
 */
export function ConfigureFields({
  config,
  onSaved,
}: {
  config: ScreenConfig;
  onSaved: (config: ScreenConfig) => void;
}) {
  const toast = useToast();
  const [open, setOpen] = useState(false);
  const [draft, setDraft] = useState<Draft>(() => toDraft(config.fields));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  if (!config.canConfigure) return null;

  const optional = config.fields.filter((field) => !field.core);
  const changed = optional.some(
    (field) =>
      draft[field.key]?.enabled !== field.enabled || draft[field.key]?.required !== field.required,
  );

  function set(key: string, patch: Partial<Draft[string]>) {
    setDraft((current) => {
      const next = { ...current[key]!, ...patch };
      if (!next.enabled) next.required = false;
      return { ...current, [key]: next };
    });
  }

  async function save() {
    setSaving(true);
    setError(null);
    try {
      const body = await apiFetch<{ data: ScreenConfig }>(`/api/v1/form-config/${config.screen}`, {
        method: "PUT",
        json: { fields: optional.map((field) => ({ key: field.key, ...draft[field.key]! })) },
      });
      onSaved(body.data);
      setOpen(false);
      toast.show("Field settings saved.");
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <>
      <Button
        variant="secondary"
        size="sm"
        onClick={() => {
          setDraft(toDraft(config.fields));
          setError(null);
          setOpen(true);
        }}
      >
        <SlidersHorizontal className="size-4" aria-hidden />
        Configure
      </Button>
      <Modal
        open={open}
        onClose={() => setOpen(false)}
        dismissible={!saving}
        title={`Configure fields · ${config.label}`}
        footer={
          <>
            <Button variant="secondary" onClick={() => setOpen(false)} disabled={saving}>
              Cancel
            </Button>
            <Button onClick={save} loading={saving} disabled={!changed}>
              Save
            </Button>
          </>
        }
      >
        <p className="mb-3 text-sm text-ink-muted">
          Hidden fields disappear from the form and the list for everyone in the school. Their saved
          data is kept and comes back when shown again.
        </p>
        <table className="w-full text-sm">
          <thead>
            <tr className="border-b border-line text-left text-ink-muted">
              <th className="py-2 font-medium">Field</th>
              <th className="w-16 py-2 text-center font-medium">Show</th>
              <th className="w-20 py-2 text-center font-medium">Required</th>
            </tr>
          </thead>
          <tbody>
            {config.fields.map((field) => {
              const row = draft[field.key]!;
              return (
                <tr key={field.key} className="border-b border-line">
                  <td className="py-2">
                    <span className="mr-2">{field.label}</span>
                    {field.core && (
                      <Badge>
                        <Lock className="mr-1 size-3" aria-hidden />
                        Core
                      </Badge>
                    )}
                  </td>
                  <td className="py-2 text-center">
                    <input
                      type="checkbox"
                      className="size-4 accent-primary"
                      aria-label={`Show ${field.label}`}
                      checked={row.enabled}
                      disabled={field.core || saving}
                      onChange={(event) => set(field.key, { enabled: event.target.checked })}
                    />
                  </td>
                  <td className="py-2 text-center">
                    <input
                      type="checkbox"
                      className="size-4 accent-primary"
                      aria-label={`${field.label} required`}
                      checked={row.required}
                      disabled={field.core || !row.enabled || saving}
                      onChange={(event) => set(field.key, { required: event.target.checked })}
                    />
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
        {error && (
          <p role="alert" className="mt-3 text-sm text-alert">
            {error}
          </p>
        )}
      </Modal>
    </>
  );
}
