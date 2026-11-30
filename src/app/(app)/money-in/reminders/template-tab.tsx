"use client";

import { useEffect, useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { controlClass } from "@/components/ui/field";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { todayAd } from "@/lib/dates-bs";
import { PLACEHOLDERS, renderReminder, type ReminderContext } from "@/modules/reminders/schemas";

const SAMPLE = { full_name: "Sample Student", due_paisa: 500000, due_date: todayAd() };

/** The school's WhatsApp text with placeholders and a live preview; O and A save. */
export function TemplateTab({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const textId = useId();
  const [context, setContext] = useState<ReminderContext | null>(null);
  const [text, setText] = useState("");
  const [confirm, setConfirm] = useState<"save" | "default" | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    apiFetch<{ data: ReminderContext }>("/api/v1/collection-reminders/template")
      .then((body) => {
        setContext(body.data);
        setText(body.data.template);
      })
      .catch(() => setError("Could not load the template."));
  }, []);

  async function save(template: string) {
    try {
      const body = await apiFetch<{ data: { template: string } }>(
        "/api/v1/collection-reminders/template",
        { method: "PUT", json: { template } },
      );
      setText(body.data.template);
      setContext((old) => (old ? { ...old, template: body.data.template } : old));
      setError(null);
      toast.show("Template saved.");
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save the template.");
    } finally {
      setConfirm(null);
    }
  }

  if (!context) return <p className="text-sm text-ink-muted">{error ?? "Loading…"}</p>;
  const school = { name: context.school_name, phone: context.school_phone };

  return (
    <section className="flex max-w-3xl flex-col gap-3">
      <label htmlFor={textId} className="text-sm font-medium">
        Message text
      </label>
      <textarea
        id={textId}
        rows={5}
        maxLength={1000}
        readOnly={!canEdit}
        value={text}
        onChange={(event) => setText(event.target.value)}
        className={`${controlClass(Boolean(error))} h-auto py-2`}
      />
      <p className="text-sm text-ink-muted">
        Placeholders: {PLACEHOLDERS.join(" ")}. Each message is filled with one student&apos;s own
        name, amount and due date only.{" "}
        {canEdit ? "" : "Only the Owner or Accountant can change it."}
      </p>
      {error && <p className="text-sm text-alert">{error}</p>}
      <div className="flex flex-col gap-1">
        <span className="text-sm font-medium">Preview (sample student)</span>
        <p className="whitespace-pre-wrap rounded border border-line bg-bg p-2 text-sm">
          {renderReminder(text, school, SAMPLE)}
        </p>
      </div>
      {canEdit && (
        <div className="flex flex-wrap gap-2">
          <Button onClick={() => setConfirm("save")} disabled={text.trim() === context.template}>
            Save template
          </Button>
          <Button variant="secondary" onClick={() => setConfirm("default")}>
            Use the default text
          </Button>
        </div>
      )}
      <ConfirmDialog
        open={confirm !== null}
        title={confirm === "default" ? "Use the default text?" : "Save the template?"}
        summary={
          confirm === "default"
            ? "Every new reminder will use the standard text."
            : "Every new reminder will use this text."
        }
        confirmLabel="Save"
        tone="primary"
        onConfirm={() => save(confirm === "default" ? "" : text)}
        onCancel={() => setConfirm(null)}
      />
    </section>
  );
}
