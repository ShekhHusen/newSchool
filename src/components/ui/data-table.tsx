import type { ReactNode } from "react";
import { AlertTriangle } from "lucide-react";
import { cn } from "@/lib/cn";
import { Button } from "./button";
import { EmptyState } from "./empty-state";

export type Column<Row> = {
  key: string;
  header: string;
  cell: (row: Row) => ReactNode;
  /** Money and counts: right-aligned with tabular numerals (DESIGN §4). */
  numeric?: boolean;
  /** Hidden on medium screens (640-1023 px) to save width. */
  lowPriority?: boolean;
  /** Shown as the card title on phones. */
  primary?: boolean;
};

export type DataTableProps<Row> = {
  columns: readonly Column<Row>[];
  rows: readonly Row[];
  rowKey: (row: Row) => string;
  caption: string;
  status?: "loading" | "error" | "ready";
  errorMessage?: string;
  onRetry?: () => void;
  emptyMessage?: string;
  /** Pager and totals; server paging arrives in T0.8 (D-047). */
  footer?: ReactNode;
};

const SKELETON_ROWS = 5;

/** Table on screens from 640 px; stacked cards on phones (DESIGN §3). */
export function DataTable<Row>({
  columns,
  rows,
  rowKey,
  caption,
  status = "ready",
  errorMessage = "Could not load. Check the connection and try again.",
  onRetry,
  emptyMessage = "Nothing to show.",
  footer,
}: DataTableProps<Row>) {
  const titleColumn = columns.find((column) => column.primary) ?? columns[0];
  const detailColumns = columns.filter((column) => column !== titleColumn);

  let body: ReactNode;
  if (status === "loading") {
    body = <LoadingRows />;
  } else if (status === "error") {
    body = (
      <EmptyState
        icon={AlertTriangle}
        message={errorMessage}
        action={
          onRetry && (
            <Button variant="secondary" size="sm" onClick={onRetry}>
              Try again
            </Button>
          )
        }
      />
    );
  } else if (rows.length === 0) {
    body = <EmptyState message={emptyMessage} />;
  }

  return (
    <div className="rounded border border-line bg-surface">
      {body ?? (
        <>
          <div className="hidden max-h-[70vh] overflow-auto sm:block">
            <table className="w-full border-collapse text-sm">
              <caption className="sr-only">{caption}</caption>
              <thead className="sticky top-0 z-10 bg-bg">
                <tr>
                  {columns.map((column) => (
                    <th
                      key={column.key}
                      scope="col"
                      className={cn(
                        "h-row border-b border-line px-3 text-left font-medium text-ink-muted",
                        column.numeric && "text-right",
                        column.lowPriority && "hidden lg:table-cell",
                      )}
                    >
                      {column.header}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {rows.map((row) => (
                  <tr
                    key={rowKey(row)}
                    className="border-b border-line last:border-b-0 hover:bg-bg"
                  >
                    {columns.map((column) => (
                      <td
                        key={column.key}
                        className={cn(
                          "h-row px-3 text-ink",
                          column.numeric && "text-right tabular-nums",
                          column.lowPriority && "hidden lg:table-cell",
                        )}
                      >
                        {column.cell(row)}
                      </td>
                    ))}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          <ul className="divide-y divide-line sm:hidden" aria-label={caption}>
            {rows.map((row) => (
              <li key={rowKey(row)} className="flex flex-col gap-1 px-3 py-2">
                {titleColumn && (
                  <div className="text-base font-medium text-ink">{titleColumn.cell(row)}</div>
                )}
                <dl className="grid grid-cols-2 gap-x-3 gap-y-0.5 text-sm">
                  {detailColumns.map((column) => (
                    <div key={column.key} className="contents">
                      <dt className="text-ink-muted">{column.header}</dt>
                      <dd className={cn("text-ink", column.numeric && "text-right tabular-nums")}>
                        {column.cell(row)}
                      </dd>
                    </div>
                  ))}
                </dl>
              </li>
            ))}
          </ul>
        </>
      )}
      {footer && <div className="border-t border-line px-3 py-2">{footer}</div>}
    </div>
  );
}

function LoadingRows() {
  return (
    <div className="flex flex-col gap-3 p-3" aria-busy="true" aria-label="Loading">
      {Array.from({ length: SKELETON_ROWS }, (_, index) => (
        <div key={index} className="h-4 animate-pulse rounded bg-line" />
      ))}
    </div>
  );
}
