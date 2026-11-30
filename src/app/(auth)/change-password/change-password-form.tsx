"use client";

import { useState, type FormEvent } from "react";
import { Check, Circle } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { COMMON_PASSWORDS } from "@/modules/auth/common-passwords";
import { PASSWORD_MIN, passwordProblems } from "@/modules/auth/password-policy";

/** New password twice, with the rules shown inline (SECURITY §2). */
export function ChangePasswordForm({
  username,
  email,
}: {
  username: string;
  email: string | null;
}) {
  const [newPassword, setNewPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const lower = newPassword.toLowerCase();
  const rules = [
    { label: `At least ${PASSWORD_MIN} characters`, ok: newPassword.length >= PASSWORD_MIN },
    { label: "Not a common password", ok: newPassword.length > 0 && !COMMON_PASSWORDS.has(lower) },
    {
      label: "Does not contain your username",
      ok: newPassword.length > 0 && !lower.includes(username),
    },
  ];
  const problems = passwordProblems(newPassword, { username, email });
  const mismatch = confirmPassword.length > 0 && confirmPassword !== newPassword;

  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await apiFetch("/api/v1/auth/change-password", { json: { newPassword, confirmPassword } });
      window.location.assign("/");
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
      setBusy(false);
    }
  }

  async function signOut() {
    await apiFetch("/api/v1/auth/logout", { method: "POST" }).catch(() => undefined);
    window.location.assign("/login?reason=signedout");
  }

  return (
    <form onSubmit={submit} className="flex flex-col gap-3" noValidate>
      <Input
        label="New password"
        type="password"
        autoComplete="new-password"
        value={newPassword}
        onChange={(event) => setNewPassword(event.target.value)}
        required
        autoFocus
      />
      <ul className="flex flex-col gap-1 text-xs text-ink-muted" aria-label="Password rules">
        {rules.map((rule) => (
          <li key={rule.label} className="flex items-center gap-1">
            {rule.ok ? (
              <Check className="size-3 text-primary" aria-hidden />
            ) : (
              <Circle className="size-3" aria-hidden />
            )}
            {rule.label}
          </li>
        ))}
      </ul>
      <Input
        label="Type it again"
        type="password"
        autoComplete="new-password"
        value={confirmPassword}
        onChange={(event) => setConfirmPassword(event.target.value)}
        error={mismatch ? "The two passwords are not the same." : undefined}
        required
      />
      {error && (
        <p role="alert" className="text-sm text-alert">
          {error}
        </p>
      )}
      <Button
        type="submit"
        loading={busy}
        disabled={problems.length > 0 || confirmPassword !== newPassword}
      >
        Save password
      </Button>
      <Button variant="ghost" onClick={signOut}>
        Sign out
      </Button>
    </form>
  );
}
