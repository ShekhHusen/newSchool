"use client";

import Link from "@/components/ui/app-link";
import { useEffect, useState, type FormEvent } from "react";
import { Eye, EyeOff } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { safeNextPath } from "@/modules/auth/identifier";
import { clearPageCache } from "@/modules/pwa/service-worker";

/** Username or email + password. One line of error, the same for every wrong input. */
export function LoginForm({ next }: { next: string | null }) {
  const [identifier, setIdentifier] = useState("");
  const [password, setPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  // D-149 (B6): the login page means nobody is signed in on this device (logout or an ended
  // session): the offline pages kept by the service worker are deleted for every user.
  useEffect(() => {
    void clearPageCache("clear-pages");
  }, []);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const result = await apiFetch<{ data: { mustChangePassword: boolean } }>(
        "/api/v1/auth/login",
        { json: { identifier, password } },
      );
      // Full page load so the new session cookies are used everywhere.
      window.location.assign(
        result.data.mustChangePassword ? "/change-password" : safeNextPath(next),
      );
    } catch (cause) {
      setPassword("");
      // 4xx messages are written for users; for server or network trouble say it plainly.
      const userMessage =
        cause instanceof ApiError && cause.status !== null && cause.status < 500
          ? cause.message
          : cause instanceof ApiError && cause.code === "OFFLINE"
            ? cause.message
            : "Could not sign in right now. Try again.";
      setError(userMessage);
      setBusy(false);
    }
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
      <div className="relative">
        <Input
          label="Password"
          name="password"
          type={showPassword ? "text" : "password"}
          autoComplete="current-password"
          value={password}
          onChange={(event) => setPassword(event.target.value)}
          required
        />
        <button
          type="button"
          onClick={() => setShowPassword((value) => !value)}
          aria-label={showPassword ? "Hide password" : "Show password"}
          className="absolute bottom-0 right-0 flex h-tap w-11 items-center justify-center text-ink-muted hover:text-ink sm:h-row"
        >
          {showPassword ? (
            <EyeOff className="size-4" aria-hidden />
          ) : (
            <Eye className="size-4" aria-hidden />
          )}
        </button>
      </div>
      {error && (
        <p role="alert" className="text-sm text-alert">
          {error}
        </p>
      )}
      <Button type="submit" loading={busy} disabled={!identifier || !password}>
        Sign in
      </Button>
      <Link href="/forgot-password" className="self-start text-sm text-primary hover:underline">
        Forgot password?
      </Link>
    </form>
  );
}
