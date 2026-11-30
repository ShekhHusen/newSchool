"use client";

import { useState } from "react";
import Link from "@/components/ui/app-link";
import { useFormConfig } from "@/components/form-config/use-form-config";
import {
  MonthPicker,
  STATUS_LABELS,
  monthLabel,
  previousMonth,
  useApi,
  type BsMonth,
} from "@/components/salary/salary-ui";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { useToast } from "@/components/ui/toast";
import { useListParams } from "@/components/ui/use-list-params";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { currentBsMonth } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { PayDialog } from "./pay-dialog";

type Run = {
  id: string;
  status: string;
  basis: string;
  treat_unmarked_present: boolean;
  period_end: string;
  calculated_at: string;
  rejection_note: string | null;
  stale: boolean;
  entry_no: number | null;
  requested_by_name: string | null;
  verified_by_name: string | null;
};
type Totals = {
  slips: number;
  earned_paisa: number;
  onetime_earnings_paisa: number;
  employee_statutory_paisa: number;
  tax_paisa: number;
  employer_statutory_paisa: number;
  other_deductions_paisa: number;
  advance_recovery_paisa: number;
  net_paisa: number;
  paid_paisa: number;
  unmarked_days: number;
  negative: number;
};
type Slip = {
  id: string;
  employee_id: string;
  code: string;
  full_name: string;
  pay_basis: string;
  payable_days: number;
  basis_days: number;
  unmarked_days: number;
  earned_paisa: number;
  onetime_earnings_paisa: number;
  employee_statutory_paisa: number;
  tax_paisa: number;
  fixed_deductions_paisa: number;
  onetime_deductions_paisa: number;
  advance_recovery_paisa: number;
  net_paisa: number;
  paid_paisa: number;
  remark: string | null;
};
type Detail = { run: Run | null; totals: Totals | null; total: number; rows: Slip[] };
type Calculated = {
  slips: number;
  unmarkedDays: number;
  withoutStructure: { code: string; full_name: string }[];
};

const BASIS: Record<string, string> = {
  bs_month_days: "calendar days",
  fixed_30: "30 days",
  working_days: "working days",
};

/** Salary runs (FR-53, PRD §6.1): calculate a draft from attendance, verify (posts), pay; Owner approval when on. */
export function SalaryRunsPage({ canEdit, isOwner }: { canEdit: boolean; isOwner: boolean }) {
  const toast = useToast();
  const { params, update } = useListParams();
  const { config } = useFormConfig("salary_runs");
  const remarksOn = config
    ? config.fields.some((field) => field.key === "remarks" && field.enabled)
    : true;
  const [month, setMonth] = useState<BsMonth>(previousMonth(currentBsMonth()));
  const [treat, setTreat] = useState(false);
  const [version, setVersion] = useState(0);
  const [action, setAction] = useState<"calculate" | "verify" | "approve" | "reject" | null>(null);
  const [paying, setPaying] = useState<Slip | "all" | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const query = new URLSearchParams({
    year: String(month.year),
    month: String(month.month),
    q: params.q,
    page: String(params.page),
    pageSize: String(params.pageSize),
  });
  const { data, status } = useApi<Detail>(`/api/v1/salary/runs/month?${query.toString()}`, version);
  const run = data?.run ?? null;
  const live = run && run.status !== "reversed" ? run : null;
  const totals = data?.totals ?? null;
  const label = monthLabel(month.year, month.month);
  const reload = () => setVersion((value) => value + 1);

  async function call(run: () => Promise<unknown>, done: string) {
    setError(null);
    try {
      await run();
      toast.show(done);
      reload();
    } catch (cause) {
      setError(
        cause instanceof ApiError
          ? cause.message
          : "Could not finish. Nothing was changed; try again.",
      );
    }
  }

  const calculate = () =>
    call(async () => {
      const result = await apiFetch<{ data: Calculated }>("/api/v1/salary/runs", {
        json: { bsYear: month.year, bsMonth: month.month, treatUnmarkedPresent: treat },
      });
      const missing = result.data.withoutStructure;
      setMessage(
        `${result.data.slips} slip(s) calculated.` +
          (result.data.unmarkedDays
            ? ` ${result.data.unmarkedDays} working day(s) are not marked.`
            : "") +
          (missing.length
            ? ` Without a salary structure (left out): ${missing.map((item) => item.code).join(", ")}.`
            : ""),
      );
    }, `Draft for ${label} calculated.`);

  const remark = (slip: Slip) => {
    const text = window.prompt(`Remark for ${slip.full_name}`, slip.remark ?? "");
    if (text === null || !live) return;
    void call(
      () =>
        apiFetch(`/api/v1/salary/runs/${live.id}/remark`, {
          json: { employeeId: slip.employee_id, remark: text },
        }),
      "Remark saved.",
    );
  };

  const unpaid = totals ? totals.net_paisa - totals.paid_paisa : 0;
  const draft = live?.status === "draft";
  const posted = live?.status === "verified" || live?.status === "paid";

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Salary Runs</h1>
        <Link className="text-sm text-primary underline" href="/money-out/salary">
          Structures, advances and one-time items
        </Link>
      </div>
      <div className="flex flex-wrap items-end gap-3">
        <MonthPicker
          value={month}
          onChange={(value) => {
            setMonth(value);
            setMessage(null);
            setError(null);
            update({ page: 1 });
          }}
        />
        {canEdit && (!live || draft) && (
          <>
            <label className="flex items-center gap-2 text-sm">
              <input
                type="checkbox"
                checked={treat}
                onChange={(event) => setTreat(event.target.checked)}
              />
              Treat unmarked days as present
            </label>
            <Button onClick={() => setAction("calculate")}>
              {live ? "Recalculate" : "Calculate draft"}
            </Button>
          </>
        )}
      </div>

      {live || run ? (
        <div className="flex flex-col gap-2 rounded border border-line p-3 text-sm">
          <p className="flex flex-wrap items-center gap-2">
            <span className="font-medium">{label}</span>
            <Badge tone={run?.status === "reversed" ? "alert" : posted ? "primary" : "neutral"}>
              {STATUS_LABELS[run?.status ?? "draft"]}
            </Badge>
            <span className="text-ink-muted">
              Basis: {BASIS[run?.basis ?? "bs_month_days"]}
              {run?.treat_unmarked_present ? " · unmarked days treated as present" : ""}
              {run?.entry_no ? ` · journal #${run.entry_no}` : ""}
              {run?.verified_by_name ? ` · verified by ${run.verified_by_name}` : ""}
            </span>
          </p>
          {live?.stale && (
            <p className="text-alert">
              Attendance or salary data changed after the calculation. Recalculate before verifying.
            </p>
          )}
          {draft && (totals?.unmarked_days ?? 0) > 0 && !live?.treat_unmarked_present && (
            <p className="text-alert">
              {totals?.unmarked_days} working day(s) are not marked. Mark them in Employee
              Attendance or tick “Treat unmarked days as present”.
            </p>
          )}
          {(totals?.negative ?? 0) > 0 && (
            <p className="text-alert">{totals?.negative} slip(s) have deductions above the pay.</p>
          )}
          {run?.rejection_note && draft && (
            <p className="text-alert">Returned by the Owner: {run.rejection_note}</p>
          )}
          {totals && (
            <p>
              Earned {formatRs(totals.earned_paisa)} · One-time{" "}
              {formatRs(totals.onetime_earnings_paisa)} · SSF/PF/tax{" "}
              {formatRs(totals.employee_statutory_paisa + totals.tax_paisa)} · Other deductions{" "}
              {formatRs(totals.other_deductions_paisa)} · Advance recovery{" "}
              {formatRs(totals.advance_recovery_paisa)} · Net{" "}
              <span className="font-semibold">{formatRs(totals.net_paisa)}</span>
              {posted && (
                <>
                  {" "}
                  · Unpaid <span className="font-semibold">{formatRs(unpaid)}</span>
                </>
              )}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            {canEdit && draft && <Button onClick={() => setAction("verify")}>Verify salary</Button>}
            {isOwner && live?.status === "awaiting_approval" && (
              <>
                <Button onClick={() => setAction("approve")}>Approve and post</Button>
                <Button variant="secondary" onClick={() => setAction("reject")}>
                  Return to draft
                </Button>
              </>
            )}
            {!isOwner && live?.status === "awaiting_approval" && (
              <p className="text-ink-muted">
                Waiting for the Owner (sent by {run?.requested_by_name}).
              </p>
            )}
            {canEdit && posted && unpaid > 0 && (
              <Button onClick={() => setPaying("all")}>Pay all</Button>
            )}
          </div>
        </div>
      ) : (
        status === "ready" && (
          <p className="text-sm text-ink-muted">No salary run for {label} yet.</p>
        )
      )}
      {message && <p className="text-sm">{message}</p>}
      {error && (
        <p role="alert" className="text-sm text-alert">
          {error}
        </p>
      )}

      <Input
        label="Search employee"
        value={params.q}
        onChange={(event) => update({ q: event.target.value, page: 1 })}
      />
      <DataTable
        caption={`Salary slips ${label}`}
        status={status}
        onRetry={reload}
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        emptyMessage="No slips."
        columns={[
          {
            key: "emp",
            header: "Employee",
            primary: true,
            cell: (row) => `${row.full_name} (${row.code})`,
          },
          {
            key: "days",
            header: "Days",
            numeric: true,
            cell: (row) => (
              <>
                {Number(row.payable_days)}
                {row.pay_basis === "daily" ? " days" : ` / ${row.basis_days}`}
                {row.unmarked_days > 0 && <Badge tone="alert">{row.unmarked_days} unmarked</Badge>}
              </>
            ),
          },
          {
            key: "earned",
            header: "Earned",
            numeric: true,
            cell: (row) => formatRs(row.earned_paisa),
          },
          {
            key: "onetime",
            header: "One-time",
            numeric: true,
            lowPriority: true,
            cell: (row) => formatRs(row.onetime_earnings_paisa),
          },
          {
            key: "ded",
            header: "Deductions",
            numeric: true,
            lowPriority: true,
            cell: (row) =>
              formatRs(
                row.employee_statutory_paisa +
                  row.tax_paisa +
                  row.fixed_deductions_paisa +
                  row.onetime_deductions_paisa,
              ),
          },
          {
            key: "adv",
            header: "Advance",
            numeric: true,
            lowPriority: true,
            cell: (row) => formatRs(row.advance_recovery_paisa),
          },
          {
            key: "net",
            header: "Net pay",
            numeric: true,
            cell: (row) => (
              <span className={row.net_paisa < 0 ? "text-alert" : ""}>
                {formatRs(row.net_paisa)}
              </span>
            ),
          },
          {
            key: "paid",
            header: "Paid",
            numeric: true,
            lowPriority: true,
            cell: (row) => formatRs(row.paid_paisa),
          },
          {
            key: "actions",
            header: "",
            cell: (row) => (
              <div className="flex flex-wrap gap-1">
                <Link
                  className="px-1 text-sm text-primary underline"
                  href={`/salary/payslip/${row.id}`}
                >
                  Payslip
                </Link>
                {canEdit && draft && remarksOn && (
                  <Button size="sm" variant="ghost" onClick={() => remark(row)}>
                    {row.remark ? "Remark ✓" : "Remark"}
                  </Button>
                )}
                {canEdit && posted && row.net_paisa > row.paid_paisa && (
                  <Button size="sm" variant="secondary" onClick={() => setPaying(row)}>
                    Pay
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

      <ConfirmDialog
        open={action === "calculate"}
        tone="primary"
        title={`${live ? "Recalculate" : "Calculate"} salary for ${label}?`}
        summary={`From attendance, salary structures, one-time items and advances.${treat ? " Unmarked working days will be paid as present (recorded in the audit)." : ""}`}
        confirmLabel="Calculate"
        onCancel={() => setAction(null)}
        onConfirm={() => {
          setAction(null);
          return calculate();
        }}
      />
      <ConfirmDialog
        open={action === "verify"}
        tone="primary"
        title={`Verify salary for ${label}?`}
        summary={`Net ${formatRs(totals?.net_paisa ?? 0)} for ${totals?.slips ?? 0} employee(s) is credited to each employee, dated the last day of the month. A verified run cannot be changed; a mistake is fixed by reversal or next month's adjustment.`}
        confirmLabel="Verify"
        onCancel={() => setAction(null)}
        onConfirm={() => {
          setAction(null);
          if (!live) return;
          return call(
            () => apiFetch(`/api/v1/salary/runs/${live.id}/verify`, { method: "POST" }),
            isOwner
              ? "Salary verified and posted."
              : "Salary verified (or sent to the Owner when approval is on).",
          );
        }}
      />
      <ConfirmDialog
        open={action === "approve"}
        tone="primary"
        title={`Approve salary for ${label}?`}
        summary={`Posts the salary journal: net ${formatRs(totals?.net_paisa ?? 0)}.`}
        confirmLabel="Approve"
        onCancel={() => setAction(null)}
        onConfirm={() => {
          setAction(null);
          if (!live) return;
          return call(
            () => apiFetch(`/api/v1/salary/runs/${live.id}/decide`, { json: { approve: true } }),
            "Approved and posted.",
          );
        }}
      />
      <ConfirmDialog
        open={action === "reject"}
        reasonRequired
        title={`Return salary for ${label} to draft?`}
        summary="The Accountant can recalculate and send it again."
        confirmLabel="Return"
        onCancel={() => setAction(null)}
        onConfirm={(note) => {
          setAction(null);
          if (!live) return;
          return call(
            () =>
              apiFetch(`/api/v1/salary/runs/${live.id}/decide`, { json: { approve: false, note } }),
            "Returned to draft.",
          );
        }}
      />
      {paying && live && (
        <PayDialog
          all={paying === "all"}
          title={paying === "all" ? `Pay all · ${label}` : `Pay ${paying.full_name} · ${label}`}
          endpoint={
            paying === "all"
              ? `/api/v1/salary/runs/${live.id}/pay-all`
              : `/api/v1/salary/slips/${paying.id}/pay`
          }
          maxPaisa={paying === "all" ? unpaid : paying.net_paisa - paying.paid_paisa}
          onClose={() => setPaying(null)}
          onPaid={() => {
            setPaying(null);
            reload();
          }}
        />
      )}
    </div>
  );
}
