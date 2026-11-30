"use client";

import { useEffect, useState } from "react";
import { paisaOf } from "@/components/money/money-fields";
import type { EntryRow } from "@/components/money/entry-register";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { fillOldestFirst, type OpenPurchase } from "@/modules/purchasing/allocation";

/** Allocates the on-account part of a supplier payment to unpaid purchases (no ledger effect). */
export function AllocateDialog({
  payment,
  onClose,
  onDone,
}: {
  payment: EntryRow | null;
  onClose: () => void;
  onDone: () => void;
}) {
  const toast = useToast();
  const [purchases, setPurchases] = useState<OpenPurchase[]>([]);
  const [alloc, setAlloc] = useState<Record<string, string>>({});
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const free = Number(payment?.on_account_paisa ?? 0);

  useEffect(() => {
    setError(null);
    setAlloc({});
    if (!payment) return;
    apiFetch<{ data: { purchases: OpenPurchase[] } }>(
      `/api/v1/suppliers/${String(payment.supplier_id)}/open-items`,
    )
      .then((body) => setPurchases(body.data.purchases))
      .catch(() => setError("Could not load the unpaid purchases."));
  }, [payment]);

  const rows = Object.entries(alloc)
    .map(([purchaseId, text]) => ({ purchaseId, amount_paisa: paisaOf(text) ?? -1 }))
    .filter((row) => row.amount_paisa !== 0);
  const total = rows.reduce((sum, row) => sum + Math.max(row.amount_paisa, 0), 0);
  const valid = rows.length > 0 && rows.every((row) => row.amount_paisa > 0) && total <= free;

  async function save() {
    setSaving(true);
    setError(null);
    try {
      await apiFetch(`/api/v1/supplier-payments/${payment?.id}/allocate`, {
        json: { allocations: rows },
      });
      toast.show("Allocated.");
      onDone();
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not allocate. Try again.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal
      open={payment !== null}
      onClose={onClose}
      title={`Allocate ${String(payment?.payment_no ?? "")}`}
      dismissible={!saving}
      footer={
        <>
          <Button variant="ghost" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button onClick={save} disabled={!valid} loading={saving}>
            Allocate
          </Button>
        </>
      }
    >
      <div className="flex flex-col gap-2">
        <p className="text-sm">
          On account: <span className="font-semibold">{formatRs(free)}</span>
        </p>
        {purchases.length === 0 && <p className="text-sm text-ink-muted">No unpaid purchase.</p>}
        {purchases.length > 0 && (
          <div>
            <Button
              size="sm"
              variant="secondary"
              onClick={() => setAlloc(fillOldestFirst(purchases, free))}
            >
              Against oldest bills
            </Button>
          </div>
        )}
        {purchases.map((purchase) => (
          <Input
            key={purchase.id}
            label={`${purchase.purchase_no} · unpaid ${formatRs(purchase.remaining_paisa)} (Rs.)`}
            inputMode="decimal"
            value={alloc[purchase.id] ?? ""}
            onChange={(event) =>
              setAlloc((current) => ({ ...current, [purchase.id]: event.target.value }))
            }
          />
        ))}
        {error && (
          <p role="alert" className="text-sm text-alert">
            {error}
          </p>
        )}
      </div>
    </Modal>
  );
}
