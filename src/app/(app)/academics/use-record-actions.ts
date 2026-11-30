"use client";

import { useState } from "react";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";

/** Archive/restore and delete with confirmation for classes, sections and subjects. */
export function useRecordActions(onChanged: () => void) {
  const toast = useToast();
  const [pending, setPending] = useState<{
    kind: "archive" | "restore" | "delete";
    url: string;
    name: string;
  } | null>(null);

  async function confirm() {
    if (!pending) return;
    try {
      if (pending.kind === "delete") {
        await apiFetch(pending.url, { method: "DELETE" });
      } else {
        await apiFetch(`${pending.url}/archive`, {
          method: "POST",
          json: { archived: pending.kind === "archive" },
        });
      }
    } catch (cause) {
      throw new Error(
        cause instanceof ApiError ? cause.message : "Could not complete this. Try again.",
      );
    }
    toast.show(
      `${pending.name} ${pending.kind === "delete" ? "deleted" : pending.kind === "archive" ? "archived" : "restored"}.`,
    );
    setPending(null);
    onChanged();
  }

  const text = pending && {
    title: { archive: "Archive", restore: "Restore", delete: "Delete" }[pending.kind],
    summary:
      pending.kind === "delete"
        ? `Delete ${pending.name}? Only a record that was never used can be deleted; otherwise archive it.`
        : pending.kind === "archive"
          ? `Archive ${pending.name}? It leaves the pick lists; its history stays.`
          : `Restore ${pending.name} to the pick lists?`,
  };
  return { pending, setPending, confirm, text };
}
