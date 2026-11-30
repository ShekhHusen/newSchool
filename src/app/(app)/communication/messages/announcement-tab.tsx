"use client";

import { useEffect, useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { controlClass } from "@/components/ui/field";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { sectionsOf, useClassOptions } from "@/app/(app)/people/students/use-class-options";
import { SMS_DISABLED_MESSAGE } from "@/modules/sms/schemas";
import { MAX_SEGMENTS, smsLength } from "@/modules/sms/segments";

type Kind = "guardians" | "class" | "section" | "staff";
type Preview = {
  label: string;
  people: number;
  numbers: number;
  shared: number;
  opted_out: number;
  no_mobile: number;
  will_send: number;
};

const KINDS = [
  { value: "guardians", label: "All guardians" },
  { value: "class", label: "Guardians of a class" },
  { value: "section", label: "Guardians of a section" },
  { value: "staff", label: "All staff" },
];

/** Pick the audience, see the count, write the text (SMS parts), confirm, queue. */
export function AnnouncementTab({ enabled }: { enabled: boolean }) {
  const toast = useToast();
  const textId = useId();
  const classes = useClassOptions();
  const [kind, setKind] = useState<Kind>("guardians");
  const [classId, setClassId] = useState("");
  const [sectionId, setSectionId] = useState("");
  const [text, setText] = useState("");
  const [preview, setPreview] = useState<Preview | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [confirm, setConfirm] = useState(false);
  const [key, setKey] = useState(newIdempotencyKey);
  const length = smsLength(text.trim());
  const ready =
    kind === "guardians" || kind === "staff" || (classId && (kind === "class" || sectionId));
  const query = new URLSearchParams({ kind, classId, sectionId }).toString();

  useEffect(() => {
    setPreview(null);
    if (!ready) return;
    apiFetch<{ data: Preview }>(`/api/v1/messages/announcements/preview?${query}`)
      .then((body) => setPreview(body.data))
      .catch((cause) => setError(cause instanceof ApiError ? cause.message : "Could not count."));
  }, [query, ready]);

  async function send() {
    try {
      const body = await apiFetch<{ data: { queued: number; repeated: boolean } }>(
        "/api/v1/messages/announcements",
        {
          method: "POST",
          idempotencyKey: key,
          json: { audience: { kind, classId, sectionId }, text: text.trim() },
        },
      );
      toast.show(`${body.data.queued} SMS queued. See History for the status.`);
      setText("");
      setKey(newIdempotencyKey());
      setError(null);
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not queue the announcement.");
    } finally {
      setConfirm(false);
    }
  }

  const tooLong = length.segments > MAX_SEGMENTS;
  const canSend =
    enabled && ready && preview && preview.will_send > 0 && length.units > 0 && !tooLong;

  return (
    <section className="flex max-w-3xl flex-col gap-3">
      <div className="grid gap-2 sm:grid-cols-3">
        <Select
          label="Send to"
          value={kind}
          onChange={(event) => setKind(event.target.value as Kind)}
          options={KINDS}
        />
        {(kind === "class" || kind === "section") && (
          <Select
            label="Class"
            value={classId}
            placeholder="Choose"
            onChange={(event) => {
              setClassId(event.target.value);
              setSectionId("");
            }}
            options={classes}
          />
        )}
        {kind === "section" && (
          <Select
            label="Section"
            value={sectionId}
            placeholder="Choose"
            onChange={(event) => setSectionId(event.target.value)}
            options={sectionsOf(classes, classId)}
          />
        )}
      </div>
      {preview && (
        <p className="text-sm">
          {preview.label}: <span className="font-medium">{preview.will_send} SMS</span> will be sent
          ({preview.people} people, {preview.numbers} numbers; {preview.shared} share a number and
          get it once, {preview.opted_out} on the do-not-SMS list skipped, {preview.no_mobile}{" "}
          without a mobile number).
        </p>
      )}
      <label htmlFor={textId} className="text-sm font-medium">
        Message
      </label>
      <textarea
        id={textId}
        rows={5}
        maxLength={1000}
        value={text}
        onChange={(event) => setText(event.target.value)}
        className={`${controlClass(tooLong)} h-auto py-2`}
      />
      <p className={tooLong ? "text-sm text-alert" : "text-sm text-ink-muted"}>
        {length.units} characters · {length.segments} SMS part{length.segments === 1 ? "" : "s"} ·{" "}
        {length.remaining} left in this part ·{" "}
        {length.encoding === "GSM-7" ? "plain text" : "Unicode (70 per SMS)"}
        {tooLong ? ` · at most ${MAX_SEGMENTS} parts` : ""}
      </p>
      {error && <p className="text-sm text-alert">{error}</p>}
      <div>
        <Button
          onClick={() => setConfirm(true)}
          disabled={!canSend}
          disabledReason={
            enabled ? "Choose who gets it and write the message." : SMS_DISABLED_MESSAGE
          }
        >
          Send announcement
        </Button>
      </div>
      <ConfirmDialog
        open={confirm}
        title="Send this announcement?"
        summary={`${preview?.will_send ?? 0} SMS to ${preview?.label ?? ""}, ${length.segments} part${
          length.segments === 1 ? "" : "s"
        } each. This cannot be stopped once sent.`}
        confirmLabel="Send"
        tone="primary"
        onConfirm={send}
        onCancel={() => setConfirm(false)}
      />
    </section>
  );
}
