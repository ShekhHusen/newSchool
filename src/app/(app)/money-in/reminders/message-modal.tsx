"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";

export type OutstandingRow = {
  student_id: string;
  student_no: string;
  full_name: string;
  status: string;
  class_name: string;
  section_name: string | null;
  route_name: string | null;
  due_paisa: number;
  due_date: string | null;
  months_overdue: number;
  guardian_name: string | null;
  guardian_phone: string | null;
  last_reminded_at: string | null;
  last_reminded_by: string | null;
  reminders_count: number;
  message: string;
  has_mobile: boolean;
};

type Logged = { message: string; whatsappLink: string | null };

/** Copies text; falls back to a hidden textarea where the Clipboard API is missing (http). */
async function copyText(text: string): Promise<boolean> {
  try {
    if (navigator.clipboard && window.isSecureContext) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch {
    // fall through to the old way
  }
  const area = document.createElement("textarea");
  area.value = text;
  area.setAttribute("readonly", "");
  area.style.position = "fixed";
  area.style.opacity = "0";
  document.body.appendChild(area);
  area.select();
  const done = document.execCommand("copy");
  document.body.removeChild(area);
  return done;
}

const logReminder = (studentId: string, channel: "copy" | "whatsapp") =>
  apiFetch<{ data: Logged }>("/api/v1/collection-reminders/log", {
    method: "POST",
    json: { studentId, channel },
  }).then((body) => body.data);

/**
 * One student's WhatsApp-ready text. "Copy text" copies it; "Open WhatsApp" opens wa.me
 * only on this click. Both record the reminder (who, when, the amount the database reads).
 */
export function MessageModal({
  row,
  onClose,
  onLogged,
}: {
  row: OutstandingRow | null;
  onClose: () => void;
  onLogged: () => void;
}) {
  const toast = useToast();
  const [busy, setBusy] = useState(false);
  if (!row) return null;
  const current = row;

  async function copy() {
    setBusy(true);
    try {
      if (!(await copyText(current.message))) throw new Error("copy");
      await logReminder(current.student_id, "copy");
      toast.show("Text copied. Reminder recorded.");
      onLogged();
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not copy the text.", "alert");
    } finally {
      setBusy(false);
    }
  }

  async function openWhatsApp() {
    // Open the tab inside the click (pop-up blockers), then point it at wa.me.
    const tab = window.open("about:blank", "_blank");
    setBusy(true);
    try {
      const logged = await logReminder(current.student_id, "whatsapp");
      if (!logged.whatsappLink) throw new Error("no mobile");
      if (tab) {
        tab.opener = null;
        tab.location.href = logged.whatsappLink;
      } else {
        window.location.href = logged.whatsappLink;
      }
      toast.show("Reminder recorded.");
      onLogged();
    } catch (cause) {
      tab?.close();
      toast.show(cause instanceof ApiError ? cause.message : "Could not open WhatsApp.", "alert");
    } finally {
      setBusy(false);
    }
  }

  return (
    <Modal
      open
      onClose={onClose}
      title={`Reminder · ${current.full_name}`}
      footer={
        <div className="flex flex-wrap justify-end gap-2">
          <Button variant="secondary" onClick={onClose} disabled={busy}>
            Close
          </Button>
          <Button variant="secondary" onClick={copy} loading={busy}>
            Copy text
          </Button>
          <Button
            onClick={openWhatsApp}
            loading={busy}
            disabled={!current.has_mobile}
            disabledReason="The guardian has no mobile number."
          >
            Open WhatsApp
          </Button>
        </div>
      }
    >
      <div className="flex flex-col gap-2 text-sm">
        <p>
          {current.student_no} · due{" "}
          <span className="font-semibold">{formatRs(current.due_paisa)}</span>
          {" · "}
          {current.guardian_name ?? "Guardian"} {current.guardian_phone ?? "(no phone)"}
        </p>
        <p className="whitespace-pre-wrap rounded border border-line bg-bg p-2">
          {current.message}
        </p>
        {!current.has_mobile && (
          <p className="text-alert">No mobile number: copy the text and send it another way.</p>
        )}
      </div>
    </Modal>
  );
}
