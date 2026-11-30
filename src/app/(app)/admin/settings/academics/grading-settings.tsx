"use client";

import { useEffect, useState } from "react";
import { Plus, Trash2 } from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { controlClass } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import {
  bandForCgpa,
  bandForPercent,
  checkBands,
  sortBands,
  type Band,
} from "@/modules/grading/bands";
import {
  EXTRA_COMPONENTS,
  GRADING_SETTINGS,
  type ExtraComponent,
  type GradingConfig,
  type GradingSettings,
} from "@/modules/grading/settings";

type BandDraft = Record<"min" | "max" | "grade" | "gp" | "division" | "remark", string>;

const toDraft = (bands: readonly Band[]): BandDraft[] =>
  sortBands(bands).map((band) => ({
    min: String(band.min_percent),
    max: String(band.max_percent),
    grade: band.grade,
    gp: String(band.grade_point),
    division: band.division,
    remark: band.remark ?? "",
  }));
const num = (text: string) => (text.trim() === "" ? Number.NaN : Number(text));
const fromDraft = (rows: readonly BandDraft[]): Band[] =>
  rows.map((row) => ({
    min_percent: num(row.min),
    max_percent: num(row.max),
    grade: row.grade.trim(),
    grade_point: num(row.gp),
    division: row.division.trim(),
    remark: row.remark.trim() || null,
  }));
const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

/** Settings > Academics: result options, extra components and the grading band table. */
export function GradingSettingsPage() {
  const toast = useToast();
  const [config, setConfig] = useState<GradingConfig | null>(null);
  const [settings, setSettings] = useState<GradingSettings | null>(null);
  const [rows, setRows] = useState<BandDraft[]>([]);
  const [loadError, setLoadError] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [resetOpen, setResetOpen] = useState(false);

  const load = (data: GradingConfig) => {
    setConfig(data);
    setSettings(data.settings);
    setRows(toDraft(data.bands));
  };
  useEffect(() => {
    apiFetch<{ data: GradingConfig }>("/api/v1/grading")
      .then((body) => load(body.data))
      .catch(() => setLoadError(true));
  }, []);

  if (!config || !settings) {
    return (
      <p className="text-sm text-ink-muted">
        {loadError ? "Could not load the academic settings. Reload the page." : "Loading…"}
      </p>
    );
  }

  const bands = fromDraft(rows);
  const problems = checkBands(bands);
  const settingsChanged = !same(settings, config.settings);
  const bandsChanged = !same(toDraft(config.bands), rows);

  async function save() {
    setSaving(true);
    setError(null);
    try {
      const body = await apiFetch<{ data: GradingConfig }>("/api/v1/grading", {
        method: "PUT",
        json: {
          ...(settingsChanged ? { settings } : {}),
          ...(bandsChanged ? { bands } : {}),
        },
      });
      load(body.data);
      toast.show("Academic settings saved.");
    } catch (cause) {
      setError(
        cause instanceof ApiError
          ? (cause.details[0]?.issue ?? cause.message)
          : "Could not save. Try again.",
      );
    } finally {
      setSaving(false);
    }
  }

  const updateRow = (index: number, patch: Partial<BandDraft>) =>
    setRows((list) => list.map((row, i) => (i === index ? { ...row, ...patch } : row)));

  return (
    <div className="flex max-w-4xl flex-col gap-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Academic settings</h1>
        <Button
          onClick={save}
          loading={saving}
          disabled={(!settingsChanged && !bandsChanged) || problems.length > 0}
          disabledReason={problems.length > 0 ? "Fix the band table first." : undefined}
        >
          Save
        </Button>
      </div>
      <p className="text-sm text-ink-muted">
        Changes apply to results calculated from now on. A published result keeps its numbers until
        it is published again.
      </p>
      {error && <p className="text-sm text-alert">{error}</p>}

      <fieldset className="rounded border border-line bg-surface p-4">
        <legend className="px-1 text-lg font-medium">Results</legend>
        <div className="flex flex-col divide-y divide-line">
          {GRADING_SETTINGS.map((def) => (
            <div
              key={def.key}
              className="flex flex-col gap-2 py-3 sm:flex-row sm:items-start sm:justify-between"
            >
              <div className="sm:max-w-md">
                <div className="text-sm font-medium">{def.label}</div>
                <p className="text-xs text-ink-muted">{def.help}</p>
              </div>
              <SettingControl
                def={def}
                settings={settings}
                onChange={(patch) => setSettings({ ...settings, ...patch })}
              />
            </div>
          ))}
        </div>
      </fieldset>

      <fieldset className="rounded border border-line bg-surface p-4">
        <legend className="px-1 text-lg font-medium">Grading bands</legend>
        <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
          <p className="text-xs text-ink-muted">
            Bands must cover 0 to 100 with no gaps or overlaps: each Min is the Max below plus 0.01.
          </p>
          <div className="flex items-center gap-2">
            {config.bands_are_default && !bandsChanged && <Badge>Defaults</Badge>}
            <Button
              variant="secondary"
              size="sm"
              disabled={config.bands_are_default}
              onClick={() => setResetOpen(true)}
            >
              Reset to defaults
            </Button>
          </div>
        </div>
        <div className="overflow-x-auto">
          <table className="w-full min-w-max text-sm">
            <caption className="sr-only">Grading bands, highest first</caption>
            <thead>
              <tr className="text-left text-ink-muted">
                {["Min %", "Max %", "Grade", "Grade point", "Division", "Remark"].map((head) => (
                  <th key={head} className="py-1 pr-2 font-medium">
                    {head}
                  </th>
                ))}
                <th>
                  <span className="sr-only">Remove</span>
                </th>
              </tr>
            </thead>
            <tbody>
              {rows.map((row, index) => (
                <tr key={index} className="border-t border-line">
                  {(["min", "max", "grade", "gp", "division", "remark"] as const).map((key) => (
                    <td key={key} className="py-1 pr-2">
                      <input
                        aria-label={`Row ${index + 1} ${key}`}
                        inputMode={
                          key === "min" || key === "max" || key === "gp" ? "decimal" : undefined
                        }
                        className={`${controlClass(false)} ${
                          key === "division" || key === "remark" ? "w-36" : "w-20"
                        }`}
                        value={row[key]}
                        maxLength={key === "remark" ? 60 : key === "division" ? 30 : 10}
                        onChange={(event) => updateRow(index, { [key]: event.target.value })}
                      />
                    </td>
                  ))}
                  <td className="py-1 text-right">
                    <Button
                      variant="ghost"
                      size="icon"
                      aria-label={`Remove row ${index + 1}`}
                      disabled={rows.length === 1}
                      onClick={() => setRows((list) => list.filter((_, i) => i !== index))}
                    >
                      <Trash2 className="size-4" aria-hidden />
                    </Button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <div className="mt-2 flex flex-wrap items-center gap-2">
          <Button
            variant="secondary"
            size="sm"
            disabled={rows.length >= 20}
            onClick={() =>
              setRows((list) => [
                ...list,
                { min: "", max: "", grade: "", gp: "", division: "", remark: "" },
              ])
            }
          >
            <Plus className="size-4" aria-hidden />
            Add band
          </Button>
        </div>
        {problems.length > 0 && (
          <ul className="mt-2 list-disc pl-5 text-sm text-alert" aria-live="polite">
            {problems.map((problem) => (
              <li key={problem}>{problem}</li>
            ))}
          </ul>
        )}
      </fieldset>

      <Preview bands={problems.length === 0 ? bands : null} />

      <ConfirmDialog
        open={resetOpen}
        title="Reset to defaults"
        summary="Replace the band table with the default bands (A+ 90-100 down to NG 0-39.99)?"
        confirmLabel="Reset"
        onCancel={() => setResetOpen(false)}
        onConfirm={async () => {
          try {
            const body = await apiFetch<{ data: GradingConfig }>("/api/v1/grading/reset-bands", {
              method: "POST",
            });
            load(body.data);
            setResetOpen(false);
            toast.show("Bands reset to defaults.");
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not reset.");
          }
        }}
      />
    </div>
  );
}

/** Live check of the draft bands: a percentage and a CGPA give grade, GP and division. */
function Preview({ bands }: { bands: Band[] | null }) {
  const [percent, setPercent] = useState("91.91");
  const [cgpa, setCgpa] = useState("3.90");
  const p = num(percent);
  const c = num(cgpa);
  const byPercent = bands && p >= 0 && p <= 100 ? bandForPercent(bands, p) : null;
  const byCgpa = bands && c >= 0 && c <= 10 ? bandForCgpa(bands, c) : null;
  return (
    <section className="rounded border border-line bg-surface p-4" aria-live="polite">
      <h2 className="mb-2 text-lg font-medium">Preview</h2>
      {!bands && <p className="text-sm text-ink-muted">Fix the band table to see the preview.</p>}
      <div className="flex flex-wrap items-end gap-6">
        <div className="flex flex-col gap-1">
          <Input
            label="Percentage"
            inputMode="decimal"
            value={percent}
            onChange={(event) => setPercent(event.target.value)}
            className="w-32"
          />
          <p className="text-sm" data-testid="preview-percent">
            {byPercent
              ? `Grade ${byPercent.grade} · GP ${byPercent.grade_point.toFixed(2)} · ${byPercent.division}${
                  byPercent.remark ? ` · ${byPercent.remark}` : ""
                }`
              : "—"}
          </p>
        </div>
        <div className="flex flex-col gap-1">
          <Input
            label="CGPA"
            inputMode="decimal"
            value={cgpa}
            onChange={(event) => setCgpa(event.target.value)}
            className="w-32"
          />
          <p className="text-sm" data-testid="preview-cgpa">
            {byCgpa ? `Overall grade ${byCgpa.grade}` : "—"}
          </p>
        </div>
      </div>
    </section>
  );
}

function SettingControl({
  def,
  settings,
  onChange,
}: {
  def: (typeof GRADING_SETTINGS)[number];
  settings: GradingSettings;
  onChange: (patch: Partial<GradingSettings>) => void;
}) {
  if (def.kind === "boolean") {
    const value = settings[def.key as "combine_theory_practical"];
    return (
      <label className="flex items-center gap-2 text-sm">
        <input
          type="checkbox"
          className="size-4 accent-primary"
          checked={value}
          aria-label={def.label}
          onChange={(event) => onChange({ [def.key]: event.target.checked })}
        />
        {value ? "On" : "Off"}
      </label>
    );
  }
  if (def.kind === "components") {
    const list = settings.extra_components;
    const toggle = (value: ExtraComponent) =>
      onChange({
        extra_components: list.includes(value)
          ? list.filter((item) => item !== value)
          : [...list, value],
      });
    return (
      <div className="flex flex-wrap gap-x-3 gap-y-1" role="group" aria-label={def.label}>
        {EXTRA_COMPONENTS.map((item) => (
          <label key={item.value} className="flex items-center gap-1 text-sm">
            <input
              type="checkbox"
              className="size-4 accent-primary"
              checked={list.includes(item.value)}
              onChange={() => toggle(item.value)}
            />
            {item.label}
          </label>
        ))}
      </div>
    );
  }
  const value = String(settings[def.key as keyof GradingSettings]);
  return (
    <select
      aria-label={def.label}
      className={`${controlClass(false)} sm:w-72`}
      value={value}
      onChange={(event) => onChange({ [def.key]: event.target.value } as Partial<GradingSettings>)}
    >
      {def.options.map((option) => (
        <option key={option.value} value={option.value}>
          {option.label}
        </option>
      ))}
    </select>
  );
}
