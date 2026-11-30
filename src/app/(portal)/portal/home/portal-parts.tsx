"use client";

import { useEffect, useState } from "react";
import Link from "@/components/ui/app-link";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import {
  BS_MONTHS_EN,
  adToBs,
  bsMonthRange,
  currentBsMonth,
  formatBs,
  todayAd,
} from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";

const showBs = (ad: string) => {
  try {
    return formatBs(adToBs(ad), "D MMMM YYYY");
  } catch {
    return ad;
  }
};

/** Loads one portal API answer; the message on failure is plain. */
function usePortal<T>(url: string | null) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    if (!url) return;
    setData(null);
    setError(null);
    apiFetch<{ data: T }>(url)
      .then((body) => setData(body.data))
      .catch((cause) =>
        setError(cause instanceof ApiError ? cause.message : "Could not load this."),
      );
  }, [url]);
  return { data, error };
}

function State({ error }: { error: string | null }) {
  return (
    <p className={error ? "text-sm text-alert" : "text-sm text-ink-muted"}>{error ?? "Loading…"}</p>
  );
}

type Attendance = {
  summary: { code: string; name: string; days: number }[];
  days: { date: string; code: string; name: string }[];
};

export function AttendancePart({ studentId }: { studentId: string }) {
  const now = currentBsMonth();
  const [month, setMonth] = useState(`${now.year}-${now.month}`);
  const [year, monthNo] = month.split("-").map(Number) as [number, number];
  const options = Array.from({ length: 12 }, (_, i) => {
    const m = ((now.month - 1 - i + 12) % 12) + 1;
    const y = now.month - i <= 0 ? now.year - 1 : now.year;
    return { value: `${y}-${m}`, label: `${BS_MONTHS_EN[m - 1]} ${y}` };
  });
  const { data, error } = usePortal<Attendance>(
    `/api/v1/portal/attendance?studentId=${studentId}&bsYear=${year}&bsMonth=${monthNo}`,
  );
  return (
    <section className="flex flex-col gap-2">
      <Select
        label="Month"
        value={month}
        onChange={(event) => setMonth(event.target.value)}
        options={options}
      />
      {!data ? (
        <State error={error} />
      ) : (
        <>
          <p className="text-sm">
            {data.summary.length === 0
              ? "No attendance marked in this month yet."
              : data.summary.map((item) => `${item.name}: ${item.days}`).join(" · ")}
          </p>
          <ul className="divide-y divide-line rounded border border-line bg-surface text-sm">
            {data.days.map((day) => (
              <li key={day.date} className="flex justify-between px-3 py-2">
                <span>{showBs(day.date)}</span>
                <span className="font-medium">{day.name}</span>
              </li>
            ))}
          </ul>
        </>
      )}
    </section>
  );
}

type Dues = {
  family_due_paisa: number;
  children: {
    student_id: string;
    full_name: string;
    due_paisa: number;
    open_dues: { label: string; due_date: string; balance_paisa: number }[];
  }[];
};
type Receipts = {
  total: number;
  rows: {
    id: string;
    receipt_no: string;
    paid_on: string;
    amount_paisa: number;
    status: string;
    full_name: string;
  }[];
};

export function DuesPart({ studentId, family }: { studentId: string; family: boolean }) {
  const [scope, setScope] = useState<"family" | "child">(family ? "family" : "child");
  const [page, setPage] = useState(1);
  const [size, setSize] = useState(25);
  const id = scope === "family" ? "" : studentId;
  const dues = usePortal<Dues>(`/api/v1/portal/dues?studentId=${id}`);
  const receipts = usePortal<Receipts>(
    `/api/v1/portal/receipts?studentId=${id}&page=${page}&pageSize=${size}`,
  );
  return (
    <section className="flex flex-col gap-3">
      {family && (
        <Select
          label="Show"
          value={scope}
          onChange={(event) => {
            setScope(event.target.value as "family" | "child");
            setPage(1);
          }}
          options={[
            { value: "family", label: "All my children" },
            { value: "child", label: "The child chosen above" },
          ]}
        />
      )}
      {!dues.data ? (
        <State error={dues.error} />
      ) : (
        <>
          <p className="text-base">
            Total due: <span className="font-semibold">{formatRs(dues.data.family_due_paisa)}</span>
          </p>
          {dues.data.children.map((child) => (
            <div
              key={child.student_id}
              className="rounded border border-line bg-surface p-3 text-sm"
            >
              <p className="flex justify-between font-medium">
                <span>{child.full_name}</span>
                <span>{formatRs(child.due_paisa)}</span>
              </p>
              <ul className="mt-1 text-ink-muted">
                {child.open_dues.map((due, index) => (
                  <li key={`${due.label}-${index}`} className="flex justify-between">
                    <span>
                      {due.label} · due {showBs(due.due_date)}
                    </span>
                    <span>{formatRs(due.balance_paisa)}</span>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </>
      )}
      <h2 className="text-base font-medium">Receipts</h2>
      {!receipts.data ? (
        <State error={receipts.error} />
      ) : receipts.data.rows.length === 0 ? (
        <p className="text-sm text-ink-muted">No receipt yet.</p>
      ) : (
        <>
          <ul className="divide-y divide-line rounded border border-line bg-surface text-sm">
            {receipts.data.rows.map((row) => (
              <li key={row.id} className="flex flex-wrap justify-between gap-1 px-3 py-2">
                <span>
                  {row.receipt_no} · {showBs(row.paid_on)} · {row.full_name}
                  {row.status !== "posted" ? " · REVERSED" : ""}
                </span>
                <span className="font-medium">{formatRs(row.amount_paisa)}</span>
              </li>
            ))}
          </ul>
          <Pager
            mode="offset"
            total={receipts.data.total}
            page={page}
            pageSize={size}
            onPageChange={setPage}
            onPageSizeChange={(next) => {
              setSize(next);
              setPage(1);
            }}
          />
        </>
      )}
    </section>
  );
}

type Result = {
  publication_id: string;
  kind: "exam" | "year";
  exam_name: string | null;
  year_label: string;
  result: string;
  percentage: number | null;
  grade: string | null;
};

export function ResultsPart({ studentId }: { studentId: string }) {
  const { data, error } = usePortal<Result[]>(`/api/v1/portal/results?studentId=${studentId}`);
  if (!data) return <State error={error} />;
  if (data.length === 0) return <p className="text-sm text-ink-muted">No published result yet.</p>;
  return (
    <ul className="divide-y divide-line rounded border border-line bg-surface text-sm">
      {data.map((row) => (
        <li
          key={row.publication_id}
          className="flex flex-wrap items-center justify-between gap-2 px-3 py-2"
        >
          <span>
            {row.kind === "year"
              ? `Yearly result ${row.year_label}`
              : `${row.exam_name} (${row.year_label})`}{" "}
            · {row.result === "ABSENT" ? "Absent" : row.result}
            {row.grade ? ` · ${row.grade}` : ""}
          </span>
          <Link
            className="text-primary underline"
            href={`/portal/results/${row.publication_id}?studentId=${studentId}`}
          >
            View marksheet
          </Link>
        </li>
      ))}
    </ul>
  );
}

type Events = {
  total: number;
  rows: {
    id: string;
    title: string;
    start_date: string;
    end_date: string;
    is_holiday: boolean;
    type: string;
  }[];
};

export function EventsPart() {
  const now = currentBsMonth();
  const from = bsMonthRange(now.year, now.month).from;
  const [page, setPage] = useState(1);
  const [size, setSize] = useState(25);
  const to = new Date(new Date(`${todayAd()}T00:00:00Z`).getTime() + 120 * 86_400_000)
    .toISOString()
    .slice(0, 10);
  const { data, error } = usePortal<Events>(
    `/api/v1/portal/events?from=${from}&to=${to}&page=${page}&pageSize=${size}`,
  );
  if (!data) return <State error={error} />;
  if (data.rows.length === 0)
    return <p className="text-sm text-ink-muted">No event in the next months.</p>;
  return (
    <section className="flex flex-col gap-2">
      <ul className="divide-y divide-line rounded border border-line bg-surface text-sm">
        {data.rows.map((row) => (
          <li key={row.id} className="flex flex-wrap justify-between gap-1 px-3 py-2">
            <span className={row.is_holiday ? "font-medium text-alert" : "font-medium"}>
              {row.title}
              {row.is_holiday ? " (holiday)" : ""}
            </span>
            <span>
              {showBs(row.start_date)}
              {row.end_date !== row.start_date ? ` – ${showBs(row.end_date)}` : ""}
            </span>
          </li>
        ))}
      </ul>
      <Pager
        mode="offset"
        total={data.total}
        page={page}
        pageSize={size}
        onPageChange={setPage}
        onPageSizeChange={(next) => {
          setSize(next);
          setPage(1);
        }}
      />
    </section>
  );
}
