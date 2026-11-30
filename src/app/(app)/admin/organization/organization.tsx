"use client";

import { useEffect, useState, type FormEvent } from "react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { ConfiguredInput } from "@/components/form-config/configured-input";
import { Button } from "@/components/ui/button";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import type { ScreenConfig } from "@/modules/form-config/field-config";
import type { ImageKind } from "@/modules/organization/schemas";
import { ImageField } from "@/components/form-config/image-field";
import { YearsPanel } from "./years-panel";

type Profile = Record<string, string | null> & {
  imageUrls?: Record<string, string>;
  config: ScreenConfig;
};

const IMAGE_KIND: Record<string, ImageKind> = {
  logo_path: "logo",
  stamp_path: "stamp",
  signature_path: "signature",
};

/** Organization (T1.4): school profile and years. Owner edits; Manager views. */
export function Organization({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const [profile, setProfile] = useState<Profile | null>(null);
  const [loadError, setLoadError] = useState(false);
  const [values, setValues] = useState<Record<string, string>>({});
  const [previews, setPreviews] = useState<Record<string, string | null>>({});
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [saving, setSaving] = useState(false);
  const [version, setVersion] = useState(0);

  useEffect(() => {
    apiFetch<{ data: Profile }>("/api/v1/school")
      .then((body) => {
        setProfile(body.data);
        const fields = body.data.config.fields.filter((field) => field.enabled);
        setValues(
          Object.fromEntries(fields.map((field) => [field.key, body.data[field.key] ?? ""])),
        );
        setPreviews({ ...(body.data.imageUrls ?? {}) });
        setLoadError(false);
      })
      .catch(() => setLoadError(true));
  }, [version]);

  if (!profile) {
    return loadError ? (
      <Button variant="secondary" onClick={() => setVersion((value) => value + 1)}>
        Could not load the school profile. Try again
      </Button>
    ) : (
      <p className="text-sm text-ink-muted">Loading…</p>
    );
  }

  const visible = profile.config.fields.filter((field) => field.enabled);

  async function save(event: FormEvent) {
    event.preventDefault();
    if (!profile) return;
    setSaving(true);
    setErrors({});
    // Only changed fields are sent; hidden ones never (their data stays, D-045).
    const changes = Object.fromEntries(
      visible
        .filter((field) => (values[field.key] ?? "") !== (profile[field.key] ?? ""))
        .map((field) => [field.key, values[field.key] ?? ""]),
    );
    if (Object.keys(changes).length === 0) {
      setSaving(false);
      toast.show("Nothing to save.");
      return;
    }
    try {
      await apiFetch("/api/v1/school", { method: "PATCH", json: changes });
      toast.show("School profile saved.");
      setVersion((value) => value + 1);
    } catch (cause) {
      if (cause instanceof ApiError && cause.details.length > 0) {
        setErrors(Object.fromEntries(cause.details.map((detail) => [detail.path, detail.issue])));
      }
      toast.show(cause instanceof ApiError ? cause.message : "Could not save. Try again.", "alert");
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="flex max-w-4xl flex-col gap-6">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Organization</h1>
        {canEdit && (
          <ConfigureFields
            config={profile.config}
            onSaved={() => setVersion((value) => value + 1)}
          />
        )}
      </div>

      <form
        onSubmit={save}
        className="grid gap-3 rounded border border-line bg-surface p-4 sm:grid-cols-2"
        noValidate
      >
        <h2 className="text-lg font-medium sm:col-span-2">School profile</h2>
        {visible.map((field) =>
          field.type === "image" ? (
            <ImageField
              key={field.key}
              label={field.label}
              uploadEndpoint="/api/v1/school/images"
              uploadBody={{ kind: IMAGE_KIND[field.key]! }}
              previewUrl={previews[field.key] ?? null}
              disabled={!canEdit}
              onUploaded={(path, localUrl) => {
                setValues((current) => ({ ...current, [field.key]: path }));
                setPreviews((current) => ({ ...current, [field.key]: localUrl }));
              }}
              onCleared={() => {
                setValues((current) => ({ ...current, [field.key]: "" }));
                setPreviews((current) => ({ ...current, [field.key]: null }));
              }}
            />
          ) : (
            <fieldset key={field.key} disabled={!canEdit} className="contents">
              <ConfiguredInput
                field={field}
                value={values[field.key] ?? ""}
                error={errors[field.key]}
                onChange={(value) => setValues((current) => ({ ...current, [field.key]: value }))}
              />
            </fieldset>
          ),
        )}
        {canEdit && (
          <div className="sm:col-span-2">
            <Button type="submit" loading={saving}>
              Save profile
            </Button>
          </div>
        )}
      </form>

      <YearsPanel kind="fiscal" canEdit={canEdit} />
      <YearsPanel kind="academic" canEdit={canEdit} />
    </div>
  );
}
