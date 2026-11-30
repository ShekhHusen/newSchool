"use client";

import { useState, type FormEvent } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { MESSAGES } from "@/modules/portal/schemas";

/** Step 1: mobile number → code by SMS. Step 2: the 6-digit code → portal. */
export function PortalLogin() {
  const router = useRouter();
  const school = (useSearchParams().get("school") ?? "").trim().toLowerCase();
  const [phone, setPhone] = useState("");
  const [code, setCode] = useState("");
  const [step, setStep] = useState<"phone" | "code">("phone");
  const [info, setInfo] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function ask(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const body = await apiFetch<{ data: { message: string } }>("/api/v1/portal/otp/request", {
        method: "POST",
        json: { school, phone },
        retries: 0,
      });
      setInfo(body.data.message);
      setStep("code");
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : MESSAGES.unavailable);
    } finally {
      setBusy(false);
    }
  }

  async function verify(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await apiFetch("/api/v1/portal/otp/verify", {
        method: "POST",
        json: { school, phone, code },
        retries: 0,
      });
      router.replace("/portal/home");
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : MESSAGES.invalid);
      setCode("");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="mx-auto flex w-full max-w-sm flex-col gap-3 rounded border border-line bg-surface p-4">
      <h1 className="text-xl font-semibold">Parent Portal</h1>
      <p className="text-sm text-ink-muted">
        Attendance, dues and published results of your children. Read only.
      </p>
      {!school ? (
        <p className="text-sm text-alert">Open the portal link the school gave you.</p>
      ) : step === "phone" ? (
        <form onSubmit={ask} className="flex flex-col gap-3">
          <Input
            label="Mobile number registered with the school"
            inputMode="tel"
            autoComplete="tel"
            placeholder="98XXXXXXXX"
            value={phone}
            maxLength={20}
            onChange={(event) => setPhone(event.target.value)}
          />
          <Button type="submit" loading={busy} disabled={phone.trim().length < 10}>
            Send code
          </Button>
        </form>
      ) : (
        <form onSubmit={verify} className="flex flex-col gap-3">
          {info && <p className="text-sm">{info}</p>}
          <Input
            label="6-digit code"
            inputMode="numeric"
            autoComplete="one-time-code"
            value={code}
            maxLength={6}
            onChange={(event) => setCode(event.target.value.replace(/\D/g, ""))}
          />
          <Button type="submit" loading={busy} disabled={code.length !== 6}>
            Sign in
          </Button>
          <Button type="button" variant="ghost" onClick={() => setStep("phone")}>
            Use another number or ask again
          </Button>
        </form>
      )}
      {error && <p className="text-sm text-alert">{error}</p>}
    </section>
  );
}
