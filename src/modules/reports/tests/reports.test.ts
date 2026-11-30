import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { safeCell, toCsv } from "@/lib/csv";
import { REPORTS, reportByName } from "../registry";
import {
  CSV_PART_ROWS,
  csvParts,
  filterFor,
  reportCsv,
  reportQuerySchema,
  rupeesText,
} from "../schemas";

const migration =
  readFileSync("supabase/migrations/20261218000000_reports_part1.sql", "utf8") +
  readFileSync("supabase/migrations/20261219000000_reports_part2.sql", "utf8") +
  readFileSync("supabase/migrations/20261227000000_night_attendance.sql", "utf8");

describe("spreadsheet formula injection (SECURITY §6)", () => {
  it("quotes text starting with = + - @ tab or CR", () => {
    for (const bad of ["=1+1", "+cmd", "-2+3+cmd|' /C calc'!A0", "@SUM(A1)", "\tx", "\rx"]) {
      expect(safeCell(bad).startsWith("'")).toBe(true);
    }
  });

  it("keeps plain numbers and normal text as they are", () => {
    expect(safeCell("-1500.50")).toBe("-1500.50");
    expect(safeCell("-5")).toBe("-5");
    expect(safeCell("Ram Bahadur")).toBe("Ram Bahadur");
    expect(safeCell(null)).toBe("");
    expect(toCsv([["-1+2", "a,b"]])).toBe('\'-1+2,"a,b"');
  });
});

describe("report registry (D-125)", () => {
  it("has the eleven reports of part 1, three of part 2 and the night report, each with a database function", () => {
    expect(REPORTS.map((report) => report.name)).toEqual([
      "student-ledger",
      "employee-ledger",
      "day-book",
      "outstanding",
      "monthly-report",
      "class-attendance",
      "attendance",
      "receipt-register",
      "payment-register",
      "sales-register",
      "purchase-register",
      "trial-balance",
      "income-expense",
      "stock-ledger",
      "night-attendance",
    ]);
    for (const report of REPORTS) {
      expect(migration, report.fn).toContain(`function public.${report.fn}(`);
      expect(migration, report.name).toContain(`'${report.name}'`);
    }
  });

  it("money reports never open to a Teacher; attendance reports do (own classes)", () => {
    for (const report of REPORTS) {
      const teacher = report.roles.includes("teacher");
      // T6.2: the hostel night report is Owner / Manager (a warden reads on the Hostel page).
      const classAttendance = report.name.includes("attendance") && report.name !== "night-attendance";
      expect(teacher, report.name).toBe(classAttendance);
    }
  });

  it("the employee ledger is for the Owner and Accountant only (T4.5)", () => {
    expect(reportByName("employee-ledger")!.roles).toEqual(["owner", "accountant"]);
    expect(reportByName("student-ledger")!.roles).toContain("manager");
  });

  it("totals are read from the database, never summed from rows", () => {
    const source = readFileSync("src/components/reports/report-view.tsx", "utf8");
    expect(source).not.toMatch(/\.reduce\(/);
    expect(source).toContain("data?.totals[total.key]");
  });
});

describe("filters", () => {
  const register = reportByName("receipt-register")!;
  const outstanding = reportByName("outstanding")!;

  it("sends only the filters a report declares", () => {
    const query = reportQuerySchema.parse({
      q: "ram",
      method: "cash",
      kind: "salary",
      classId: "6f9b1c2e-1d3a-4b5c-8d7e-9f0a1b2c3d4e",
      studentId: "6f9b1c2e-1d3a-4b5c-8d7e-9f0a1b2c3d4e",
    });
    expect(filterFor(register, query)).toEqual({
      q: "ram",
      method: "cash",
      classId: "6f9b1c2e-1d3a-4b5c-8d7e-9f0a1b2c3d4e",
    });
  });

  it("minimum due in rupees goes to the database as paisa", () => {
    expect(filterFor(outstanding, reportQuerySchema.parse({ minRupees: "3000" }))).toEqual({
      minPaisa: "300000",
    });
  });

  it("refuses bad ids, unknown modes and bad dates", () => {
    expect(reportQuerySchema.safeParse({ classId: "x" }).success).toBe(false);
    expect(reportQuerySchema.safeParse({ method: "gold" }).success).toBe(false);
    expect(reportQuerySchema.safeParse({ from: "27-11-2026" }).success).toBe(false);
    expect(reportQuerySchema.safeParse({ part: "0" }).success).toBe(false);
  });
});

describe("part 2 filters (T4.4b)", () => {
  it("income and expense takes only income or expense; stock ledger takes a size", () => {
    const ie = reportByName("income-expense")!;
    const stock = reportByName("stock-ledger")!;
    expect(filterFor(ie, reportQuerySchema.parse({ accountType: "income", q: "x" }))).toEqual({
      accountType: "income",
    });
    expect(
      filterFor(
        stock,
        reportQuerySchema.parse({ variantId: "6f9b1c2e-1d3a-4b5c-8d7e-9f0a1b2c3d4e", q: "tie" }),
      ),
    ).toEqual({ q: "tie", variantId: "6f9b1c2e-1d3a-4b5c-8d7e-9f0a1b2c3d4e" });
    expect(reportQuerySchema.safeParse({ accountType: "cash" }).success).toBe(false);
  });
});

describe("CSV parts", () => {
  it("1,000 rows per part", () => {
    expect(CSV_PART_ROWS).toBe(1000);
    expect(csvParts(0)).toBe(1);
    expect(csvParts(1000)).toBe(1);
    expect(csvParts(1001)).toBe(2);
  });

  it("rupees text for spreadsheets", () => {
    expect(rupeesText(750000)).toBe("7500.00");
    expect(rupeesText(-5)).toBe("-0.05");
  });

  it("writes headers, BS dates, REVERSED and the whole-filter totals on the last part only", () => {
    const report = reportByName("receipt-register")!;
    const rows = [
      {
        doc_date: "2026-11-25",
        doc_no: "SR-1",
        party: "=HYPERLINK(1)",
        party_no: "P-1",
        method: "cash",
        amount_paisa: 300000,
        status: "reversed",
      },
    ];
    const totals = { amount_paisa: 800000, posted: 2, reversed: 1, students: 2, discount_paisa: 0 };
    const last = toCsv(
      reportCsv(report, { from: "2026-11-17", to: "2026-11-27" }, { no: 2, of: 2 }, rows, totals),
    );
    expect(last).toContain("Date,Number,Student");
    expect(last).toContain("2083-08-09,SR-1,'=HYPERLINK(1) (P-1)");
    expect(last).toContain("REVERSED");
    expect(last).toContain("Totals of the whole filter");
    expect(last).toContain("Total,8000.00");
    const first = toCsv(
      reportCsv(report, { from: "2026-11-17", to: "2026-11-27" }, { no: 1, of: 2 }, rows, totals),
    );
    expect(first).not.toContain("Totals of the whole filter");
    expect(first).toContain("Part,1 of 2");
  });
});
