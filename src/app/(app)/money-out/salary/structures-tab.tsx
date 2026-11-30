"use client";

import { useState } from "react";
import { Plus, Trash2 } from "lucide-react";
import { paisaOf } from "@/components/money/money-fields";
import { MonthPicker, monthLabel, monthStartAd, rupeesText, useApi, type BsMonth } from "@/components/salary/salary-ui";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { useListParams } from "@/components/ui/use-list-params";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { currentBsMonth } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";

type Component = { name: string; kind: "earning" | "deduction"; amount_paisa?: number; percent_bp?: number };
type Row = {
  id: string;
  code: string;
  full_name: string;
  employment_type: string;
  designation: string;
  structure_id: string | null;
  bs_year: number | null;
  bs_month: number | null;
  pay_basis: "monthly" | "daily" | null;
  basic_paisa: number | null;
  components: Component[] | null;
  ssf_opt_in: boolean | null;
  pf_opt_in: boolean | null;
  monthly_tax_paisa: number | null;
  gross_paisa: number | null;
  versions: number;
  next_from: string | null;
};
type List = { total: number; without_structure: number; total_gross_paisa: number; rows: Row[] };
type History = (Component & {
  id: string;
  bs_year: number;
  bs_month: number;
  basic_paisa: number;
  gross_paisa: number;
  components: Component[];
  ssf_opt_in: boolean;
  pf_opt_in: boolean;
  monthly_tax_paisa: number;
  note: string | null;
  used: boolean;
  pay_basis: string;
})[];

type Line = { name: string; kind: "earning" | "deduction"; mode: "amount" | "percent"; value: string };

const toLines = (components: Component[] | null): Line[] =>
  (components ?? []).map((component) => ({
    name: component.name,
    kind: component.kind,
    mode: component.percent_bp !== undefined ? "percent" : "amount",
    value:
      component.percent_bp !== undefined ? String(component.percent_bp / 100) : rupeesText(component.amount_paisa),
  }));

/** Percent text (two decimals) → basis points, or null. */
const basisPoints = (text: string) => {
  const value = Number(text);
  return Number.isFinite(value) && value > 0 && /^\d+(\.\d{1,2})?$/.test(text.trim()) ? Math.round(value * 100) : null;
};

function componentsOf(lines: Line[]): Component[] | null {
  const out: Component[] = [];
  for (const line of lines) {
    if (!line.name.trim()) return null;
    if (line.mode === "percent") {
      const bp = basisPoints(line.value);
      if (bp === null) return null;
      out.push({ name: line.name.trim(), kind: line.kind, percent_bp: bp });
    } else {
      const paisa = paisaOf(line.value);
      if (!paisa) return null;
      out.push({ name: line.name.trim(), kind: line.kind, amount_paisa: paisa });
    }
  }
  return out;
}

/** Structure form (FIELDS Masters §27): from the 1st of a BS month; an increment is a later month. */
function StructureForm({ row, onClose, onSaved }: { row: Row; onClose: () => void; onSaved: () => void }) {
  const toast = useToast();
  const daily = row.employment_type === "daily_wage";
  const [month, setMonth] = useState<BsMonth>(currentBsMonth());
  const [basic, setBasic] = useState(rupeesText(row.basic_paisa));
  const [lines, setLines] = useState<Line[]>(toLines(row.components));
  const [ssf, setSsf] = useState(Boolean(row.ssf_opt_in));
  const [pf, setPf] = useState(Boolean(row.pf_opt_in));
  const [tax, setTax] = useState(rupeesText(row.monthly_tax_paisa));
  const [note, setNote] = useState("");
  const [confirming, setConfirming] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const basicPaisa = paisaOf(basic);
  const taxPaisa = paisaOf(tax);
  const components = componentsOf(lines);
  const valid = (basicPaisa ?? 0) > 0 && taxPaisa !== null && components !== null;
  const set = (index: number, patch: Partial<Line>) =>
    setLines((all) => all.map((line, at) => (at === index ? { ...line, ...patch } : line)));

  async function save() {
    try {
      await apiFetch("/api/v1/salary/structures", {
        method: "POST",
        json: {
          employeeId: row.id,
          effectiveFrom: monthStartAd(month),
          basic_paisa: basicPaisa,
          components,
          ssf,
          pf,
          monthly_tax_paisa: taxPaisa ?? 0,
          note,
        },
      });
      setConfirming(false);
      toast.show(`Salary structure of ${row.full_name} saved from ${monthLabel(month.year, month.month)}.`);
      onSaved();
    } catch (cause) {
      setConfirming(false);
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    }
  }

  return (
    <Modal
      open
      size="lg"
      onClose={onClose}
      title={`Salary structure · ${row.full_name} (${row.code})`}
      footer={
        <>
          <Button variant="secondary" onClick={onClose}>
            Cancel
          </Button>
          <Button disabled={!valid} onClick={() => setConfirming(true)}>
            Save
          </Button>
        </>
      }
    >
      <div className="grid gap-3 sm:grid-cols-2">
        <MonthPicker label="Effective from (1st of)" value={month} onChange={setMonth} />
        <Input
          label={daily ? "Daily rate (Rs.)" : "Basic salary per month (Rs.)"}
          required
          inputMode="decimal"
          value={basic}
          onChange={(event) => setBasic(event.target.value)}
        />
      </div>
      <p className="mt-2 text-sm text-ink-muted">
        {daily
          ? "Daily wage: paid per payable day. Only fixed deductions here; give allowances as one-time earnings."
          : "Earnings are paid by payable days; a percent is of basic. Deductions are fixed each month."}
      </p>
      <div className="mt-3 flex flex-col gap-2">
        {lines.map((line, index) => (
          <div key={index} className="grid items-end gap-2 sm:grid-cols-[2fr_1fr_1fr_1fr_auto]">
            <Input label="Component" value={line.name} maxLength={60} onChange={(event) => set(index, { name: event.target.value })} />
            <Select
              label="Type"
              value={line.kind}
              onChange={(event) => set(index, { kind: event.target.value as Line["kind"] })}
              options={daily ? [{ value: "deduction", label: "Deduction" }] : [
                { value: "earning", label: "Earning" },
                { value: "deduction", label: "Deduction" },
              ]}
            />
            <Select
              label="As"
              value={line.mode}
              onChange={(event) => set(index, { mode: event.target.value as Line["mode"] })}
              options={daily ? [{ value: "amount", label: "Amount" }] : [
                { value: "amount", label: "Amount (Rs.)" },
                { value: "percent", label: "% of basic" },
              ]}
            />
            <Input label={line.mode === "percent" ? "Percent" : "Amount (Rs.)"} inputMode="decimal" value={line.value} onChange={(event) => set(index, { value: event.target.value })} />
            <Button variant="ghost" aria-label={`Remove ${line.name || "component"}`} onClick={() => setLines((all) => all.filter((_, at) => at !== index))}>
              <Trash2 className="size-4" aria-hidden />
            </Button>
          </div>
        ))}
        <div>
          <Button
            variant="secondary"
            size="sm"
            disabled={lines.length >= 20}
            onClick={() => setLines((all) => [...all, { name: "", kind: daily ? "deduction" : "earning", mode: "amount", value: "" }])}
          >
            <Plus className="size-4" aria-hidden /> Add component
          </Button>
        </div>
      </div>
      <div className="mt-3 grid gap-3 sm:grid-cols-3">
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" checked={ssf} onChange={(event) => setSsf(event.target.checked)} /> SSF (opted in)
        </label>
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" checked={pf} onChange={(event) => setPf(event.target.checked)} /> PF (opted in)
        </label>
        <Input label="Income tax per month (Rs.)" inputMode="decimal" value={tax} onChange={(event) => setTax(event.target.value)} />
        <Input label="Note" value={note} maxLength={300} onChange={(event) => setNote(event.target.value)} />
      </div>
      {error && (
        <p role="alert" className="mt-2 text-sm text-alert">
          {error}
        </p>
      )}
      <ConfirmDialog
        open={confirming}
        tone="primary"
        title="Save salary structure?"
        summary={`${row.full_name}: ${daily ? "daily rate" : "basic"} ${formatRs(basicPaisa ?? 0)} from 1 ${monthLabel(month.year, month.month)}. Earlier months keep their structure.`}
        confirmLabel="Save"
        onCancel={() => setConfirming(false)}
        onConfirm={save}
      />
    </Modal>
  );
}

function HistoryDialog({ row, onClose }: { row: Row; onClose: () => void }) {
  const { data, status } = useApi<History>(`/api/v1/salary/structures/${row.id}`);
  return (
    <Modal open onClose={onClose} size="lg" title={`Salary history · ${row.full_name}`}>
      <DataTable
        caption="Salary structure history"
        status={status}
        rows={data ?? []}
        rowKey={(item) => item.id}
        emptyMessage="No salary structure yet."
        columns={[
          { key: "from", header: "From", primary: true, cell: (item) => monthLabel(item.bs_year, item.bs_month) },
          { key: "basic", header: item0(row), numeric: true, cell: (item) => formatRs(item.basic_paisa) },
          { key: "gross", header: "Monthly gross", numeric: true, cell: (item) => formatRs(item.gross_paisa) },
          {
            key: "parts",
            header: "Components",
            lowPriority: true,
            cell: (item) =>
              item.components
                .map((c) => `${c.name} ${c.percent_bp !== undefined ? `${c.percent_bp / 100} %` : formatRs(c.amount_paisa ?? 0)}${c.kind === "deduction" ? " (ded.)" : ""}`)
                .join(", ") || "—",
          },
          {
            key: "stat",
            header: "Statutory",
            lowPriority: true,
            cell: (item) =>
              [item.ssf_opt_in && "SSF", item.pf_opt_in && "PF", item.monthly_tax_paisa > 0 && `Tax ${formatRs(item.monthly_tax_paisa)}`]
                .filter(Boolean)
                .join(", ") || "None",
          },
          { key: "used", header: "", cell: (item) => (item.used ? <Badge>Used by a verified run</Badge> : null) },
        ]}
      />
    </Modal>
  );
}

const item0 = (row: Row) => (row.employment_type === "daily_wage" ? "Daily rate" : "Basic");

/** Salary structures of active staff (FR-50, FR-51). O/A edit; M views. */
export function StructuresTab({ canEdit }: { canEdit: boolean }) {
  const { params, update } = useListParams();
  const [version, setVersion] = useState(0);
  const [editing, setEditing] = useState<Row | null>(null);
  const [history, setHistory] = useState<Row | null>(null);
  const query = new URLSearchParams({ page: String(params.page), pageSize: String(params.pageSize), q: params.q });
  const { data, status } = useApi<List>(`/api/v1/salary/structures?${query.toString()}`, version);
  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-end gap-3">
        <Input label="Search employee" value={params.q} onChange={(event) => update({ q: event.target.value, page: 1 })} />
        {data && (
          <p className="text-sm text-ink-muted">
            {data.total} staff · without a structure {data.without_structure} · monthly gross{" "}
            <span className="font-semibold text-ink">{formatRs(data.total_gross_paisa)}</span>
          </p>
        )}
      </div>
      <DataTable
        caption="Salary structures"
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        emptyMessage="No active employees."
        columns={[
          { key: "name", header: "Employee", primary: true, cell: (row) => `${row.full_name} (${row.code})` },
          { key: "type", header: "Type", lowPriority: true, cell: (row) => row.employment_type.replace("_", " ") },
          { key: "from", header: "Since", cell: (row) => (row.bs_year ? monthLabel(row.bs_year, row.bs_month ?? 1) : <Badge tone="alert">No structure</Badge>) },
          {
            key: "gross",
            header: "Monthly gross",
            numeric: true,
            cell: (row) => (row.gross_paisa === null ? "—" : `${formatRs(row.gross_paisa)}${row.pay_basis === "daily" ? " / day" : ""}`),
          },
          {
            key: "stat",
            header: "SSF / PF / tax",
            lowPriority: true,
            cell: (row) =>
              [row.ssf_opt_in && "SSF", row.pf_opt_in && "PF", (row.monthly_tax_paisa ?? 0) > 0 && "Tax"].filter(Boolean).join(", ") || "None",
          },
          {
            key: "next",
            header: "Next",
            lowPriority: true,
            cell: (row) => (row.next_from ? <Badge tone="primary">Increment scheduled</Badge> : null),
          },
          {
            key: "actions",
            header: "",
            cell: (row) => (
              <div className="flex gap-1">
                <Button size="sm" variant="ghost" onClick={() => setHistory(row)}>
                  History ({row.versions})
                </Button>
                {canEdit && (
                  <Button size="sm" variant="secondary" onClick={() => setEditing(row)}>
                    {row.structure_id ? "Increment / change" : "Set salary"}
                  </Button>
                )}
              </div>
            ),
          },
        ]}
        footer={
          <Pager
            mode="offset"
            total={data?.total ?? 0}
            page={params.page}
            pageSize={params.pageSize}
            onPageChange={(page) => update({ page })}
            onPageSizeChange={(pageSize) => update({ pageSize })}
          />
        }
      />
      {editing && (
        <StructureForm
          row={editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            setVersion((value) => value + 1);
          }}
        />
      )}
      {history && <HistoryDialog row={history} onClose={() => setHistory(null)} />}
    </div>
  );
}
