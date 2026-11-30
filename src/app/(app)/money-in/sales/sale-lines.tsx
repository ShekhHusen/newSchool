"use client";

import { Plus, Trash2 } from "lucide-react";
import { paisaOf } from "@/components/money/money-fields";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { formatRs } from "@/lib/format";

export type ItemOption = AsyncOption & {
  sale_price_paisa?: number;
  purchase_price_paisa?: number;
  stock_qty?: number;
};
export type SaleLineDraft = {
  key: string;
  item: ItemOption | null;
  quantity: string;
  rate: string;
};

export const emptySaleLine = (): SaleLineDraft => ({
  key: Math.random().toString(36).slice(2),
  item: null,
  quantity: "1",
  rate: "",
});

export function saleLineAmount(line: SaleLineDraft): number | null {
  const quantity = Number(line.quantity);
  const rate = paisaOf(line.rate);
  if (!line.item || !Number.isInteger(quantity) || quantity < 1 || rate === null) return null;
  return quantity * rate;
}

/** Item lines of a sale: item and size (async search), quantity, rate (default sale price). */
export function SaleLines({
  lines,
  onChange,
}: {
  lines: SaleLineDraft[];
  onChange: (lines: SaleLineDraft[]) => void;
}) {
  const set = (key: string, patch: Partial<SaleLineDraft>) =>
    onChange(lines.map((line) => (line.key === key ? { ...line, ...patch } : line)));
  return (
    <div className="flex flex-col gap-2 sm:col-span-2 lg:col-span-3">
      <span className="text-sm font-medium">Items</span>
      {lines.map((line, index) => {
        const short =
          line.item?.stock_qty !== undefined && Number(line.quantity) > line.item.stock_qty;
        return (
          <div key={line.key} className="grid grid-cols-2 items-end gap-2 sm:grid-cols-6">
            <div className="col-span-2 sm:col-span-3">
              <AsyncSelect
                label={`Item ${index + 1}`}
                endpoint="/api/v1/item-variants/lookup"
                value={line.item}
                onChange={(option) => {
                  const item = option as ItemOption | null;
                  set(line.key, {
                    item,
                    rate:
                      item?.sale_price_paisa !== undefined
                        ? (item.sale_price_paisa / 100).toFixed(2)
                        : line.rate,
                  });
                }}
                placeholder="Item, size or category"
              />
            </div>
            <Input
              label="Qty"
              inputMode="numeric"
              value={line.quantity}
              error={short ? `Only ${line.item?.stock_qty} in stock.` : undefined}
              onChange={(event) => set(line.key, { quantity: event.target.value })}
            />
            <Input
              label="Rate (Rs.)"
              inputMode="decimal"
              value={line.rate}
              onChange={(event) => set(line.key, { rate: event.target.value })}
            />
            <div className="flex items-center justify-between gap-2">
              <span className="text-sm">{formatRs(saleLineAmount(line) ?? 0)}</span>
              {lines.length > 1 && (
                <Button
                  size="sm"
                  variant="ghost"
                  aria-label={`Remove item ${index + 1}`}
                  onClick={() => onChange(lines.filter((item) => item.key !== line.key))}
                >
                  <Trash2 className="size-4" aria-hidden />
                </Button>
              )}
            </div>
          </div>
        );
      })}
      <div>
        <Button
          size="sm"
          variant="secondary"
          disabled={lines.length >= 100}
          onClick={() => onChange([...lines, emptySaleLine()])}
        >
          <Plus className="size-4" aria-hidden />
          Add item
        </Button>
      </div>
    </div>
  );
}
