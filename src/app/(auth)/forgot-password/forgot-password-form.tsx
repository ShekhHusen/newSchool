"use client";

import Link from "@/components/ui/app-link";
import { useState, type FormEvent } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { ApiError, apiFetch } from "@/lib/api-fetch";

export function ForgotPasswordForm() {
  const [identifier, setIdentifier] = useState("");
  const [reply, setReply] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const result = await apiFetch<{ data: { message: string } }>("/api/v1/auth/forgot-password", {
        json: { identifier },
      });
      setReply(result.data.message);
    } catch (cause) {
      setError(
        cause instanceof ApiError && cause.status !== null && cause.status < 500
          ? cause.message
          : cause instanceof ApiError && cause.code === "OFFLINE"
            ? cause.message
            : "Could not send right now. Try again.",
      );
    } finally {
      setBusy(false);
    }
  }

  if (reply) {
    return (
      <div className="flex flex-col gap-3">
        <p role="status" className="text-sm text-ink">
          {reply}
        </p>
        <Link href="/login" className="text-sm text-primary hover:underline">
          Back to sign in
        </Link>
      </div>
    );
  }

  return (
    <form onSubmit={submit} className="flex flex-col gap-3" noValidate>
      <Input
        label="Username or email"
        name="identifier"
        autoComplete="username"
        autoCapitalize="none"
        spellCheck={false}
        value={identifier}
        onChange={(event) => setIdentifier(event.target.value)}
        required
        autoFocus
      />
      {error && (
        <p role="alert" className="text-sm text-alert">
          {error}
        </p>
      )}
      <Button type="submit" loading={busy} disabled={!identifier}>
        Send reset link
      </Button>
      <Link href="/login" className="self-start text-sm text-primary hover:underline">
        Back to sign in
      </Link>
    </form>
  );
}
