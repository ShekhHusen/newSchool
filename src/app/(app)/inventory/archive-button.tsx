"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";

/** Archive / Restore with a confirmation (FR-34: used records are archived, not deleted). */
export function ArchiveButton({
  endpoint,
  active,
  what,
  onDone,
}: {
  endpoint: string;
  active: boolean;
  what: string;
  onDone: () => void;
}) {
  const toast = useToast();
  const [open, setOpen] = useState(false);
  return (
    <>
      <Button size="sm" variant="ghost" onClick={() => setOpen(true)}>
        {active ? "Archive" : "Restore"}
      </Button>
      <ConfirmDialog
        open={open}
        title={`${active ? "Archive" : "Restore"} ${what}`}
        summary={
          active
            ? "It keeps its history and stock ledger but cannot be bought or sold until restored."
            : "It can be bought and sold again."
        }
        confirmLabel={active ? "Archive" : "Restore"}
        onCancel={() => setOpen(false)}
        onConfirm={async () => {
          try {
            await apiFetch(endpoint, { json: { active: !active } });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          setOpen(false);
          toast.show("Saved.");
          onDone();
        }}
      />
    </>
  );
}
