"use client";

import { ProvisionalNote } from "@/components/ui/provisional-note";
import { bsYearOf } from "@/lib/calendar-status";
import { useEffect, useState, type FormEvent } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, formatBs } from "@/lib/dates-bs";
import type { YearKind, YearRow } from "@/modules/organization/schemas";

const TITLES: Record<YearKind, string> = { fiscal: "Fiscal years", academic: "Academic years" };
const STATUS_TONE = { open: "primary", draft: "neutral", closed: "alert" } as const;

/**
 * Years (FIELDS §2-3): dates come from the BS calendar (Baisakh 1 to the end of
 * Chaitra) and are created automatically; only the label is editable (FR-83).
 */
export function YearsPanel({ kind, canEdit }: { kind: YearKind; canEdit: boolean }) {
  const toast = useToast();
  const [rows, setRows] = useState<YearRow[]>([]);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [editing, setEditing] = useState<YearRow | null>(null);
  const [label, setLabel] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    setStatus("loading");
    apiFetch<{ data: { rows: YearRow[] } }>(`/api/v1/${kind}-years`, { signal: controller.signal })
      .then((body) => {
        setRows(body.data.rows);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [kind, version]);

  async function save(event: FormEvent) {
    event.preventDefault();
    if (!editing) return;
    setSaving(true);
    setError(null);
    try {
      await apiFetch(`/api/v1/${kind}-years/${editing.id}`, { method: "PATCH", json: { label } });
      setEditing(null);
      setVersion((value) => value + 1);
      toast.show("Label saved.");
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  }

  const columns: Column<YearRow>[] = [
    {
      key: "label",
      header: "Label",
      primary: true,
      cell: (row) => (
        <span className="flex flex-col">
          {row.label_bs}
          <ProvisionalNote year={bsYearOf(row.label_bs)} />
        </span>
      ),
    },
    { key: "start", header: "Start", cell: (row) => formatBs(adToBs(row.start_date)) },
    { key: "end", header: "End", cell: (row) => formatBs(adToBs(row.end_date)) },
    {
      key: "status",
      header: "Status",
      cell: (row) => (
        <Badge tone={STATUS_TONE[row.status]}>
          {row.status[0]!.toUpperCase() + row.status.slice(1)}
        </Badge>
      ),
    },
    ...(canEdit
      ? [
          {
            key: "edit",
            header: "",
            cell: (row: YearRow) => (
              <Button
                variant="ghost"
                size="sm"
                onClick={() => {
                  setEditing(row);
                  setLabel(row.label_bs);
                  setError(null);
                }}
              >
                Edit label
              </Button>
            ),
          },
        ]
      : []),
  ];

  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-lg font-medium">{TITLES[kind]}</h2>
      <DataTable
        caption={TITLES[kind]}
        columns={columns}
        rows={rows}
        rowKey={(row) => row.id}
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No years yet. They are created automatically when the Owner or Accountant opens the app."
      />
      <Modal
        open={editing !== null}
        onClose={() => setEditing(null)}
        dismissible={!saving}
        title="Edit year label"
        footer={
          <>
            <Button variant="secondary" onClick={() => setEditing(null)} disabled={saving}>
              Cancel
            </Button>
            <Button type="submit" form={`year-form-${kind}`} loading={saving}>
              Save
            </Button>
          </>
        }
      >
        <form id={`year-form-${kind}`} onSubmit={save} className="flex flex-col gap-2">
          <Input
            label="Label"
            value={label}
            maxLength={20}
            onChange={(event) => setLabel(event.target.value)}
            hint="Only the label changes; dates and entries stay."
            error={error ?? undefined}
            required
            autoFocus
          />
        </form>
      </Modal>
    </section>
  );
}
