"use client";

import { useEffect, useState } from "react";
import { adOf } from "@/components/money/money-fields";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { BS_MONTHS } from "@/config/form-fields";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { currentBsMonth } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import {
  fallbackConfirmLine,
  fallbackResultLine,
  type FallbackClass,
} from "@/modules/money/dues-fallback";
import type { DuesFallback } from "@/modules/money/schemas";
import { showBs } from "../../people/students/student-labels";
import { useClassOptions } from "../../people/students/use-class-options";

type Run = {
  id: string;
  bs_year: number;
  bs_month: number;
  due_date: string;
  students_count: number;
  dues_count: number;
  total_paisa: number;
  remarks: string | null;
  run_by: string | null;
  created_at: string;
  fallback_class_ids?: string[];
};

type RunAnswer = {
  students: number;
  dues: number;
  total_paisa: number;
  repeated?: boolean;
  fallback_classes?: FallbackClass[];
  fallback_from_year?: string | null;
};

/**
 * Month-end dues (T1.13, FR-12): BS month, classes, due date, remarks. Uses each
 * student's plan, concessions and the late fine setting; idempotent (a second run adds
 * only what is missing). Posts to the ledger (Student Receivable / Fee Income).
 */
export function DuesPage({ canRun }: { canRun: boolean }) {
  const toast = useToast();
  const classes = useClassOptions();
  const now = currentBsMonth();
  const [year, setYear] = useState(String(now.year));
  const [month, setMonth] = useState(String(now.month));
  const [chosen, setChosen] = useState<string[]>([]);
  const [dueDate, setDueDate] = useState(`${now.year}-${String(now.month).padStart(2, "0")}-10`);
  const [remarks, setRemarks] = useState("");
  const [confirming, setConfirming] = useState(false);
  const [checking, setChecking] = useState(false);
  const [fallback, setFallback] = useState<DuesFallback>({ from_year: null, classes: [] });
  const [result, setResult] = useState<{ summary: string; fallback: string | null } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [key, setKey] = useState(newIdempotencyKey());
  const [runs, setRuns] = useState<Run[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);

  useEffect(() => {
    setStatus("loading");
    apiFetch<{ data: { rows: Run[]; total: number } }>(
      `/api/v1/dues/runs?page=${page}&pageSize=${pageSize}`,
    )
      .then((body) => {
        setRuns(body.data.rows);
        setTotal(body.data.total);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [page, pageSize, version]);

  const monthName = BS_MONTHS[Number(month) - 1]?.label ?? "";
  const allChosen = classes.length > 0 && chosen.length === classes.length;

  // D-039 / D-162: before the confirmation, ask which classes would use last year's fees.
  async function openConfirm() {
    setError(null);
    setResult(null);
    setChecking(true);
    try {
      const query = new URLSearchParams({ bsYear: year, bsMonth: month, classIds: chosen.join(",") });
      const body = await apiFetch<{ data: DuesFallback }>(`/api/v1/dues/fallback?${query}`);
      setFallback(body.data);
      setConfirming(true);
    } catch (cause) {
      setError(
        cause instanceof ApiError
          ? cause.message
          : "Could not check last year's fees. Nothing was posted; try again.",
      );
    } finally {
      setChecking(false);
    }
  }

  async function generate() {
    setError(null);
    try {
      const body = await apiFetch<{ data: RunAnswer }>("/api/v1/dues/generate", {
        money: true,
        idempotencyKey: key,
        json: {
          bsYear: Number(year),
          bsMonth: Number(month),
          classIds: chosen,
          dueDate: adOf(dueDate),
          excludeStudentIds: [],
          remarks,
        },
      });
      setConfirming(false);
      setKey(newIdempotencyKey());
      setVersion((value) => value + 1);
      const summary =
        body.data.dues === 0
          ? "Nothing new: these dues already exist."
          : `${body.data.dues} dues for ${body.data.students} students, ${formatRs(body.data.total_paisa)}.`;
      setResult({
        summary,
        fallback: fallbackResultLine(body.data.fallback_classes ?? [], body.data.fallback_from_year ?? null),
      });
      toast.show(summary);
    } catch (cause) {
      setConfirming(false);
      setError(
        cause instanceof ApiError
          ? cause.message
          : "Could not generate. Nothing was posted; try again.",
      );
    }
  }

  async function generateBills() {
    setError(null);
    try {
      const body = await apiFetch<{ data: { bills: number } }>("/api/v1/fee-bills/generate", {
        money: true,
        json: { bsYear: Number(year), bsMonth: Number(month), classIds: chosen },
      });
      toast.show(
        body.data.bills === 0
          ? "No new bills: they already exist."
          : `${body.data.bills} bills made.`,
      );
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not make the bills.");
    }
  }

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Dues</h1>
      {canRun && (
        <section className="flex flex-col gap-3 rounded border border-line p-3">
          <h2 className="text-base font-medium">Generate month-end dues</h2>
          <div className="flex flex-wrap items-end gap-3">
            <Input
              label="BS year"
              className="w-28"
              inputMode="numeric"
              value={year}
              onChange={(event) => setYear(event.target.value)}
            />
            <Select
              label="BS month"
              className="w-36"
              value={month}
              onChange={(event) => setMonth(event.target.value)}
              options={BS_MONTHS}
            />
            <div className="w-44">
              <BsDatePicker label="Due date" required value={dueDate} onChange={setDueDate} />
            </div>
            <Input
              label="Remarks"
              className="w-full sm:w-72"
              value={remarks}
              maxLength={300}
              onChange={(event) => setRemarks(event.target.value)}
            />
          </div>
          <fieldset className="flex flex-col gap-1">
            <legend className="text-sm font-medium">Classes</legend>
            <label className="flex items-center gap-2 text-sm">
              <input
                type="checkbox"
                className="size-4 accent-primary"
                checked={allChosen}
                onChange={(event) =>
                  setChosen(event.target.checked ? classes.map((item) => item.value) : [])
                }
              />
              All classes
            </label>
            <div className="flex flex-wrap gap-x-4 gap-y-1">
              {classes.map((item) => (
                <label key={item.value} className="flex items-center gap-2 text-sm">
                  <input
                    type="checkbox"
                    className="size-4 accent-primary"
                    checked={chosen.includes(item.value)}
                    onChange={(event) =>
                      setChosen((current) =>
                        event.target.checked
                          ? [...current, item.value]
                          : current.filter((id) => id !== item.value),
                      )
                    }
                  />
                  {item.label}
                </label>
              ))}
            </div>
          </fieldset>
          {error && (
            <p role="alert" className="text-sm text-alert">
              {error}
            </p>
          )}
          {result && (
            <div role="status" className="flex flex-col gap-1 rounded border border-line px-3 py-2 text-sm">
              <p>{result.summary}</p>
              {result.fallback && <p className="text-alert">{result.fallback}</p>}
            </div>
          )}
          <div className="flex flex-wrap gap-2">
            <Button
              disabled={chosen.length === 0 || adOf(dueDate) === null || checking}
              onClick={() => void openConfirm()}
            >
              Generate dues
            </Button>
            <Button
              variant="secondary"
              disabled={chosen.length === 0}
              onClick={() => void generateBills()}
            >
              Generate bills
            </Button>
            <a
              className="self-center text-sm text-primary underline"
              href={`/generation/dues/bills?year=${year}&month=${month}`}
              target="_blank"
              rel="noopener"
            >
              Print all bills
            </a>
          </div>
        </section>
      )}

      <DataTable
        caption="Dues runs"
        rows={runs}
        rowKey={(row) => row.id}
        status={status}
        emptyMessage="No dues generated yet."
        columns={[
          {
            key: "month",
            header: "Month",
            primary: true,
            cell: (row) => `${BS_MONTHS[row.bs_month - 1]?.label ?? ""} ${row.bs_year}`,
          },
          { key: "due", header: "Due date", cell: (row) => showBs(row.due_date) },
          { key: "students", header: "Students", numeric: true, cell: (row) => row.students_count },
          { key: "dues", header: "Dues", numeric: true, cell: (row) => row.dues_count },
          {
            key: "total",
            header: "Net total",
            numeric: true,
            cell: (row) => formatRs(row.total_paisa),
          },
          {
            key: "fallback",
            header: "Last year's fees",
            lowPriority: true,
            cell: (row) => {
              const count = row.fallback_class_ids?.length ?? 0;
              return count === 0 ? "—" : `${count} ${count === 1 ? "class" : "classes"}`;
            },
          },
          { key: "by", header: "Run by", lowPriority: true, cell: (row) => row.run_by ?? "—" },
        ]}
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

      <ConfirmDialog
        open={confirming}
        title="Generate dues?"
        summary={
          <>
            <span>
              {`${monthName} ${year} for ${chosen.length} class(es). Each student's plan, concessions and the late fine setting are used. Dues that already exist are not made again. This posts to the ledger.`}
            </span>
            {fallbackConfirmLine(fallback.classes, fallback.from_year) && (
              <span role="alert" className="mt-2 block text-alert">
                {fallbackConfirmLine(fallback.classes, fallback.from_year)}
              </span>
            )}
          </>
        }
        confirmLabel="Generate"
        onCancel={() => setConfirming(false)}
        onConfirm={generate}
      />
    </div>
  );
}
