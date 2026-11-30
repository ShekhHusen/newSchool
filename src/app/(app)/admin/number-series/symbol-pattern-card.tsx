"use client";

import { useEffect, useState } from "react";
import { ArrowDown, ArrowUp, Plus, Trash2 } from "lucide-react";
import { Button } from "@/components/ui/button";
import { controlClass } from "@/components/ui/field";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import type { GradingConfig } from "@/modules/grading/settings";
import {
  DEFAULT_SYMBOL_PATTERN,
  TOKEN_LABEL,
  formatSymbolNo,
  symbolPatternSchema,
  type SymbolToken,
} from "@/modules/grading/symbol";

const NEW_TOKEN: Record<SymbolToken["type"], SymbolToken> = {
  year: { type: "year" },
  month: { type: "month" },
  day: { type: "day" },
  class_code: { type: "class_code" },
  roll: { type: "roll", digits: 3 },
  serial: { type: "serial", digits: 4 },
  text: { type: "text", value: "-" },
};
// Fake sample for the preview: year 2083, exam from Mangsir 5, class code 05, roll 7.
const SAMPLE = { yearBs: 2083, month: 8, day: 5, classCode: "05", roll: 7, serial: 1 };

/**
 * Symbol number pattern (GRADING §6, D-107): token builder with a live preview.
 * Owner and Manager edit; numbers are generated per exam in T3.3.
 */
export function SymbolPatternCard() {
  const toast = useToast();
  const [saved, setSaved] = useState<SymbolToken[] | null>(null);
  const [tokens, setTokens] = useState<SymbolToken[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    apiFetch<{ data: GradingConfig }>("/api/v1/grading")
      .then((body) => {
        setSaved(body.data.symbol_pattern);
        setTokens(body.data.symbol_pattern);
      })
      .catch(() => setError("Could not load the symbol number pattern."));
  }, []);

  if (!saved) return error ? <p className="text-sm text-alert">{error}</p> : null;
  const check = symbolPatternSchema.safeParse(tokens);
  const changed = JSON.stringify(saved) !== JSON.stringify(tokens);
  const move = (index: number, by: number) =>
    setTokens((list) => {
      const next = [...list];
      const [item] = next.splice(index, 1);
      next.splice(index + by, 0, item!);
      return next;
    });
  const update = (index: number, token: SymbolToken) =>
    setTokens((list) => list.map((item, i) => (i === index ? token : item)));

  async function save() {
    setSaving(true);
    setError(null);
    try {
      const body = await apiFetch<{ data: GradingConfig }>("/api/v1/grading/symbol-pattern", {
        method: "PUT",
        json: { pattern: tokens },
      });
      setSaved(body.data.symbol_pattern);
      setTokens(body.data.symbol_pattern);
      toast.show("Symbol number pattern saved.");
    } catch (cause) {
      setError(
        cause instanceof ApiError ? (cause.details[0]?.issue ?? cause.message) : "Could not save.",
      );
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className="flex flex-col gap-3 rounded border border-line bg-surface p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-lg font-medium">Symbol number pattern (exams)</h2>
        <div className="flex gap-2">
          <Button variant="secondary" size="sm" onClick={() => setTokens(DEFAULT_SYMBOL_PATTERN)}>
            Use default
          </Button>
          <Button size="sm" onClick={save} loading={saving} disabled={!changed || !check.success}>
            Save pattern
          </Button>
        </div>
      </div>
      <ol className="flex flex-col gap-2">
        {tokens.map((token, index) => (
          <li key={index} className="flex flex-wrap items-center gap-2 text-sm">
            <span className="w-56">{TOKEN_LABEL[token.type]}</span>
            {(token.type === "roll" || token.type === "serial") && (
              <select
                aria-label={`${TOKEN_LABEL[token.type]} digits`}
                className={`${controlClass(false)} w-28`}
                value={token.digits}
                onChange={(event) =>
                  update(index, { ...token, digits: Number(event.target.value) })
                }
              >
                {[1, 2, 3, 4, 5, 6].map((n) => (
                  <option key={n} value={n}>
                    {n} digit{n === 1 ? "" : "s"}
                  </option>
                ))}
              </select>
            )}
            {token.type === "text" && (
              <input
                aria-label="Fixed text"
                maxLength={10}
                className={`${controlClass(false)} w-28`}
                value={token.value}
                onChange={(event) => update(index, { ...token, value: event.target.value })}
              />
            )}
            <Button
              variant="ghost"
              size="icon"
              aria-label="Move up"
              disabled={index === 0}
              onClick={() => move(index, -1)}
            >
              <ArrowUp className="size-4" aria-hidden />
            </Button>
            <Button
              variant="ghost"
              size="icon"
              aria-label="Move down"
              disabled={index === tokens.length - 1}
              onClick={() => move(index, 1)}
            >
              <ArrowDown className="size-4" aria-hidden />
            </Button>
            <Button
              variant="ghost"
              size="icon"
              aria-label={`Remove ${TOKEN_LABEL[token.type]}`}
              onClick={() => setTokens((list) => list.filter((_, i) => i !== index))}
            >
              <Trash2 className="size-4" aria-hidden />
            </Button>
          </li>
        ))}
      </ol>
      <div className="flex flex-wrap gap-2">
        {(Object.keys(NEW_TOKEN) as SymbolToken["type"][]).map((type) => (
          <Button
            key={type}
            variant="secondary"
            size="sm"
            disabled={tokens.length >= 10}
            onClick={() => setTokens((list) => [...list, NEW_TOKEN[type]])}
          >
            <Plus className="size-4" aria-hidden />
            {TOKEN_LABEL[type]}
          </Button>
        ))}
      </div>
      <p className="text-sm">
        Preview (year 2083, exam from Mangsir 5, class code 05, roll 7):{" "}
        <span className="font-medium">{check.success ? formatSymbolNo(tokens, SAMPLE) : "—"}</span>
      </p>
      {!check.success && (
        <p className="text-sm text-alert">{check.error.issues[0]?.message ?? "Fix the pattern."}</p>
      )}
      {error && <p className="text-sm text-alert">{error}</p>}
      <p className="text-xs text-ink-muted">
        Symbol numbers are made per student per exam when roll numbers are fixed, stay unique in the
        exam and can be edited by hand. The school confirms this pattern before first use.
      </p>
    </section>
  );
}
