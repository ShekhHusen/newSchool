"use client";

import { useEffect, useState, type ReactNode } from "react";
import { Plus, Trash2 } from "lucide-react";
import { Button } from "@/components/ui/button";
import { controlClass } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { ApiError } from "@/lib/api-fetch";
import { fullTotal, type ComponentMarks } from "@/modules/grading/components";
import { componentLabel, type Component } from "@/modules/grading/settings";

type Draft = { component: Component; full: string; pass: string };
export type MarksSetupValue = { credit_hours: number | null; components: ComponentMarks[] };

const toDraft = (rows: readonly ComponentMarks[]): Draft[] =>
  rows.map((row) => ({
    component: row.component,
    full: String(row.full_marks),
    pass: String(row.pass_marks),
  }));
const num = (text: string) => (text.trim() === "" ? Number.NaN : Number(text));

/**
 * Full and pass marks per component plus one credit-hour value for one subject row
 * (GRADING §3 rule 2). Used for class subjects (T3.1) and exam Marks Setup (T3.2).
 * The server validates again; its message is shown on a refused save.
 */
export function MarksSetupDialog({
  open,
  title,
  value,
  allowed,
  onClose,
  onSave,
  children,
}: {
  open: boolean;
  title: string;
  value: MarksSetupValue;
  /** Components that may be added (base three plus the switched-on extras). */
  allowed: readonly Component[];
  onClose: () => void;
  onSave: (value: MarksSetupValue) => Promise<void>;
  /** Extra fields rendered above the table (e.g. the paper date of an exam). */
  children?: ReactNode;
}) {
  const [rows, setRows] = useState<Draft[]>([]);
  const [credit, setCredit] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!open) return;
    setRows(toDraft(value.components));
    setCredit(value.credit_hours === null ? "" : String(value.credit_hours));
    setError(null);
  }, [open, value]);

  const unused = allowed.filter((item) => !rows.some((row) => row.component === item));
  const parsed: ComponentMarks[] = rows.map((row) => ({
    component: row.component,
    full_marks: num(row.full),
    pass_marks: num(row.pass),
  }));
  const valid = parsed.every(
    (row) => row.full_marks > 0 && row.pass_marks >= 0 && row.pass_marks <= row.full_marks,
  );

  async function save() {
    setError(null);
    if (rows.length === 0) return setError("Add at least one component.");
    if (!valid)
      return setError("Each row needs full marks above 0 and pass marks up to the full marks.");
    const creditValue = credit.trim() === "" ? null : Number(credit);
    if (creditValue !== null && !(creditValue >= 0 && creditValue <= 99)) {
      return setError("Credit hours must be from 0 to 99.");
    }
    setSaving(true);
    try {
      await onSave({ credit_hours: creditValue, components: parsed });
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

  const update = (index: number, patch: Partial<Draft>) =>
    setRows((list) => list.map((row, i) => (i === index ? { ...row, ...patch } : row)));

  return (
    <Modal
      open={open}
      onClose={onClose}
      title={title}
      dismissible={!saving}
      size="lg"
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button onClick={save} loading={saving}>
            Save
          </Button>
        </>
      }
    >
      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-end gap-3">
          <Input
            label="Credit hours"
            inputMode="decimal"
            value={credit}
            onChange={(event) => setCredit(event.target.value)}
            className="w-32"
            hint="One value for this subject row."
          />
          {children}
        </div>
        <table className="w-full text-sm">
          <caption className="sr-only">Marks per component</caption>
          <thead>
            <tr className="text-left text-ink-muted">
              <th className="py-1 font-medium">Component</th>
              <th className="py-1 font-medium">Full marks</th>
              <th className="py-1 font-medium">Pass marks</th>
              <th className="py-1">
                <span className="sr-only">Remove</span>
              </th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row, index) => (
              <tr key={row.component} className="border-t border-line">
                <td className="py-1 pr-2">{componentLabel(row.component)}</td>
                <td className="py-1 pr-2">
                  <input
                    aria-label={`${componentLabel(row.component)} full marks`}
                    inputMode="decimal"
                    className={`${controlClass(!(num(row.full) > 0))} w-24`}
                    value={row.full}
                    onChange={(event) => update(index, { full: event.target.value })}
                  />
                </td>
                <td className="py-1 pr-2">
                  <input
                    aria-label={`${componentLabel(row.component)} pass marks`}
                    inputMode="decimal"
                    className={`${controlClass(
                      !(num(row.pass) >= 0 && num(row.pass) <= num(row.full)),
                    )} w-24`}
                    value={row.pass}
                    onChange={(event) => update(index, { pass: event.target.value })}
                  />
                </td>
                <td className="py-1 text-right">
                  <Button
                    variant="ghost"
                    size="icon"
                    aria-label={`Remove ${componentLabel(row.component)}`}
                    onClick={() => setRows((list) => list.filter((_, i) => i !== index))}
                  >
                    <Trash2 className="size-4" aria-hidden />
                  </Button>
                </td>
              </tr>
            ))}
          </tbody>
          <tfoot>
            <tr className="border-t border-line-strong">
              <td className="py-1 font-medium">Total</td>
              <td className="py-1 font-medium">{valid ? fullTotal(parsed) : "—"}</td>
              <td colSpan={2} />
            </tr>
          </tfoot>
        </table>
        {unused.length > 0 && (
          <div className="flex flex-wrap gap-2">
            {unused.map((item) => (
              <Button
                key={item}
                variant="secondary"
                size="sm"
                onClick={() =>
                  setRows((list) => [...list, { component: item, full: "", pass: "" }])
                }
              >
                <Plus className="size-4" aria-hidden />
                {componentLabel(item)}
              </Button>
            ))}
          </div>
        )}
        <p className="text-xs text-ink-muted">
          Each component must reach its own pass marks unless Settings &gt; Academics combines
          theory and practical.
        </p>
        {error && <p className="text-sm text-alert">{error}</p>}
      </div>
    </Modal>
  );
}
