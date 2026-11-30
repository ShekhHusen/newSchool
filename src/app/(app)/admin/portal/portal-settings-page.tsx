"use client";

import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { Input } from "@/components/ui/input";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";

type Settings = {
  enabled: boolean;
  school_code: string | null;
  show_attendance: boolean;
  show_dues: boolean;
  show_results: boolean;
  session_minutes: number;
  sms_enabled: boolean;
  active_sessions: number;
  logins_today: number;
  failures_today: number;
  logins_7_days: number;
  failures_7_days: number;
  mock_blocked?: boolean;
};

/** Portal on/off, the portal link code, which parts parents see, sessions and counts. */
export function PortalSettingsPage() {
  const toast = useToast();
  const [saved, setSaved] = useState<Settings | null>(null);
  const [form, setForm] = useState<Settings | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [confirm, setConfirm] = useState<"save" | "revoke" | null>(null);

  useEffect(() => {
    apiFetch<{ data: Settings }>("/api/v1/portal-settings")
      .then((body) => {
        setSaved(body.data);
        setForm({ ...body.data, school_code: body.data.school_code ?? "" });
      })
      .catch(() => setError("Could not load the portal settings."));
  }, []);

  if (!form || !saved) return <p className="text-sm text-ink-muted">{error ?? "Loading…"}</p>;
  const set = (patch: Partial<Settings>) => setForm({ ...form, ...patch });
  const origin = typeof window === "undefined" ? "" : window.location.origin;

  async function act() {
    if (!form) return;
    try {
      if (confirm === "save") {
        const body = await apiFetch<{ data: Settings }>("/api/v1/portal-settings", {
          method: "PUT",
          json: {
            enabled: form.enabled,
            schoolCode: form.school_code ?? "",
            showAttendance: form.show_attendance,
            showDues: form.show_dues,
            showResults: form.show_results,
            sessionMinutes: form.session_minutes,
          },
        });
        setSaved({
          ...body.data,
          // D-132: the live app's "SMS on" comes from GET (Mock counts as off there).
          sms_enabled: saved ? saved.sms_enabled : body.data.sms_enabled,
          mock_blocked: saved?.mock_blocked,
        });
        toast.show("Portal settings saved.");
      } else {
        const body = await apiFetch<{ data: { revoked: number } }>(
          "/api/v1/portal-settings/revoke",
          {
            method: "POST",
          },
        );
        setSaved({ ...saved!, active_sessions: 0 });
        toast.show(`${body.data.revoked} portal sessions signed out.`);
      }
      setError(null);
    } catch (cause) {
      setError(
        cause instanceof ApiError ? (cause.details[0]?.issue ?? cause.message) : "Could not save.",
      );
    } finally {
      setConfirm(null);
    }
  }

  const check = (
    label: string,
    key: "enabled" | "show_attendance" | "show_dues" | "show_results",
  ) => (
    <label className="flex items-center gap-2 text-sm">
      <input
        type="checkbox"
        checked={form[key]}
        onChange={(event) => set({ [key]: event.target.checked })}
      />
      {label}
    </label>
  );

  return (
    <div className="flex max-w-2xl flex-col gap-4">
      <div className="flex flex-wrap items-center gap-2">
        <h1 className="text-xl font-semibold">Parent Portal</h1>
        {saved.enabled && saved.sms_enabled ? (
          <Badge tone="primary">Portal on</Badge>
        ) : (
          <Badge tone="alert">Portal off</Badge>
        )}
      </div>
      {saved.mock_blocked && (
        <p className="text-sm text-alert">
          The SMS provider is Mock. On this live server the Mock provider never sends anything
          (portal codes, announcements, reminders and test messages), so SMS is off and parents
          see &quot;Portal is not available&quot;. Connect a real provider in Administration &gt;
          SMS Settings.
        </p>
      )}
      {!saved.sms_enabled && !saved.mock_blocked && (
        <p className="text-sm text-alert">
          SMS is not set up, so no code can be sent and parents see &quot;Portal is not
          available&quot;. Set it up in Administration &gt; SMS Settings.
        </p>
      )}
      <p className="text-sm text-ink-muted">
        Parents sign in with the mobile number saved on their child&apos;s guardian and a 6-digit
        SMS code. They see only their own children, read only.
      </p>
      {check("Portal is on", "enabled")}
      <Input
        label="Portal code (part of the link)"
        hint="4 to 31 small letters, digits or dashes."
        value={form.school_code ?? ""}
        maxLength={31}
        onChange={(event) => set({ school_code: event.target.value.toLowerCase() })}
      />
      {saved.school_code && (
        <p className="break-all rounded border border-line bg-bg p-2 text-sm">
          Link for parents: {origin}/portal?school={saved.school_code}
        </p>
      )}
      <fieldset className="flex flex-col gap-1">
        <legend className="text-sm font-medium">Parts parents see (events are always shown)</legend>
        {check("Attendance", "show_attendance")}
        {check("Dues and receipts", "show_dues")}
        {check("Published results", "show_results")}
      </fieldset>
      <Input
        label="Session length (minutes)"
        inputMode="numeric"
        value={String(form.session_minutes)}
        onChange={(event) =>
          set({ session_minutes: Number(event.target.value.replace(/\D/g, "")) || 0 })
        }
        className="w-48"
      />
      {error && <p className="text-sm text-alert">{error}</p>}
      <div className="flex flex-wrap gap-2">
        <Button onClick={() => setConfirm("save")}>Save</Button>
        <Button
          variant="secondary"
          onClick={() => setConfirm("revoke")}
          disabled={saved.active_sessions === 0}
        >
          Sign out every parent ({saved.active_sessions})
        </Button>
      </div>
      <p className="text-sm text-ink-muted">
        Sign-ins today: {saved.logins_today} · wrong codes today: {saved.failures_today} · last 7
        days: {saved.logins_7_days} sign-ins, {saved.failures_7_days} wrong codes.
      </p>
      <ConfirmDialog
        open={confirm !== null}
        title={confirm === "revoke" ? "Sign out every parent?" : "Save the portal settings?"}
        summary={
          confirm === "revoke"
            ? "Every open portal session ends now; parents sign in again with a new code."
            : form.enabled
              ? "Parents can sign in with the link above."
              : 'The portal is off: parents see "Portal is not available" and open sessions end.'
        }
        confirmLabel={confirm === "revoke" ? "Sign out all" : "Save"}
        tone={confirm === "revoke" ? "danger" : "primary"}
        onConfirm={act}
        onCancel={() => setConfirm(null)}
      />
    </div>
  );
}
