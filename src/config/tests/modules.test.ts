import { describe, expect, it } from "vitest";
import {
  MENU_GROUPS,
  MODULES,
  accessOf,
  canOpenPath,
  comingSoonModuleAt,
  menuFor,
  shortcutsFor,
  type ModuleDef,
} from "@/config/modules";

// Phase 6 built every boarding module (T6.1-T6.5); none shows "Updated soon" any more.
const BOARDING: string[] = [];
const labels = (groups: ReturnType<typeof menuFor>) =>
  groups.flatMap((group) => group.items.map((item) => item.label));

describe("module registry (D-011, D-063)", () => {
  it("has unique keys and paths, each in a PRD §4.1 group", () => {
    const keys = MODULES.map((module) => module.key);
    const hrefs = MODULES.map((module) => module.href);
    expect(new Set(keys).size).toBe(keys.length);
    expect(new Set(hrefs).size).toBe(hrefs.length);
    const groupKeys = MENU_GROUPS.map((group) => group.key) as string[];
    expect(MODULES.every((module) => groupKeys.includes(module.group))).toBe(true);
  });

  it("marks exactly the unbuilt boarding modules as Updated soon", () => {
    const soon = MODULES.filter((module) => module.status === "coming_soon").map(
      (module) => module.label,
    );
    expect(soon).toEqual(BOARDING);
  });

  it("hides planned modules from the menu", () => {
    const owner = labels(menuFor(["owner"]));
    expect(owner).not.toContain("Local Addresses");
    expect(owner).toEqual([
      "Dashboard",
      "My Attendance",
      "My Account",
      "Classes",
      "Subjects",
      "Class Routine",
      "Exams and Tests",
      "Roll Numbers",
      "Marks",
      "Result Attendance",
      "Results",
      "Certificates",
      "Attendance",
      "Employee Attendance",
      "Attendance Register",
      "Leave Applications",
      "Students",
      "Employees",
      "Founders",
      "Inactive lists",
      "Fee Collection",
      "Journal Receipts",
      "Reverse and Adjust",
      "Collection Reminders",
      "Sales",
      "Payments and Expenses",
      "Purchases",
      "Supplier Payments",
      "Suppliers",
      "Employees and Salary",
      "Founders and Payments",
      "Items",
      "Stock",
      "Dues",
      "Salary Runs",
      "Year-End",
      "New-Year Setup",
      "Classes and Fees",
      "Student Fee Plans",
      "Transport",
      "Income and Expense Heads",
      "Bank Accounts",
      "Opening Balances",
      "Attendance Types",
      "Hostel",
      "Mess and Laundry",
      "Outpass and Guardian Visits",
      "Health Room",
      ...BOARDING,
      "Messages",
      "Events",
      "Organization",
      "Settings",
      "Number Series",
      "SMS Settings",
      "Parent Portal",
      "Account Access",
      "Cut-over",
      "Print Test",
      "Parallel Run",
      "Support Requests",
      "Reports",
      "Audit Trail",
    ]);
  });

  it("shows SMS Settings (T5.2) to the Owner only and Messages to the Owner and Manager", () => {
    expect(labels(menuFor(["owner"]))).toContain("SMS Settings");
    expect(labels(menuFor(["manager"]))).toContain("Messages");
    for (const role of ["manager", "accountant", "teacher"] as const) {
      expect(labels(menuFor([role]))).not.toContain("SMS Settings");
    }
    for (const role of ["accountant", "teacher"] as const) {
      expect(labels(menuFor([role]))).not.toContain("Messages");
      expect(canOpenPath("/communication/messages", [role])).toBe(false);
    }
    expect(canOpenPath("/admin/sms", ["manager"])).toBe(false);
  });

  it("shows Account Access (T1.3) to the Owner only", () => {
    expect(labels(menuFor(["owner"]))).toContain("Account Access");
    for (const role of ["manager", "accountant", "teacher"] as const) {
      expect(labels(menuFor([role]))).not.toContain("Account Access");
    }
  });
});

describe("visibility by role", () => {
  // Pretend every module is built to check the role lists against PRD §4.
  const allBuilt: ModuleDef[] = MODULES.map((module) =>
    module.status === "planned" ? { ...module, status: "active" } : module,
  );
  const menu = (role: Parameters<typeof menuFor>[0][number]) => labels(menuFor([role], allBuilt));

  it("Owner sees everything", () => {
    expect(menu("owner")).toHaveLength(MODULES.length);
  });

  it("Teacher sees own work, not money or administration", () => {
    const teacher = menu("teacher");
    expect(teacher).toEqual(
      expect.arrayContaining([
        "Dashboard",
        "My Attendance",
        "My Account",
        "Attendance",
        "Marks",
        "Students",
      ]),
    );
    for (const hidden of [
      "Fee Collection",
      "Day Book",
      "Salary Runs",
      "Account Access",
      "Reports",
      "Audit Trail",
      "Employees",
      "Hostel",
    ]) {
      expect(teacher).not.toContain(hidden);
    }
  });

  it("Manager cannot collect fees or post vouchers; Accountant cannot manage exams", () => {
    expect(menu("manager")).not.toContain("Fee Collection");
    expect(menu("manager")).not.toContain("Payments and Expenses");
    expect(menu("manager")).toContain("Exams and Tests");
    expect(menu("accountant")).toContain("Fee Collection");
    expect(menu("accountant")).not.toContain("Exams and Tests");
    expect(menu("accountant")).not.toContain("Account Access");
  });

  it("Founders for Owner and Accountant only, not Manager (T4.5, D-127)", () => {
    for (const label of ["Founders", "Founders and Payments"]) {
      expect(menu("accountant")).toContain(label);
      expect(menu("manager")).not.toContain(label);
      expect(menu("teacher")).not.toContain(label);
    }
  });

  it("Collection Reminders for Owner, Manager and Accountant, never Teacher (T4.3)", () => {
    expect(menu("manager")).toContain("Collection Reminders");
    expect(menu("accountant")).toContain("Collection Reminders");
    expect(menu("teacher")).not.toContain("Collection Reminders");
  });

  it("only Owner and Manager see Health Room (restricted records)", () => {
    expect(menu("accountant")).not.toContain("Health Room");
    expect(menu("manager")).toContain("Health Room");
  });

  it("combines several roles", () => {
    const both = labels(menuFor(["teacher", "accountant"], allBuilt));
    expect(both).toContain("Marks");
    expect(both).toContain("Fee Collection");
  });

  it("gives teachers three phone shortcuts", () => {
    expect(shortcutsFor(["teacher"], allBuilt).map((item) => item.label)).toEqual([
      "My Attendance",
      "My Account",
      "Attendance",
    ]);
  });
});

describe("Updated soon page", () => {
  it("finds a coming_soon module by its path", () => {
    const soonModule = { ...MODULES[0]!, key: "x", href: "/boarding/x", status: "coming_soon" as const, label: "X" };
    expect(comingSoonModuleAt("/boarding/x", [...MODULES, soonModule])?.label).toBe("X");
    expect(comingSoonModuleAt("/boarding/health-room")).toBeUndefined();
    expect(comingSoonModuleAt("/boarding/hostel")).toBeUndefined();
    expect(comingSoonModuleAt("/boarding/unknown")).toBeUndefined();
  });

  it("T6.1: Hostel opens for office roles and wardens, never for a plain teacher", () => {
    expect(canOpenPath("/boarding/hostel", ["accountant"])).toBe(true);
    expect(canOpenPath("/boarding/hostel", ["teacher"])).toBe(false);
    expect(canOpenPath("/boarding/health-room", ["accountant"])).toBe(false);
    expect(canOpenPath("/boarding/health-room", accessOf({ roles: ["teacher"], isHealthStaff: true }))).toBe(true);
    expect(canOpenPath("/boarding/health-room", accessOf({ roles: ["teacher"], isWarden: true }))).toBe(false);
    expect(canOpenPath("/boarding/hostel/print", accessOf({ roles: ["teacher"], isWarden: true }))).toBe(true);
    expect(labels(menuFor(["teacher"]))).not.toContain("Hostel");
    expect(labels(menuFor(accessOf({ roles: ["teacher"], isWarden: true })))).toContain("Hostel");
    expect(accessOf({ roles: ["teacher"] })).toEqual(["teacher"]);
  });

  it("flipping one flag removes the message and the Soon tag", () => {
    const flipped = MODULES.map((module) =>
      module.key === "health_room" ? { ...module, status: "active" as const } : module,
    );
    expect(comingSoonModuleAt("/boarding/health-room", flipped)).toBeUndefined();
    const health = menuFor(["owner"], flipped)
      .flatMap((group) => group.items)
      .find((item) => item.key === "health_room");
    expect(health?.soon).toBe(false);
    expect(comingSoonModuleAt("/boarding/unknown", flipped)).toBeUndefined();
  });

  it("a planned flag hides it from the menu entirely", () => {
    const hidden = MODULES.map((module) =>
      module.key === "hostel" ? { ...module, status: "planned" as const } : module,
    );
    expect(labels(menuFor(["owner"], hidden))).not.toContain("Hostel");
  });
});
