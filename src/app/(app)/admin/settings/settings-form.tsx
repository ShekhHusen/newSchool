"use client";

import { useEffect, useState, type FormEvent } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { controlClass } from "@/components/ui/field";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { WEEKDAYS, type SettingDef, type SettingGroup } from "@/config/settings";

type Row = SettingDef & { value: unknown; isDefault: boolean };
type Body = { groups: { key: SettingGroup; label: string }[]; settings: Row[] };

const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

/** One Settings area grouped by topic (ARCHITECTURE §13). Saves only what changed. */
export function SettingsForm({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const [body, setBody] = useState<Body | null>(null);
  const [draft, setDraft] = useState<Record<string, unknown>>({});
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [saving, setSaving] = useState(false);
  const [loadError, setLoadError] = useState(false);

  const load = (data: Body) => {
    setBody(data);
    setDraft(Object.fromEntries(data.settings.map((row) => [row.key, row.value])));
  };

  useEffect(() => {
    apiFetch<{ data: Body }>("/api/v1/settings")
      .then((result) => load(result.data))
      .catch(() => setLoadError(true));
  }, []);

  if (!body) {
    return (
      <p className="text-sm text-ink-muted">
        {loadError ? "Could not load the settings. Reload the page." : "Loading…"}
      </p>
    );
  }

  const changes = body.settings
    .filter((row) => !same(draft[row.key], row.value))
    .map((row) => ({ key: row.key, value: draft[row.key] }));

  async function save(event: FormEvent) {
    event.preventDefault();
    setSaving(true);
    setErrors({});
    try {
      const result = await apiFetch<{ data: Body & { changed: number } }>("/api/v1/settings", {
        method: "PUT",
        json: { changes },
      });
      load(result.data);
      toast.show(`${result.data.changed} setting${result.data.changed === 1 ? "" : "s"} saved.`);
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
    <form onSubmit={save} className="flex max-w-3xl flex-col gap-5" noValidate>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Settings</h1>
        {canEdit && (
          <Button type="submit" loading={saving} disabled={changes.length === 0}>
            Save {changes.length > 0 ? `(${changes.length})` : ""}
          </Button>
        )}
      </div>
      {!canEdit && <p className="text-sm text-ink-muted">View only. The Owner changes settings.</p>}
      {body.groups.map((group) => (
        <fieldset
          key={group.key}
          disabled={!canEdit}
          className="rounded border border-line bg-surface p-4"
        >
          <legend className="px-1 text-lg font-medium">{group.label}</legend>
          <div className="flex flex-col divide-y divide-line">
            {body.settings
              .filter((row) => row.group === group.key)
              .map((row) => (
                <div
                  key={row.key}
                  className="flex flex-col gap-2 py-3 sm:flex-row sm:items-start sm:justify-between"
                >
                  <div className="sm:max-w-md">
                    <div className="flex flex-wrap items-center gap-2 text-sm font-medium">
                      {row.label}
                      {row.money && <Badge tone="primary">Applies from the day saved</Badge>}
                    </div>
                    <p className="text-xs text-ink-muted">{row.help}</p>
                    {errors[row.key] && <p className="text-xs text-alert">{errors[row.key]}</p>}
                  </div>
                  <SettingControl
                    row={row}
                    value={draft[row.key]}
                    onChange={(value) => setDraft((d) => ({ ...d, [row.key]: value }))}
                  />
                </div>
              ))}
          </div>
        </fieldset>
      ))}
    </form>
  );
}

function SettingControl({
  row,
  value,
  onChange,
}: {
  row: Row;
  value: unknown;
  onChange: (value: unknown) => void;
}) {
  const label = row.label;
  switch (row.kind) {
    case "boolean":
      return (
        <label className="flex items-center gap-2 text-sm">
          <input
            type="checkbox"
            className="size-4 accent-primary"
            checked={value === true}
            onChange={(e) => onChange(e.target.checked)}
            aria-label={label}
          />
          {value === true ? "On" : "Off"}
        </label>
      );
    case "integer":
      return (
        <label className="flex items-center gap-2 text-sm text-ink-muted">
          <input
            type="number"
            inputMode="numeric"
            min={row.min}
            max={row.max}
            aria-label={label}
            className={`${controlClass(false)} w-24`}
            value={value === null || value === undefined ? "" : String(value)}
            placeholder={row.nullable ? "No limit" : undefined}
            onChange={(e) =>
              onChange(e.target.value === "" ? (row.nullable ? null : "") : Number(e.target.value))
            }
          />
          {row.unit}
        </label>
      );
    case "choice":
      return (
        <select
          aria-label={label}
          className={`${controlClass(false)} sm:w-64`}
          value={String(value)}
          onChange={(e) => {
            const option = row.options.find((item) => String(item.value) === e.target.value);
            if (option) onChange(option.value);
          }}
        >
          {row.options.map((option) => (
            <option key={String(option.value)} value={String(option.value)}>
              {option.label}
            </option>
          ))}
        </select>
      );
    case "weekdays": {
      const days = Array.isArray(value) ? (value as string[]) : [];
      return (
        <div className="flex flex-wrap gap-x-3 gap-y-1" role="group" aria-label={label}>
          {WEEKDAYS.map((day) => (
            <label key={day} className="flex items-center gap-1 text-sm">
              <input
                type="checkbox"
                className="size-4 accent-primary"
                checked={days.includes(day)}
                onChange={() =>
                  onChange(days.includes(day) ? days.filter((d) => d !== day) : [...days, day])
                }
              />
              {day[0]!.toUpperCase() + day.slice(1, 3)}
            </label>
          ))}
        </div>
      );
    }
  }
}
