"use client";

import { useEffect, useState, type FormEvent } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { ApiError, apiFetch } from "@/lib/api-fetch";

type Enrolment = { factorId: string; qrCode: string; secret: string };

/**
 * "enroll": scan the QR code with an authenticator app (Google Authenticator, Microsoft
 * Authenticator, Authy…) or type the key, then enter the 6-digit code. "verify": enter the
 * code. Five wrong codes lock the account for 15 minutes, like wrong passwords.
 */
export function TwoFactorForm({ mode }: { mode: "enroll" | "verify" }) {
  const [enrolment, setEnrolment] = useState<Enrolment | null>(null);
  const [code, setCode] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function startSetup() {
    setError(null);
    try {
      const { data } = await apiFetch<{ data: Enrolment }>("/api/v1/auth/two-factor/enroll", { method: "POST" });
      setEnrolment(data);
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not start the setup. Try again.");
    }
  }

  useEffect(() => {
    if (mode === "enroll") void startSetup();
  }, [mode]);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await apiFetch("/api/v1/auth/two-factor/verify", {
        json: { code, ...(enrolment ? { factorId: enrolment.factorId } : {}) },
      });
      window.location.assign("/");
    } catch (cause) {
      if (cause instanceof ApiError && cause.code === "RATE_LIMITED") {
        window.location.assign("/login?reason=locked");
        return;
      }
      setError(cause instanceof ApiError ? cause.message : "Could not check the code. Try again.");
      setCode("");
      setBusy(false);
      if (cause instanceof ApiError && cause.code === "CONFLICT" && mode === "enroll") void startSetup();
    }
  }

  async function signOut() {
    await apiFetch("/api/v1/auth/logout", { method: "POST" }).catch(() => undefined);
    window.location.assign("/login?reason=signedout");
  }

  return (
    <form onSubmit={submit} className="flex flex-col gap-3" noValidate>
      {mode === "enroll" && (
        <div className="flex flex-col gap-2 text-sm text-ink">
          <p>Owner accounts need a second step at every sign-in.</p>
          <ol className="list-decimal pl-5 text-ink-muted">
            <li>Install an authenticator app on your phone.</li>
            <li>Scan this code with the app, or type the key.</li>
            <li>Enter the 6-digit code the app shows.</li>
          </ol>
          {enrolment ? (
            <>
              {/* An SVG data URL from Supabase Auth; shown as an image, never as HTML. */}
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img
                src={enrolment.qrCode}
                alt="QR code for the authenticator app"
                width={180}
                height={180}
                className="self-center rounded border border-line bg-surface"
              />
              <p className="break-all text-xs text-ink-muted">
                Key: <span className="font-semibold tracking-wider text-ink">{enrolment.secret}</span>
              </p>
            </>
          ) : (
            <p className="text-ink-muted">Preparing the QR code…</p>
          )}
        </div>
      )}
      {mode === "verify" && (
        <p className="text-sm text-ink-muted">Open your authenticator app and enter the code for SchoolFlow.</p>
      )}
      <Input
        label="6-digit code"
        inputMode="numeric"
        autoComplete="one-time-code"
        maxLength={7}
        value={code}
        onChange={(event) => setCode(event.target.value)}
        required
        autoFocus={mode === "verify"}
      />
      {error && (
        <p role="alert" className="text-sm text-alert">
          {error}
        </p>
      )}
      <Button type="submit" loading={busy} disabled={code.replace(/\s+/g, "").length !== 6 || (mode === "enroll" && !enrolment)}>
        {mode === "enroll" ? "Turn on two-factor" : "Continue"}
      </Button>
      <p className="text-xs text-ink-muted">
        Lost the phone? Another Owner can reset your two-factor in Account Access.
      </p>
      <Button variant="ghost" onClick={signOut}>
        Sign out
      </Button>
    </form>
  );
}
