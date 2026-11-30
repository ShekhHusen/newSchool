"use client";

import { useState } from "react";
import { MoreHorizontal } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Popover } from "@/components/ui/popover";

/** "⋯" menu for a row. */
export function RowActions({
  label,
  items,
}: {
  label: string;
  items: { label: string; run: () => void }[];
}) {
  const [open, setOpen] = useState(false);
  return (
    <Popover
      open={open}
      onOpenChange={setOpen}
      align="end"
      label={label}
      anchor={
        <Button
          variant="ghost"
          size="icon"
          aria-label={label}
          aria-expanded={open}
          onClick={() => setOpen((value) => !value)}
        >
          <MoreHorizontal className="size-4" aria-hidden />
        </Button>
      }
    >
      <ul className="flex min-w-40 flex-col py-1">
        {items.map((item) => (
          <li key={item.label}>
            <button
              type="button"
              className="w-full px-3 py-2 text-left text-sm hover:bg-bg"
              onClick={() => {
                setOpen(false);
                item.run();
              }}
            >
              {item.label}
            </button>
          </li>
        ))}
      </ul>
    </Popover>
  );
}
