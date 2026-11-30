"use client";

import { useEffect, useId, useRef, useState, type KeyboardEvent } from "react";
import { cn } from "@/lib/cn";
import { controlClass } from "./field";

export type AsyncOption = { value: string; label: string };

type Props = {
  label: string;
  /** GET endpoint (may already hold a query) taking q= and returning { data: { rows: AsyncOption[] } } (max 20). */
  endpoint: string;
  value: AsyncOption | null;
  onChange: (option: AsyncOption | null) => void;
  placeholder?: string;
  minChars?: number;
};

const SEARCH_DELAY_MS = 250;

/** Search box for long lists such as students, items or suppliers (D-047). */
export function AsyncSelect({
  label,
  endpoint,
  value,
  onChange,
  placeholder = "Type to search",
  minChars = 1,
}: Props) {
  const id = useId();
  const listId = `${id}-list`;
  const [text, setText] = useState(value?.label ?? "");
  const [open, setOpen] = useState(false);
  const [options, setOptions] = useState<AsyncOption[]>([]);
  const [active, setActive] = useState(0);
  const [status, setStatus] = useState<"idle" | "loading" | "error">("idle");
  const rootRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open || text.trim().length < minChars) return;
    const controller = new AbortController();
    const timer = window.setTimeout(async () => {
      setStatus("loading");
      try {
        const joiner = endpoint.includes("?") ? "&" : "?";
        const response = await fetch(`${endpoint}${joiner}q=${encodeURIComponent(text.trim())}`, {
          signal: controller.signal,
        });
        if (!response.ok) throw new Error(String(response.status));
        const body = (await response.json()) as { data: { rows: AsyncOption[] } };
        setOptions(body.data.rows);
        setActive(0);
        setStatus("idle");
      } catch {
        if (!controller.signal.aborted) setStatus("error");
      }
    }, SEARCH_DELAY_MS);
    return () => {
      controller.abort();
      window.clearTimeout(timer);
    };
  }, [text, open, endpoint, minChars]);

  useEffect(() => {
    const onPointerDown = (event: MouseEvent) => {
      if (!rootRef.current?.contains(event.target as Node)) setOpen(false);
    };
    document.addEventListener("mousedown", onPointerDown);
    return () => document.removeEventListener("mousedown", onPointerDown);
  }, []);

  function choose(option: AsyncOption) {
    onChange(option);
    setText(option.label);
    setOpen(false);
  }

  function onKeyDown(event: KeyboardEvent<HTMLInputElement>) {
    if (event.key === "ArrowDown") {
      event.preventDefault();
      setOpen(true);
      setActive((index) => Math.min(index + 1, options.length - 1));
    } else if (event.key === "ArrowUp") {
      event.preventDefault();
      setActive((index) => Math.max(index - 1, 0));
    } else if (event.key === "Enter" && open && options[active]) {
      event.preventDefault();
      choose(options[active]);
    } else if (event.key === "Escape") {
      setOpen(false);
    }
  }

  const tooShort = text.trim().length < minChars;
  return (
    <div ref={rootRef} className="relative flex flex-col gap-1">
      <label htmlFor={id} className="text-sm font-medium text-ink">
        {label}
      </label>
      <input
        id={id}
        role="combobox"
        aria-expanded={open}
        aria-controls={listId}
        aria-autocomplete="list"
        aria-activedescendant={open && options[active] ? `${listId}-${active}` : undefined}
        autoComplete="off"
        placeholder={placeholder}
        value={text}
        onFocus={() => setOpen(true)}
        onKeyDown={onKeyDown}
        onChange={(event) => {
          setText(event.target.value);
          setOpen(true);
          if (value) onChange(null);
        }}
        className={controlClass(false)}
      />
      {open && (
        <ul
          id={listId}
          role="listbox"
          className="absolute top-full z-40 mt-1 max-h-64 w-full overflow-y-auto rounded border border-line bg-surface py-1 shadow-pop"
        >
          {tooShort ? (
            <li className="px-3 py-2 text-sm text-ink-muted">{placeholder}</li>
          ) : status === "error" ? (
            <li className="px-3 py-2 text-sm text-alert">Could not search. Try again.</li>
          ) : status === "loading" && options.length === 0 ? (
            <li className="px-3 py-2 text-sm text-ink-muted">Searching…</li>
          ) : options.length === 0 ? (
            <li className="px-3 py-2 text-sm text-ink-muted">No matches.</li>
          ) : (
            options.map((option, index) => (
              <li
                key={option.value}
                id={`${listId}-${index}`}
                role="option"
                aria-selected={index === active}
                onMouseDown={(event) => {
                  event.preventDefault();
                  choose(option);
                }}
                onMouseEnter={() => setActive(index)}
                className={cn(
                  "flex h-tap cursor-pointer items-center px-3 text-base sm:h-row",
                  index === active ? "bg-primary-soft text-primary" : "text-ink",
                )}
              >
                {option.label}
              </li>
            ))
          )}
        </ul>
      )}
    </div>
  );
}
