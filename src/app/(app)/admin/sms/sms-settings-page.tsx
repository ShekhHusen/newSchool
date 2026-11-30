"use client";

import { useEffect, useId, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { controlClass } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import {
  PROVIDERS,
  TEMPLATE_PLACEHOLDERS,
  type ProviderType,
  type PublicSmsSettings,
} from "@/modules/sms/schemas";
import { TestSendPanel, WebhookPanel } from "./sms-panels";

type Form = {
  provider: ProviderType;
  senderId: string;
  apiUrl: string;
  httpMethod: "POST" | "GET";
  contentType: "json" | "form";
  headersTemplate: string;
  bodyTemplate: string;
  idPath: string;
  dailyCap: string;
  minuteCap: string;
};

const toForm = (s: PublicSmsSettings): Form => ({
  provider: s.provider,
  senderId: s.senderId ?? "",
  apiUrl: s.apiUrl ?? "",
  httpMethod: s.httpMethod,
  contentType: s.contentType,
  headersTemplate: s.headersTemplate ?? "",
  bodyTemplate: s.bodyTemplate ?? "",
  idPath: s.idPath ?? "",
  dailyCap: String(s.dailyCap),
  minuteCap: String(s.minuteCap),
});

/** Provider, URL, templates, sender ID, write-only API key, caps; then webhook and test-send. */
export function SmsSettingsPage() {
  const toast = useToast();
  const headersId = useId();
  const bodyId = useId();
  const [saved, setSaved] = useState<PublicSmsSettings | null>(null);
  const [form, setForm] = useState<Form | null>(null);
  // The new key lives only in this field until Save; it is never loaded from the server.
  const [newKey, setNewKey] = useState("");
  const [clearKey, setClearKey] = useState(false);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [message, setMessage] = useState<string | null>(null);
  const [confirm, setConfirm] = useState(false);

  useEffect(() => {
    apiFetch<{ data: PublicSmsSettings }>("/api/v1/integrations/sms")
      .then((body) => {
        setSaved(body.data);
        setForm(toForm(body.data));
      })
      .catch(() => setMessage("Could not load the SMS settings."));
  }, []);

  if (!form || !saved) return <p className="text-sm text-ink-muted">{message ?? "Loading…"}</p>;
  const set = (patch: Partial<Form>) => setForm({ ...form, ...patch });
  const http = form.provider === "http";

  async function save() {
    if (!form) return;
    try {
      const body = await apiFetch<{ data: PublicSmsSettings }>("/api/v1/integrations/sms", {
        method: "PUT",
        json: {
          ...form,
          dailyCap: Number(form.dailyCap),
          minuteCap: Number(form.minuteCap),
          ...(newKey ? { apiKey: newKey } : {}),
          ...(clearKey && !newKey ? { clearKey: true } : {}),
        },
      });
      setSaved(body.data);
      setForm(toForm(body.data));
      setNewKey("");
      setClearKey(false);
      setErrors({});
      setMessage(null);
      toast.show(newKey ? "Settings saved. Key saved." : "Settings saved.");
    } catch (cause) {
      if (cause instanceof ApiError) {
        setErrors(Object.fromEntries(cause.details.map((item) => [item.path, item.issue])));
        setMessage(cause.message);
      } else setMessage("Could not save the settings.");
    } finally {
      setConfirm(false);
    }
  }

  return (
    <div className="flex max-w-3xl flex-col gap-4">
      <div className="flex flex-wrap items-center gap-2">
        <h1 className="text-xl font-semibold">SMS Settings</h1>
        {saved.enabled ? <Badge tone="primary">SMS on</Badge> : <Badge tone="alert">SMS off</Badge>}
      </div>
      <p className="text-sm text-ink-muted">
        {saved.enabled
          ? `Sent today: ${saved.queuedToday} of ${saved.dailyCap} (daily limit).`
          : saved.mockBlocked
            ? "The Mock provider is not used on the live app, so every SMS button is off and nothing is queued."
            : "No provider is connected, so every SMS button is off and nothing is queued. Messages in the app still work."}
      </p>
      {saved.mockBlocked && (
        <p className="text-sm text-alert">
          SMS is off on this live server: the Mock provider sends nothing real and works only in
          development and tests. Announcements, reminders, test-send and parent portal codes are
          refused. Choose Generic HTTP API and connect a real provider.
        </p>
      )}
      {!saved.encryptionReady && (
        <p className="text-sm text-alert">
          The server has no SMS_ENCRYPTION_KEY yet, so an API key cannot be saved. The mock provider
          works without a key.
        </p>
      )}

      <section className="grid gap-3 sm:grid-cols-2">
        <Select
          label="Provider"
          value={form.provider}
          onChange={(event) => set({ provider: event.target.value as ProviderType })}
          options={PROVIDERS}
          className="sm:col-span-2"
        />
        <Input
          label="Sender ID"
          hint="The name or number the provider shows, if it has one."
          value={form.senderId}
          maxLength={20}
          onChange={(event) => set({ senderId: event.target.value })}
          error={errors.senderId}
        />
        <Input
          label="API key"
          type="password"
          autoComplete="off"
          placeholder={
            saved.keySaved ? `Key saved ${saved.keyHint ?? ""}` : "Paste the provider key"
          }
          hint={
            saved.keySaved
              ? "Key saved. It is never shown again; type a new one only to replace it."
              : "Stored encrypted on the server and never shown again."
          }
          value={newKey}
          onChange={(event) => setNewKey(event.target.value.trim())}
          error={errors.apiKey}
        />
        {http && (
          <>
            <Input
              label="API URL"
              placeholder="https://sms.example.com/api/send"
              value={form.apiUrl}
              onChange={(event) => set({ apiUrl: event.target.value })}
              error={errors.apiUrl}
              className="sm:col-span-2"
            />
            <Select
              label="Method"
              value={form.httpMethod}
              onChange={(event) => set({ httpMethod: event.target.value as Form["httpMethod"] })}
              options={[
                { value: "POST", label: "POST" },
                { value: "GET", label: "GET (values in the URL)" },
              ]}
            />
            <Select
              label="Body format"
              value={form.contentType}
              onChange={(event) => set({ contentType: event.target.value as Form["contentType"] })}
              options={[
                { value: "json", label: "JSON" },
                { value: "form", label: "Form (x-www-form-urlencoded)" },
              ]}
            />
            <div className="flex flex-col gap-1 sm:col-span-2">
              <label htmlFor={headersId} className="text-sm font-medium">
                Headers template (JSON)
              </label>
              <textarea
                id={headersId}
                rows={2}
                value={form.headersTemplate}
                placeholder='{"Authorization": "Bearer {api_key}"}'
                onChange={(event) => set({ headersTemplate: event.target.value })}
                className={`${controlClass(Boolean(errors.headersTemplate))} h-auto py-2`}
              />
              {errors.headersTemplate && (
                <p className="text-xs text-alert">{errors.headersTemplate}</p>
              )}
            </div>
            <div className="flex flex-col gap-1 sm:col-span-2">
              <label htmlFor={bodyId} className="text-sm font-medium">
                Body template
              </label>
              <textarea
                id={bodyId}
                rows={3}
                value={form.bodyTemplate}
                placeholder='{"to": "{to}", "message": "{text}", "from": "{sender}"}'
                onChange={(event) => set({ bodyTemplate: event.target.value })}
                className={`${controlClass(Boolean(errors.bodyTemplate))} h-auto py-2`}
              />
              <p className={errors.bodyTemplate ? "text-xs text-alert" : "text-xs text-ink-muted"}>
                {errors.bodyTemplate ??
                  `Placeholders: ${TEMPLATE_PLACEHOLDERS.join(" ")}. {to} is 98XXXXXXXX, {to_intl} is 97798XXXXXXXX. Write {api_key}, never the key itself.`}
              </p>
            </div>
            <Input
              label="Message id in the answer"
              hint="Path in the provider's JSON answer, e.g. data.message_id (optional)."
              value={form.idPath}
              onChange={(event) => set({ idPath: event.target.value })}
              error={errors.idPath}
            />
          </>
        )}
        <Input
          label="Daily limit (SMS per day)"
          inputMode="numeric"
          value={form.dailyCap}
          onChange={(event) => set({ dailyCap: event.target.value.replace(/\D/g, "") })}
          error={errors.dailyCap}
        />
        <Input
          label="Per-minute limit"
          inputMode="numeric"
          value={form.minuteCap}
          onChange={(event) => set({ minuteCap: event.target.value.replace(/\D/g, "") })}
          error={errors.minuteCap}
        />
      </section>
      {saved.keySaved && (
        <label className="flex items-center gap-2 text-sm">
          <input
            type="checkbox"
            checked={clearKey}
            onChange={(event) => setClearKey(event.target.checked)}
          />
          Remove the saved key
        </label>
      )}
      {message && <p className="text-sm text-alert">{message}</p>}
      <div>
        <Button onClick={() => setConfirm(true)}>Save settings</Button>
      </div>

      <WebhookPanel settings={saved} onChange={setSaved} />
      <TestSendPanel enabled={saved.enabled} />

      <ConfirmDialog
        open={confirm}
        title="Save the SMS settings?"
        summary={
          form.provider === "none"
            ? "SMS will be off for everyone. Queued messages wait until a provider is set again."
            : `Provider: ${PROVIDERS.find((item) => item.value === form.provider)?.label}. ${
                newKey
                  ? "The new key replaces the saved one."
                  : clearKey
                    ? "The saved key is removed."
                    : ""
              }`
        }
        confirmLabel="Save"
        tone="primary"
        onConfirm={save}
        onCancel={() => setConfirm(false)}
      />
    </div>
  );
}
