"use client";

import { useEffect, useState } from "react";
import { useSearchParams } from "next/navigation";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { sectionsOf, useClassOptions } from "@/app/(app)/people/students/use-class-options";
import type { FilterKey } from "@/modules/reports/registry";

const ALL = { value: "", label: "All" };
const METHODS = [
  ALL,
  ...["cash", "bank", "cheque", "ewallet", "on_account"].map((value) => ({
    value,
    label: value === "on_account" ? "On account" : value.charAt(0).toUpperCase() + value.slice(1),
  })),
];
const PAYMENT_KINDS = [
  ALL,
  { value: "expense", label: "Expense voucher" },
  { value: "payment", label: "Payment voucher" },
  { value: "supplier_payment", label: "Supplier payment" },
  { value: "salary", label: "Salary" },
  { value: "advance", label: "Employee advance" },
  { value: "founder_withdrawal", label: "Founder withdrawal" },
];
const DAY_BOOK_SECTIONS = [
  ALL,
  { value: "student_receipt", label: "Student receipts" },
  { value: "journal_receipt", label: "Journal receipts" },
  { value: "payment", label: "Expenses and payments" },
  { value: "sale", label: "Sales" },
  { value: "purchase", label: "Purchases" },
];

const ACCOUNT_TYPES = [
  ALL,
  ...["asset", "liability", "equity", "income", "expense"].map((value) => ({
    value,
    label: value.charAt(0).toUpperCase() + value.slice(1),
  })),
];
const INCOME_EXPENSE = [
  ALL,
  { value: "income", label: "Income" },
  { value: "expense", label: "Expense" },
];

/** The filters a report declares; every value lives in the URL (ARCHITECTURE §21). */
export function ReportFilters({ filters }: { filters: readonly FilterKey[] }) {
  const search = useSearchParams();
  const { update } = useListParams();
  const classes = useClassOptions();
  const [routes, setRoutes] = useState<AsyncOption[]>([]);
  const [hostels, setHostels] = useState<AsyncOption[]>([]);
  const [min, setMin] = useState(search.get("minRupees") ?? "");
  const get = (key: string) => search.get(key) ?? "";
  const party = (key: string): AsyncOption | null =>
    get(key) ? { value: get(key), label: search.get(`${key}Label`) ?? "Selected" } : null;

  useEffect(() => {
    if (!filters.includes("route")) return;
    apiFetch<{ data: { rows: { id: string; name: string }[] } }>("/api/v1/transport/options")
      .then((body) => setRoutes(body.data.rows.map((row) => ({ value: row.id, label: row.name }))))
      .catch(() => undefined);
  }, [filters]);
  useEffect(() => {
    if (!filters.includes("hostel")) return;
    apiFetch<{ data: { rows: { id: string; name: string }[] } }>("/api/v1/hostels?pageSize=100")
      .then((body) => setHostels(body.data.rows.map((row) => ({ value: row.id, label: row.name }))))
      .catch(() => undefined);
  }, [filters]);
  useEffect(() => {
    if (min === (search.get("minRupees") ?? "")) return;
    const timer = window.setTimeout(() => update({ minRupees: min }), 300);
    return () => window.clearTimeout(timer);
  }, [min, search, update]);

  if (filters.length === 0) return null;
  return (
    <div className="grid gap-2 sm:grid-cols-3 lg:grid-cols-5">
      {filters.includes("student") && (
        <AsyncSelect
          label="Student"
          endpoint="/api/v1/students/lookup?all=1"
          value={party("studentId")}
          onChange={(next) =>
            update({ studentId: next?.value ?? "", studentIdLabel: next?.label ?? "" })
          }
        />
      )}
      {filters.includes("employee") && (
        <AsyncSelect
          label="Employee"
          endpoint="/api/v1/salary/employees"
          value={party("employeeId")}
          onChange={(next) =>
            update({ employeeId: next?.value ?? "", employeeIdLabel: next?.label ?? "" })
          }
        />
      )}
      {filters.includes("attendanceKind") && (
        <Select
          label="Of"
          value={get("kind") || "student"}
          onChange={(event) => update({ kind: event.target.value, classId: "", sectionId: "" })}
          options={[
            { value: "student", label: "Students" },
            { value: "employee", label: "Employees" },
          ]}
        />
      )}
      {filters.includes("class") && (
        <Select
          label="Class"
          value={get("classId")}
          onChange={(event) => update({ classId: event.target.value, sectionId: "" })}
          options={[ALL, ...classes]}
        />
      )}
      {filters.includes("section") && (
        <Select
          label="Section"
          value={get("sectionId")}
          onChange={(event) => update({ sectionId: event.target.value })}
          options={[ALL, ...sectionsOf(classes, get("classId"))]}
        />
      )}
      {filters.includes("hostel") && (
        <Select
          label="Hostel"
          value={get("hostelId")}
          onChange={(event) => update({ hostelId: event.target.value })}
          options={[ALL, ...hostels]}
        />
      )}
      {filters.includes("route") && (
        <Select
          label="Route"
          value={get("routeId")}
          onChange={(event) => update({ routeId: event.target.value })}
          options={[ALL, ...routes]}
        />
      )}
      {filters.includes("method") && (
        <Select
          label="Mode"
          value={get("method")}
          onChange={(event) => update({ method: event.target.value })}
          options={METHODS}
        />
      )}
      {filters.includes("paymentKind") && (
        <Select
          label="Kind"
          value={get("kind")}
          onChange={(event) => update({ kind: event.target.value })}
          options={PAYMENT_KINDS}
        />
      )}
      {filters.includes("dayBookSection") && (
        <Select
          label="Section"
          value={get("section")}
          onChange={(event) => update({ section: event.target.value })}
          options={DAY_BOOK_SECTIONS}
        />
      )}
      {filters.includes("variant") && (
        <AsyncSelect
          label="Item / size"
          endpoint="/api/v1/item-variants/lookup?all=1"
          value={party("variantId")}
          onChange={(next) =>
            update({ variantId: next?.value ?? "", variantIdLabel: next?.label ?? "" })
          }
        />
      )}
      {filters.includes("accountType") && (
        <Select
          label="Account type"
          value={get("accountType")}
          onChange={(event) => update({ accountType: event.target.value })}
          options={ACCOUNT_TYPES}
        />
      )}
      {filters.includes("incomeExpenseType") && (
        <Select
          label="Show"
          value={get("accountType")}
          onChange={(event) => update({ accountType: event.target.value })}
          options={INCOME_EXPENSE}
        />
      )}
      {filters.includes("minRupees") && (
        <Input
          label="Minimum due (Rs.)"
          inputMode="numeric"
          value={min}
          onChange={(event) => setMin(event.target.value.replace(/\D/g, ""))}
        />
      )}
    </div>
  );
}
