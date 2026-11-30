"use client";

import { Plus, Trash2 } from "lucide-react";
import type { Option } from "@/components/money/money-fields";
import { paisaOf } from "@/components/money/money-fields";
import { AsyncSelect } from "@/components/ui/async-select";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { formatRs } from "@/lib/format";
import type { ItemOption } from "../../money-in/sales/sale-lines";

export type LineDraft = {
  key: string;
  /** Expense head (stationery, repairs…) or a stock item size (Inventory, T1.18). */
  kind: "head" | "item";
  headId: string;
  item: ItemOption | null;
  description: string;
  quantity: string;
  rate: string;
};

export const emptyLine = (): LineDraft => ({
  key: Math.random().toString(36).slice(2),
  kind: "head",
  headId: "",
  item: null,
  description: "",
  quantity: "1",
  rate: "",
});

export const lineReady = (line: LineDraft) =>
  line.kind === "head" ? line.headId !== "" : line.item !== null;

/** Quantity × rate of one line in paisa, or null when the line is not valid yet. */
export function lineAmount(line: LineDraft): number | null {
  const quantity = Number(line.quantity);
  const rate = paisaOf(line.rate);
  if (!Number.isInteger(quantity) || quantity < 1 || rate === null) return null;
  return quantity * rate;
}

/** Purchase lines: expense head or stock item, what, quantity, rate (Rs.), amount. */
export function PurchaseLines({
  lines,
  heads,
  onChange,
}: {
  lines: LineDraft[];
  heads: readonly Option[];
  onChange: (lines: LineDraft[]) => void;
}) {
  const set = (key: string, patch: Partial<LineDraft>) =>
    onChange(lines.map((line) => (line.key === key ? { ...line, ...patch } : line)));
  return (
    <div className="flex flex-col gap-2 sm:col-span-2 lg:col-span-3">
      <span className="text-sm font-medium">Lines</span>
      {lines.map((line, index) => (
        <div key={line.key} className="grid grid-cols-2 items-end gap-2 sm:grid-cols-6">
          <Select
            label={`Line ${index + 1}`}
            value={line.kind}
            onChange={(event) =>
              set(line.key, {
                kind: event.target.value as LineDraft["kind"],
                headId: "",
                item: null,
              })
            }
            options={[
              { value: "head", label: "Expense" },
              { value: "item", label: "Stock item" },
            ]}
          />
          <div className="col-span-2">
            {line.kind === "head" ? (
              <Select
                label="Expense head"
                required
                placeholder="Choose…"
                value={line.headId}
                onChange={(event) => set(line.key, { headId: event.target.value })}
                options={heads}
              />
            ) : (
              <AsyncSelect
                label="Item and size"
                endpoint="/api/v1/item-variants/lookup"
                value={line.item}
                onChange={(option) => {
                  const item = option as ItemOption | null;
                  set(line.key, {
                    item,
                    description: line.description || (item?.label.split(" · ")[0] ?? ""),
                    rate:
                      item?.purchase_price_paisa !== undefined && !line.rate
                        ? (item.purchase_price_paisa / 100).toFixed(2)
                        : line.rate,
                  });
                }}
              />
            )}
          </div>
          <div className="col-span-2 sm:col-span-1">
            <Input
              label="Description"
              maxLength={200}
              value={line.description}
              onChange={(event) => set(line.key, { description: event.target.value })}
            />
          </div>
          <Input
            label="Qty"
            inputMode="numeric"
            value={line.quantity}
            onChange={(event) => set(line.key, { quantity: event.target.value })}
          />
          <Input
            label="Rate (Rs.)"
            inputMode="decimal"
            value={line.rate}
            onChange={(event) => set(line.key, { rate: event.target.value })}
          />
          <p className="col-span-2 text-sm sm:col-span-5 sm:text-right">
            {formatRs(lineAmount(line) ?? 0)}
          </p>
          <div>
            {lines.length > 1 && (
              <Button
                size="sm"
                variant="ghost"
                aria-label={`Remove line ${index + 1}`}
                onClick={() => onChange(lines.filter((item) => item.key !== line.key))}
              >
                <Trash2 className="size-4" aria-hidden />
              </Button>
            )}
          </div>
        </div>
      ))}
      <div>
        <Button
          size="sm"
          variant="secondary"
          disabled={lines.length >= 100}
          onClick={() => onChange([...lines, emptyLine()])}
        >
          <Plus className="size-4" aria-hidden />
          Add line
        </Button>
      </div>
    </div>
  );
}
