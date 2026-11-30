"use client";

import { useEffect, useState, type ReactNode } from "react";
import { Button } from "@/components/ui/button";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";

/**
 * Server-paged list (D-047) of classes or subjects with search and an Archived switch.
 * `version` reloads it after a change.
 */
export function AcademicList<Row extends { id: string }>({
  endpoint,
  caption,
  columns,
  version,
  emptyMessage,
  toolbar,
}: {
  endpoint: "/api/v1/classes" | "/api/v1/subjects";
  caption: string;
  columns: Column<Row>[];
  version: number;
  emptyMessage: string;
  toolbar?: ReactNode;
}) {
  const [rows, setRows] = useState<Row[]>([]);
  const [total, setTotal] = useState(0);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [retry, setRetry] = useState(0);
  const [q, setQ] = useState("");
  const [search, setSearch] = useState("");
  const [archived, setArchived] = useState(false);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({
      page: String(page),
      pageSize: String(pageSize),
      archived: archived ? "1" : "0",
    });
    if (search) query.set("q", search);
    setStatus("loading");
    apiFetch<{ data: { rows: Row[]; total: number } }>(`${endpoint}?${query.toString()}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [endpoint, page, pageSize, search, archived, version, retry]);

  return (
    <div className="flex flex-col gap-3">
      <form
        className="flex flex-wrap items-end gap-3"
        onSubmit={(event) => {
          event.preventDefault();
          setPage(1);
          setSearch(q.trim());
        }}
      >
        <Input
          label="Search"
          value={q}
          onChange={(event) => setQ(event.target.value)}
          className="w-full sm:w-64"
        />
        <Button type="submit" variant="secondary">
          Search
        </Button>
        <label className="flex items-center gap-2 pb-2 text-sm">
          <input
            type="checkbox"
            className="size-4 accent-primary"
            checked={archived}
            onChange={(event) => {
              setPage(1);
              setArchived(event.target.checked);
            }}
          />
          Show archived
        </label>
        {toolbar}
      </form>
      <DataTable
        caption={caption}
        columns={columns}
        rows={rows}
        rowKey={(row) => row.id}
        status={status}
        onRetry={() => setRetry((value) => value + 1)}
        emptyMessage={archived ? "Nothing archived." : emptyMessage}
        footer={
          <Pager
            mode="offset"
            total={total}
            page={page}
            pageSize={pageSize}
            onPageChange={setPage}
            onPageSizeChange={(size) => {
              setPageSize(size);
              setPage(1);
            }}
          />
        }
      />
    </div>
  );
}
