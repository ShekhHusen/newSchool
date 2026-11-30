"use client";

import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import { AdjustmentForm, OpeningStockForm } from "./stock-forms";
import { StockLedger } from "./stock-ledger";

type StockRow = {
  id: string;
  name: string;
  category: string;
  stock_qty: number;
  stock_value_paisa: number;
  reorder_level: number;
  is_active: boolean;
};
type Stock = {
  rows: StockRow[];
  total: number;
  total_qty: number;
  total_value_paisa: number;
  inventory_account_paisa: number;
  low_count: number;
};

/** Stock as of today (D-046 exception): quantity, value, reorder flag; value = Inventory account. */
export function StockPage({ canEdit }: { canEdit: boolean }) {
  const [q, setQ] = useState("");
  const [low, setLow] = useState(false);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [stock, setStock] = useState<Stock | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [ledgerOf, setLedgerOf] = useState<StockRow | null>(null);

  useEffect(() => {
    const query = new URLSearchParams({ page: String(page), pageSize: String(pageSize) });
    if (q.trim()) query.set("q", q.trim());
    if (low) query.set("low", "1");
    setStatus("loading");
    const timer = window.setTimeout(() => {
      apiFetch<{ data: Stock }>(`/api/v1/stock?${query.toString()}`)
        .then((body) => {
          setStock(body.data);
          setStatus("ready");
        })
        .catch(() => setStatus("error"));
    }, 250);
    return () => window.clearTimeout(timer);
  }, [q, low, page, pageSize, version]);

  const changed = () => setVersion((value) => value + 1);

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Stock</h1>
      <section className="flex flex-col gap-2">
        <div className="flex flex-wrap items-end gap-3">
          <div className="w-full sm:w-72">
            <Input
              label="Search"
              value={q}
              placeholder="Item, size or category"
              onChange={(event) => {
                setQ(event.target.value);
                setPage(1);
              }}
            />
          </div>
          <label className="flex items-center gap-2 pb-2 text-sm">
            <input
              type="checkbox"
              checked={low}
              onChange={(event) => {
                setLow(event.target.checked);
                setPage(1);
              }}
            />
            At or below reorder level{stock ? ` (${stock.low_count})` : ""}
          </label>
        </div>
        <DataTable
          caption="Stock"
          rows={stock?.rows ?? []}
          rowKey={(row) => row.id}
          status={status}
          onRetry={changed}
          emptyMessage="No item in stock yet."
          columns={[
            {
              key: "name",
              header: "Item",
              primary: true,
              cell: (row) => (
                <span>
                  {row.name} {!row.is_active && <Badge>Archived</Badge>}
                </span>
              ),
            },
            { key: "category", header: "Category", lowPriority: true, cell: (row) => row.category },
            {
              key: "qty",
              header: "Quantity",
              numeric: true,
              cell: (row) =>
                row.stock_qty <= row.reorder_level ? (
                  <span>
                    {row.stock_qty} <Badge tone="alert">Reorder</Badge>
                  </span>
                ) : (
                  String(row.stock_qty)
                ),
            },
            {
              key: "value",
              header: "Value",
              numeric: true,
              cell: (row) => formatRs(row.stock_value_paisa),
            },
            {
              key: "ledger",
              header: "",
              cell: (row) => (
                <Button size="sm" variant="ghost" onClick={() => setLedgerOf(row)}>
                  Ledger
                </Button>
              ),
            },
          ]}
          footer={
            <div className="flex flex-col gap-1">
              {stock && (
                <p className="px-3 pt-2 text-right text-sm">
                  {stock.total_qty} pieces · stock value{" "}
                  <span className="font-semibold">{formatRs(stock.total_value_paisa)}</span>
                  {!q && !low && stock.total_value_paisa !== stock.inventory_account_paisa && (
                    <span className="text-alert">
                      {" "}
                      · Inventory account {formatRs(stock.inventory_account_paisa)} differs
                    </span>
                  )}
                </p>
              )}
              <Pager
                mode="offset"
                total={stock?.total ?? 0}
                page={page}
                pageSize={pageSize}
                onPageChange={setPage}
                onPageSizeChange={(size) => {
                  setPageSize(size);
                  setPage(1);
                }}
              />
            </div>
          }
        />
      </section>
      {ledgerOf && <StockLedger variantId={ledgerOf.id} name={ledgerOf.name} />}
      {canEdit && (
        <>
          <section className="flex flex-col gap-2">
            <h2 className="text-base font-medium">Stock adjustment</h2>
            <AdjustmentForm onSaved={changed} />
          </section>
          <section className="flex flex-col gap-2">
            <h2 className="text-base font-medium">Opening stock</h2>
            <OpeningStockForm onSaved={changed} />
          </section>
        </>
      )}
    </div>
  );
}
