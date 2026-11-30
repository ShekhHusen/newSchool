"use client";

import { useState, type FormEvent } from "react";
import { ChevronLeft, ChevronRight, ChevronsLeft } from "lucide-react";
import { formatCount } from "@/lib/format";
import { pageCount, PAGE_SIZES } from "@/lib/paging";
import { Button } from "./button";

type Common = {
  total: number;
  pageSize: number;
  onPageSizeChange: (size: number) => void;
};

type OffsetPagerProps = Common & {
  mode: "offset";
  page: number;
  onPageChange: (page: number) => void;
};

type KeysetPagerProps = Common & {
  mode: "keyset";
  /** Rows on the current page. */
  shown: number;
  isFirst: boolean;
  hasNext: boolean;
  onNext: () => void;
  onFirst: () => void;
};

/** Pager under every list (D-047): rows per page, page x of y, total, page jump. */
export function Pager(props: OffsetPagerProps | KeysetPagerProps) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-2 text-sm text-ink-muted">
      <label className="flex items-center gap-2">
        Rows
        <select
          value={props.pageSize}
          onChange={(event) => props.onPageSizeChange(Number(event.target.value))}
          className="h-tap rounded border border-line-strong bg-surface px-1 text-ink sm:h-8"
        >
          {PAGE_SIZES.map((size) => (
            <option key={size} value={size}>
              {size}
            </option>
          ))}
        </select>
      </label>
      {props.mode === "offset" ? <OffsetControls {...props} /> : <KeysetControls {...props} />}
    </div>
  );
}

function OffsetControls({ page, pageSize, total, onPageChange }: OffsetPagerProps) {
  const pages = pageCount(total, pageSize);
  const [jump, setJump] = useState("");

  function submitJump(event: FormEvent) {
    event.preventDefault();
    const target = Number(jump);
    if (Number.isInteger(target) && target >= 1 && target <= pages) onPageChange(target);
    setJump("");
  }

  return (
    <div className="flex items-center gap-1">
      <span className="mr-1">
        Page {formatCount(page)} of {formatCount(pages)} · {formatCount(total)} rows
      </span>
      <Button
        variant="ghost"
        size="icon"
        aria-label="Previous page"
        disabled={page <= 1}
        onClick={() => onPageChange(page - 1)}
      >
        <ChevronLeft className="size-4" aria-hidden />
      </Button>
      <Button
        variant="ghost"
        size="icon"
        aria-label="Next page"
        disabled={page >= pages}
        onClick={() => onPageChange(page + 1)}
      >
        <ChevronRight className="size-4" aria-hidden />
      </Button>
      <form onSubmit={submitJump} className="flex items-center gap-1">
        <input
          aria-label="Go to page"
          inputMode="numeric"
          placeholder="Page"
          value={jump}
          onChange={(event) => setJump(event.target.value)}
          className="h-tap w-16 rounded border border-line-strong bg-surface px-2 text-ink sm:h-8"
        />
      </form>
    </div>
  );
}

function KeysetControls({ total, shown, isFirst, hasNext, onNext, onFirst }: KeysetPagerProps) {
  return (
    <div className="flex items-center gap-1">
      <span className="mr-1">
        {formatCount(shown)} shown · {formatCount(total)} rows
      </span>
      <Button
        variant="ghost"
        size="icon"
        aria-label="First page"
        disabled={isFirst}
        onClick={onFirst}
      >
        <ChevronsLeft className="size-4" aria-hidden />
      </Button>
      <Button
        variant="ghost"
        size="icon"
        aria-label="Next page"
        disabled={!hasNext}
        onClick={onNext}
      >
        <ChevronRight className="size-4" aria-hidden />
      </Button>
    </div>
  );
}
