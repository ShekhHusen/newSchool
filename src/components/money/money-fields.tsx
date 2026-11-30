"use client";

import { useEffect, useState } from "react";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { apiFetch } from "@/lib/api-fetch";
import { bsToAd, todayBs } from "@/lib/dates-bs";
import { toPaisa } from "@/lib/money";

export type Option = { value: string; label: string };

export const METHODS: readonly Option[] = [
  { value: "cash", label: "Cash" },
  { value: "bank", label: "Bank" },
  { value: "cheque", label: "Cheque" },
  { value: "ewallet", label: "E-wallet" },
];

/** Typed rupees → paisa, or null when the text is not a valid amount (max 2 decimals). */
export function paisaOf(text: string): number | null {
  if (!text.trim()) return 0;
  try {
    const value = toPaisa(text);
    return value < 0n ? null : Number(value);
  } catch {
    return null;
  }
}

/** Active bank accounts (and income or expense heads) for pick lists. */
export function useMoneyOptions(kind?: "income" | "expense") {
  const [banks, setBanks] = useState<Option[]>([]);
  const [heads, setHeads] = useState<Option[]>([]);
  useEffect(() => {
    apiFetch<{ data: { banks: Option[]; heads: Option[] } }>(
      `/api/v1/bank-accounts/options${kind ? `?kind=${kind}` : ""}`,
    )
      .then((body) => {
        setBanks(body.data.banks);
        setHeads(body.data.heads);
      })
      .catch(() => undefined);
  }, [kind]);
  return { banks, heads };
}

/** Method and, for anything but cash, the bank account it goes through (FR-17). */
export function MethodFields({
  method,
  bankId,
  banks,
  onMethod,
  onBank,
}: {
  method: string;
  bankId: string;
  banks: readonly Option[];
  onMethod: (value: string) => void;
  onBank: (value: string) => void;
}) {
  return (
    <>
      <Select
        label="Payment method"
        required
        value={method}
        onChange={(event) => onMethod(event.target.value)}
        options={METHODS}
      />
      {method !== "cash" && (
        <Select
          label="Bank account"
          required
          placeholder="Choose…"
          value={bankId}
          onChange={(event) => onBank(event.target.value)}
          options={banks}
        />
      )}
    </>
  );
}

/**
 * Entry date in BS (default today) and, when it is earlier than today, the reason the
 * back-dating rule asks for (ARCHITECTURE §18). `value` is BS text.
 */
export function EntryDate({
  value,
  reason,
  onChange,
  onReason,
}: {
  value: string;
  reason: string;
  onChange: (bs: string) => void;
  onReason: (text: string) => void;
}) {
  const backdated = value !== "" && value < todayBs();
  return (
    <>
      <BsDatePicker label="Date" required value={value} onChange={onChange} />
      {backdated && (
        <Input
          label="Reason for the earlier date"
          required
          maxLength={300}
          value={reason}
          onChange={(event) => onReason(event.target.value)}
          hint="Back-dated entries need a reason."
        />
      )}
    </>
  );
}

/** AD date for the API from the BS text; null when it is not a valid date. */
export function adOf(bs: string): string | null {
  try {
    return bsToAd(bs);
  } catch {
    return null;
  }
}
