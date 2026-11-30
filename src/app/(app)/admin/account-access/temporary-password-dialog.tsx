"use client";

import { useState } from "react";
import { Check, Copy } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";

/** DESIGN §11: the temporary password is shown once with a Copy button. */
export function TemporaryPasswordDialog({
  value,
  onClose,
}: {
  value: { username: string; password: string } | null;
  onClose: () => void;
}) {
  const [copied, setCopied] = useState(false);

  async function copy() {
    if (!value) return;
    try {
      await navigator.clipboard.writeText(value.password);
      setCopied(true);
    } catch {
      setCopied(false);
    }
  }

  return (
    <Modal
      open={value !== null}
      onClose={() => {
        setCopied(false);
        onClose();
      }}
      title="Temporary password"
      footer={
        <Button
          onClick={() => {
            setCopied(false);
            onClose();
          }}
        >
          Done
        </Button>
      }
    >
      {value && (
        <div className="flex flex-col gap-3">
          <p className="text-sm text-ink">
            Give this to <span className="font-medium">{value.username}</span>. It is shown only
            now.
          </p>
          <div className="flex items-center gap-2">
            <code className="flex-1 select-all rounded border border-line-strong bg-bg px-3 py-2 text-lg tracking-wide">
              {value.password}
            </code>
            <Button variant="secondary" onClick={copy} aria-label="Copy password">
              {copied ? (
                <Check className="size-4" aria-hidden />
              ) : (
                <Copy className="size-4" aria-hidden />
              )}
              {copied ? "Copied" : "Copy"}
            </Button>
          </div>
          <p className="text-sm text-ink-muted">The user must change it at first login.</p>
        </div>
      )}
    </Modal>
  );
}
