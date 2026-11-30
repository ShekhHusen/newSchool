import {
  Banknote,
  BarChart3,
  BedDouble,
  BookOpen,
  Boxes,
  Building2,
  Bus,
  CalendarCheck,
  CalendarClock,
  CalendarDays,
  ClipboardCheck,
  ClipboardList,
  DoorOpen,
  FileBadge,
  FileClock,
  FileText,
  Globe,
  GraduationCap,
  HandCoins,
  HeartPulse,
  Home,
  KeyRound,
  Landmark,
  Layers,
  ListChecks,
  Printer,
  LifeBuoy,
  Scale,
  ListOrdered,
  MapPin,
  MessageSquare,
  NotebookPen,
  Package,
  PiggyBank,
  Receipt,
  RefreshCw,
  ScrollText,
  Settings,
  ShieldCheck,
  ShoppingCart,
  Shirt,
  Smartphone,
  Truck,
  UserCheck,
  UserMinus,
  UserRound,
  Users,
  Wallet,
  type LucideIcon,
} from "lucide-react";
import type { Role } from "@/lib/roles";

/**
 * Module registry (D-011, D-063): every menu item, who sees it and whether it is built.
 * - active: built, shown in the menu
 * - coming_soon: shown with a "Soon" tag, opens the "Updated soon" page
 * - planned: not built yet, hidden; the task that builds it switches it to active
 * Groups and order follow PRD §4.1; roles follow the PRD §4 matrix.
 */
export type ModuleStatus = "active" | "coming_soon" | "planned";

/**
 * Who may open a module: an app role, or "warden" (T6.1, D-133): a user of any role who is
 * the warden of a hostel. Warden is not an app role; it comes from get_me().isWarden and the
 * database checks the hostel of every read.
 */
export type Access = Role | "warden" | "health";

/**
 * The access list of a signed-in user: roles, plus "warden" for a hostel warden and
 * "health" for health room staff named by the Owner (T6.5). Neither is an app role.
 */
export function accessOf(me: {
  roles: readonly Role[];
  isWarden?: boolean;
  isHealthStaff?: boolean;
}): Access[] {
  const access: Access[] = [...me.roles];
  if (me.isWarden) access.push("warden");
  if (me.isHealthStaff) access.push("health");
  return access;
}

/**
 * D-147: one string per access list (order does not matter). The menu compares the one it
 * was built with to get_me() now, so a user named health room staff (or a new warden) gets the
 * menu item without signing in again.
 */
export const accessSignature = (me: Parameters<typeof accessOf>[0]) => [...accessOf(me)].sort().join(",");

export type ModuleDef = {
  key: string;
  label: string;
  group: MenuGroupKey;
  href: string;
  icon: LucideIcon;
  roles: readonly Access[];
  status: ModuleStatus;
  /** Phone bottom bar (DESIGN §3). */
  shortcut?: boolean;
};

export const MENU_GROUPS = [
  { key: "overview", label: "Overview" },
  { key: "academics", label: "Academics" },
  { key: "people", label: "People" },
  { key: "money_in", label: "Money In" },
  { key: "money_out", label: "Money Out" },
  { key: "inventory", label: "Inventory" },
  { key: "generation", label: "Generation" },
  { key: "setup", label: "Setup" },
  { key: "boarding", label: "Boarding" },
  { key: "communication", label: "Communication" },
  { key: "administration", label: "Administration" },
  { key: "compliance", label: "Compliance" },
] as const;

export type MenuGroupKey = (typeof MENU_GROUPS)[number]["key"];

const ALL: readonly Role[] = ["owner", "manager", "accountant", "teacher"];
const STAFF: readonly Role[] = ["owner", "manager", "accountant"];
const OWNER_MANAGER: readonly Role[] = ["owner", "manager"];
const OWNER_ACCOUNTANT: readonly Role[] = ["owner", "accountant"];
const OWNER: readonly Role[] = ["owner"];

const m = (
  key: string,
  label: string,
  group: MenuGroupKey,
  href: string,
  icon: LucideIcon,
  roles: readonly Access[],
  status: ModuleStatus = "planned",
  shortcut = false,
): ModuleDef => ({ key, label, group, href, icon, roles, status, shortcut });

export const MODULES: readonly ModuleDef[] = [
  m("dashboard", "Dashboard", "overview", "/", Home, ALL, "active"),
  m("my_attendance", "My Attendance", "overview", "/my/attendance", UserCheck, ALL, "active", true),
  m("my_account", "My Account", "overview", "/my/account", Wallet, ALL, "active", true),

  m("classes", "Classes", "academics", "/academics/classes", Layers, ALL, "active"),
  m("subjects", "Subjects", "academics", "/academics/subjects", BookOpen, ALL, "active"),
  m("routine", "Class Routine", "academics", "/academics/routine", CalendarClock, ALL, "active"),
  m(
    "exams",
    "Exams and Tests",
    "academics",
    "/academics/exams",
    ClipboardList,
    OWNER_MANAGER,
    "active",
  ),
  m(
    "roll_numbers",
    "Roll Numbers",
    "academics",
    "/academics/roll-numbers",
    ListOrdered,
    OWNER_MANAGER,
    "active",
  ),
  m(
    "marks",
    "Marks",
    "academics",
    "/academics/marks",
    NotebookPen,
    [...OWNER_MANAGER, "teacher"],
    "active",
  ),
  m(
    "result_attendance",
    "Result Attendance",
    "academics",
    "/academics/result-attendance",
    CalendarCheck,
    [...OWNER_MANAGER, "teacher"],
    "active",
  ),
  m(
    "results",
    "Results",
    "academics",
    "/academics/results",
    GraduationCap,
    OWNER_MANAGER,
    "active",
  ),
  m(
    "certificates",
    "Certificates",
    "academics",
    "/academics/certificates",
    FileBadge,
    OWNER_MANAGER,
    "active",
  ),
  m("attendance", "Attendance", "academics", "/attendance", CalendarCheck, ALL, "active", true),
  m(
    "employee_attendance",
    "Employee Attendance",
    "academics",
    "/attendance/employees",
    UserCheck,
    STAFF,
    "active",
  ),
  m(
    "attendance_register",
    "Attendance Register",
    "academics",
    "/attendance/register",
    ListChecks,
    ALL,
    "active",
  ),
  m("leave", "Leave Applications", "academics", "/leave", FileClock, ALL, "active"),

  m("students", "Students", "people", "/people/students", Users, ALL, "active"),
  m("employees", "Employees", "people", "/people/employees", UserRound, STAFF, "active"),
  m("founders", "Founders", "people", "/people/founders", Landmark, OWNER_ACCOUNTANT, "active"),
  m("inactive", "Inactive lists", "people", "/people/inactive", UserMinus, STAFF, "active"),

  m(
    "fee_collection",
    "Fee Collection",
    "money_in",
    "/money-in/fees",
    Receipt,
    OWNER_ACCOUNTANT,
    "active",
  ),
  m(
    "journal_receipts",
    "Journal Receipts",
    "money_in",
    "/money-in/journal-receipts",
    ScrollText,
    OWNER_ACCOUNTANT,
    "active",
  ),
  m(
    "corrections",
    "Reverse and Adjust",
    "money_in",
    "/money-in/corrections",
    RefreshCw,
    STAFF,
    "active",
  ),
  m(
    "reminders",
    "Collection Reminders",
    "money_in",
    "/money-in/reminders",
    MessageSquare,
    STAFF,
    "active",
  ),
  m("sales", "Sales", "money_in", "/money-in/sales", ShoppingCart, STAFF, "active"),

  m(
    "payments",
    "Payments and Expenses",
    "money_out",
    "/money-out/payments",
    Banknote,
    OWNER_ACCOUNTANT,
    "active",
  ),
  m("purchases", "Purchases", "money_out", "/money-out/purchases", Package, STAFF, "active"),
  m(
    "supplier_payments",
    "Supplier Payments",
    "money_out",
    "/money-out/supplier-payments",
    HandCoins,
    STAFF,
    "active",
  ),
  m("suppliers", "Suppliers", "money_out", "/money-out/suppliers", Truck, STAFF, "active"),
  m("salary", "Employees and Salary", "money_out", "/money-out/salary", HandCoins, STAFF, "active"),
  m(
    "founder_payments",
    "Founders and Payments",
    "money_out",
    "/money-out/founders",
    PiggyBank,
    OWNER_ACCOUNTANT,
    "active",
  ),

  m("items", "Items", "inventory", "/inventory/items", Shirt, STAFF, "active"),
  m("stock", "Stock", "inventory", "/inventory/stock", Boxes, STAFF, "active"),

  m("dues", "Dues", "generation", "/generation/dues", FileText, STAFF, "active"),
  m(
    "salary_runs",
    "Salary Runs",
    "generation",
    "/generation/salary-runs",
    ClipboardCheck,
    STAFF,
    "active",
  ),
  m(
    "year_end",
    "Year-End",
    "generation",
    "/generation/year-end",
    RefreshCw,
    OWNER_MANAGER,
    "active",
  ),
  m(
    "new_year_setup",
    "New-Year Setup",
    "generation",
    "/generation/new-year",
    RefreshCw,
    STAFF,
    "active",
  ),

  m("fee_structures", "Classes and Fees", "setup", "/setup/fees", Receipt, STAFF, "active"),
  m("fee_plans", "Student Fee Plans", "setup", "/setup/fee-plans", FileText, STAFF, "active"),
  m("transport", "Transport", "setup", "/setup/transport", Bus, STAFF, "active"),
  m("addresses", "Local Addresses", "setup", "/setup/addresses", MapPin, OWNER_MANAGER),
  m("heads", "Income and Expense Heads", "setup", "/setup/heads", Layers, STAFF, "active"),
  m("banks", "Bank Accounts", "setup", "/setup/banks", Landmark, STAFF, "active"),
  m(
    "opening_balances",
    "Opening Balances",
    "setup",
    "/setup/opening-balances",
    PiggyBank,
    STAFF,
    "active",
  ),
  m(
    "attendance_types",
    "Attendance Types",
    "setup",
    "/setup/attendance-types",
    CalendarCheck,
    OWNER_ACCOUNTANT,
    "active",
  ),
  m("grading", "Grading", "setup", "/setup/grading", GraduationCap, OWNER_MANAGER),

  m(
    "hostel",
    "Hostel",
    "boarding",
    "/boarding/hostel",
    BedDouble,
    [...STAFF, "warden"],
    "active",
  ),
  m(
    "mess_laundry",
    "Mess and Laundry",
    "boarding",
    "/boarding/mess-laundry",
    Shirt,
    [...STAFF, "warden"],
    "active",
  ),
  m(
    "outpass",
    "Outpass and Guardian Visits",
    "boarding",
    "/boarding/outpass",
    DoorOpen,
    [...OWNER_MANAGER, "warden"],
    "active",
  ),
  m(
    "health_room",
    "Health Room",
    "boarding",
    "/boarding/health-room",
    HeartPulse,
    [...OWNER_MANAGER, "health"],
    "active",
  ),

  m(
    "messages",
    "Messages",
    "communication",
    "/communication/messages",
    MessageSquare,
    OWNER_MANAGER,
    "active",
  ),
  m("events", "Events", "communication", "/communication/events", CalendarDays, ALL, "active"),

  m(
    "organization",
    "Organization",
    "administration",
    "/admin/organization",
    Building2,
    OWNER_MANAGER,
    "active",
  ),
  m("settings", "Settings", "administration", "/admin/settings", Settings, OWNER_MANAGER, "active"),
  m(
    "number_series",
    "Number Series",
    "administration",
    "/admin/number-series",
    ListChecks,
    STAFF,
    "active",
  ),
  m("sms_settings", "SMS Settings", "administration", "/admin/sms", Smartphone, OWNER, "active"),
  m("portal_settings", "Parent Portal", "administration", "/admin/portal", Globe, OWNER, "active"),
  m(
    "account_access",
    "Account Access",
    "administration",
    "/admin/account-access",
    KeyRound,
    OWNER,
    "active",
  ),

  m(
    "cutover",
    "Cut-over",
    "administration",
    "/admin/cutover",
    ListChecks,
    OWNER_ACCOUNTANT,
    "active",
  ),
  // T7.5 (D-143): printer test sheet and the accountant's sign-off of every A4 layout.
  m("print_test", "Print Test", "administration", "/admin/print-test", Printer, STAFF, "active"),
  // T7.6 (D-144): old software and SchoolFlow side by side (Manager reads).
  m("parallel_run", "Parallel Run", "administration", "/admin/parallel-run", Scale, STAFF, "active"),
  // T7.7 (D-145): go-live support; everyone sees their own requests, the Owner all.
  m("support", "Support Requests", "administration", "/support", LifeBuoy, ALL, "active"),

  m("reports", "Reports", "compliance", "/reports", BarChart3, STAFF, "active"),
  m("audit", "Audit Trail", "compliance", "/admin/audit", ShieldCheck, OWNER, "active"),
];

export type MenuItem = {
  key: string;
  href: string;
  label: string;
  icon: LucideIcon;
  soon: boolean;
};
export type MenuGroup = { key: MenuGroupKey; label: string; items: MenuItem[] };

const toItem = (module: ModuleDef): MenuItem => ({
  key: module.key,
  href: module.href,
  label: module.label,
  icon: module.icon,
  soon: module.status === "coming_soon",
});

function visibleTo(roles: readonly Access[], modules: readonly ModuleDef[]): ModuleDef[] {
  return modules.filter(
    (module) => module.status !== "planned" && module.roles.some((role) => roles.includes(role)),
  );
}

/** Menu groups for a user with these roles; empty groups are left out. */
export function menuFor(
  roles: readonly Access[],
  modules: readonly ModuleDef[] = MODULES,
): MenuGroup[] {
  const visible = visibleTo(roles, modules);
  return MENU_GROUPS.map((group) => ({
    key: group.key,
    label: group.label,
    items: visible.filter((module) => module.group === group.key).map(toItem),
  })).filter((group) => group.items.length > 0);
}

/** Phone bottom bar items for these roles (at most four). */
export function shortcutsFor(
  roles: readonly Access[],
  modules: readonly ModuleDef[] = MODULES,
): MenuItem[] {
  return visibleTo(roles, modules)
    .filter((module) => module.shortcut)
    .slice(0, 4)
    .map(toItem);
}

/** The "Updated soon" module at this path, if any. */
export function comingSoonModuleAt(
  path: string,
  modules: readonly ModuleDef[] = MODULES,
): ModuleDef | undefined {
  return modules.find((module) => module.href === path && module.status === "coming_soon");
}

/**
 * The module that owns this URL (exact href or below it), longest match first.
 * The dashboard ("/") owns only "/" itself.
 */
export function moduleForPath(
  path: string,
  modules: readonly ModuleDef[] = MODULES,
): ModuleDef | undefined {
  let best: ModuleDef | undefined;
  for (const candidate of modules) {
    const { href } = candidate;
    const owns = href === "/" ? path === "/" : path === href || path.startsWith(`${href}/`);
    if (owns && (!best || href.length > best.href.length)) best = candidate;
  }
  return best;
}

/**
 * Role guard for pages (T1.2): false when the URL belongs to a module none of the
 * roles may use, whether it is built yet or not. URLs outside the registry are left
 * to their page (for example /forbidden or the dev pages).
 */
export function canOpenPath(
  path: string,
  roles: readonly Access[],
  modules: readonly ModuleDef[] = MODULES,
): boolean {
  const owner = moduleForPath(path, modules);
  return !owner || owner.roles.some((role) => roles.includes(role));
}

/** Menu for the API (D-064): the same items without icons. */
export function menuDataFor(roles: readonly Access[], modules: readonly ModuleDef[] = MODULES) {
  return menuFor(roles, modules).map((group) => ({
    key: group.key,
    label: group.label,
    items: group.items.map(({ key, href, label, soon }) => ({ key, href, label, soon })),
  }));
}
