export type OpenPurchase = {
  id: string;
  purchase_no: string;
  bill_date: string;
  supplier_bill_no: string | null;
  total_paisa: number;
  remaining_paisa: number;
};

/** Oldest-first allocation of `amount` over unpaid purchases (text in rupees per id). */
export function fillOldestFirst(purchases: readonly OpenPurchase[], amount: number) {
  let left = amount;
  const out: Record<string, string> = {};
  for (const purchase of purchases) {
    const take = Math.min(left, purchase.remaining_paisa);
    out[purchase.id] = take > 0 ? (take / 100).toFixed(2) : "";
    left -= Math.max(take, 0);
  }
  return out;
}
