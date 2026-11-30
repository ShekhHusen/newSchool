"use client";

import { useId, useState } from "react";
import { usePathname } from "next/navigation";
import { LifeBuoy } from "lucide-react";
import { Button } from "@/components/ui/button";
import { controlClass } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { pagePath } from "@/modules/support/schemas";

/**
 * T7.7 (D-145): "Report a problem" in the top bar during go-live support. The page the
 * user is on is added (path only); the Owner sees it on Support Requests.
 */
export function ReportProblem() {
  const toast = useToast();
  const pathname = usePathname();
  const detailsId = useId();
  const [open, setOpen] = useState(false);
  const [summary, setSummary] = useState("");
  const [details, setDetails] = useState("");
  const [urgency, setUrgency] = useState<"normal" | "blocking">("normal");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function send() {
    setBusy(true);
    setError(null);
    try {
      const body = await apiFetch<{ data: { requestNo: number } }>("/api/v1/support-requests", {
        json: { summary, details, urgency, page: pagePath(pathname) },
      });
      setOpen(false);
      setSummary("");
      setDetails("");
      setUrgency("normal");
      toast.show(`Sent as SUP-${body.data.requestNo}. See Support Requests.`);
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not send. Try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <>
      <Button variant="ghost" size="sm" onClick={() => setOpen(true)} aria-label="Report a problem">
        <LifeBuoy className="size-4" aria-hidden />
        <span className="hidden lg:inline">Report a problem</span>
      </Button>
      <Modal
        open={open}
        onClose={() => setOpen(false)}
        title="Report a problem"
        footer={
          <>
            <Button variant="secondary" onClick={() => setOpen(false)}>
              Cancel
            </Button>
            <Button onClick={send} loading={busy} disabled={summary.trim().length < 5}>
              Send
            </Button>
          </>
        }
      >
        <div className="flex flex-col gap-3">
          <p className="text-sm text-ink-muted">
            Page: {pagePath(pathname)}. Do not type passwords. Use student numbers, not names, where you can.
          </p>
          <Input
            label="What went wrong"
            required
            maxLength={150}
            value={summary}
            onChange={(event) => setSummary(event.target.value)}
            data-autofocus
          />
          <div className="flex flex-col gap-1">
            <label htmlFor={detailsId} className="text-sm font-medium">
              What you did and what you saw
            </label>
            <textarea
              id={detailsId}
              rows={4}
              maxLength={2000}
              value={details}
              onChange={(event) => setDetails(event.target.value)}
              className={`${controlClass(false)} h-auto py-2`}
            />
          </div>
          <Select
            label="How urgent"
            value={urgency}
            onChange={(event) => setUrgency(event.target.value as "normal" | "blocking")}
            options={[
              { value: "normal", label: "Normal: I can go on working" },
              { value: "blocking", label: "Blocking: I cannot do my work" },
            ]}
          />
          {error && (
            <p role="alert" className="text-sm text-alert">
              {error}
            </p>
          )}
        </div>
      </Modal>
    </>
  );
}
