"use client";

import { useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { formatRs } from "@/lib/format";
import { MasterTable, type MasterRow } from "../../setup/master-table";
import { ArchiveButton } from "../archive-button";

const status = (row: MasterRow) =>
  row.is_active ? <Badge tone="primary">Active</Badge> : <Badge>Archived</Badge>;

/**
 * Items (books, t-shirt, tie, belt, jacket…) with a category and optional sizes. An item
 * without sizes keeps its prices on one "Standard" size. Used items and sizes are
 * archived; only unused ones can be deleted (FR-34).
 */
export function ItemsPage({ canEdit }: { canEdit: boolean }) {
  const [showArchived, setShowArchived] = useState(false);
  const [selected, setSelected] = useState<MasterRow | null>(null);
  const [version, setVersion] = useState(0);

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Items</h1>
        <label className="flex items-center gap-2 text-sm">
          <input
            type="checkbox"
            checked={showArchived}
            onChange={(event) => setShowArchived(event.target.checked)}
          />
          Show archived
        </label>
      </div>
      <MasterTable
        key={version}
        screen="items"
        endpoint="/api/v1/items"
        title="Items"
        addLabel="Add item"
        canEdit={canEdit}
        canDelete
        deleteSummary="This item was never bought, sold or counted, so it is removed from the list."
        filters={showArchived ? { archived: "1" } : {}}
        emptyMessage="No item yet."
        rowActions={(row, reload) => (
          <>
            {row.has_variants === true && (
              <Button size="sm" variant="ghost" onClick={() => setSelected(row)}>
                Sizes
              </Button>
            )}
            {canEdit && (
              <ArchiveButton
                endpoint={`/api/v1/items/${row.id}/archive`}
                active={row.is_active === true}
                what="item"
                onDone={reload}
              />
            )}
          </>
        )}
        columns={[
          { key: "name", header: "Item", primary: true, cell: (row) => String(row.name) },
          { key: "category", header: "Category", cell: (row) => String(row.category) },
          {
            key: "sizes",
            header: "Sizes",
            lowPriority: true,
            cell: (row) => (row.has_variants ? String(row.sizes) : "—"),
          },
          { key: "stock", header: "Stock", numeric: true, cell: (row) => String(row.stock_qty) },
          {
            key: "value",
            header: "Value",
            numeric: true,
            lowPriority: true,
            cell: (row) => formatRs(Number(row.stock_value_paisa ?? 0)),
          },
          { key: "status", header: "Status", cell: status },
        ]}
      />
      {selected && (
        <MasterTable
          key={String(selected.id)}
          screen="item_variants"
          endpoint={`/api/v1/items/${selected.id}/variants`}
          itemEndpoint={(id) => `/api/v1/item-variants/${id}`}
          title={`Sizes of ${String(selected.name)}`}
          addLabel="Add size"
          canEdit={canEdit}
          canDelete
          deleteSummary="This size was never bought, sold or counted, so it is removed."
          emptyMessage="No size yet. Add S, M, L or 28, 30, 32…"
          onChanged={() => setVersion((value) => value + 1)}
          rowActions={(row, reload) =>
            canEdit ? (
              <ArchiveButton
                endpoint={`/api/v1/item-variants/${row.id}/archive`}
                active={row.is_active === true}
                what="size"
                onDone={reload}
              />
            ) : null
          }
          columns={[
            { key: "label", header: "Size", primary: true, cell: (row) => String(row.label) },
            {
              key: "buy",
              header: "Purchase price",
              numeric: true,
              lowPriority: true,
              cell: (row) => formatRs(Number(row.purchase_price_paisa ?? 0)),
            },
            {
              key: "sell",
              header: "Sale price",
              numeric: true,
              cell: (row) => formatRs(Number(row.sale_price_paisa ?? 0)),
            },
            { key: "stock", header: "Stock", numeric: true, cell: (row) => String(row.stock_qty) },
            {
              key: "reorder",
              header: "Reorder at",
              numeric: true,
              lowPriority: true,
              cell: (row) => String(row.reorder_level),
            },
            { key: "status", header: "Status", cell: status },
          ]}
        />
      )}
    </div>
  );
}
