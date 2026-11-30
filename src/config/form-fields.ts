import type { Role } from "@/lib/roles";

/**
 * Field registry (D-045, ARCHITECTURE §20): every configurable screen and its fields.
 * - core: always shown; `required` is fixed by the code
 * - optional: shown by default; the school may hide it or make it required (Configure)
 * Keys are stable: they name the database column and the API property. Each form task
 * registers its screen here from docs/FIELDS.md.
 */
export type FieldType =
  | "text"
  | "email"
  | "phone"
  | "textarea"
  | "url"
  | "image"
  /** AD date "YYYY-MM-DD" in the API; entered and shown in BS. */
  | "date"
  /** One of `options`. */
  | "select"
  /** Number between `min` and `max` with at most `decimals` decimals. */
  | "number"
  /** Yes/no. */
  | "boolean"
  /** Province, district, municipality (lookups), ward and tole: five columns, one toggle. */
  | "address"
  /** Several of `options`, stored as comma-separated values (e.g. documents received). */
  | "checklist";

export type FieldOption = { value: string; label: string };

export type FieldDef = {
  key: string;
  label: string;
  type: FieldType;
  core: boolean;
  /** Core fields: whether the value is mandatory. Optional fields start not required. */
  required?: boolean;
  maxLength: number;
  /** For type "select" and "checklist". */
  options?: readonly FieldOption[];
  /** For type "number". */
  min?: number;
  max?: number;
  decimals?: number;
};

const marks = (key: string, label: string): FieldDef => ({
  key,
  label,
  type: "number",
  core: false,
  maxLength: 8,
  min: 0,
  max: 1000,
  decimals: 2,
});
const creditHours = (key: string, label: string): FieldDef => ({
  key,
  label,
  type: "number",
  core: false,
  maxLength: 5,
  min: 0,
  max: 99,
  decimals: 2,
});

export const CLASS_GROUPS: readonly FieldOption[] = [
  { value: "primary", label: "Primary" },
  { value: "secondary", label: "Secondary" },
];
export const SUBJECT_TYPES: readonly FieldOption[] = [
  { value: "compulsory", label: "Compulsory" },
  { value: "optional", label: "Optional" },
];
export const EXAM_TYPES: readonly FieldOption[] = [
  { value: "theory_practical", label: "Theory + Practical" },
  { value: "theory", label: "Theory only" },
  { value: "practical", label: "Practical only" },
];

export const EMPLOYMENT_TYPES: readonly FieldOption[] = [
  { value: "permanent", label: "Permanent" },
  { value: "contract", label: "Contract" },
  { value: "part_time", label: "Part-time" },
  { value: "daily_wage", label: "Daily wage" },
];

export const GENDERS: readonly FieldOption[] = [
  { value: "male", label: "Male" },
  { value: "female", label: "Female" },
  { value: "other", label: "Other" },
];

export const BLOOD_GROUPS: readonly FieldOption[] = [
  "A+",
  "A-",
  "B+",
  "B-",
  "AB+",
  "AB-",
  "O+",
  "O-",
].map((value) => ({ value, label: value }));

export const RESIDENCE_TYPES: readonly FieldOption[] = [
  { value: "day_scholar", label: "Day scholar" },
  { value: "hostel", label: "Hostel" },
];

export const DOCUMENTS_RECEIVED: readonly FieldOption[] = [
  { value: "birth_certificate", label: "Birth certificate" },
  { value: "previous_marksheet", label: "Previous marksheet" },
  { value: "transfer_certificate", label: "Transfer certificate" },
  { value: "character_certificate", label: "Character certificate" },
  { value: "photos", label: "Photos" },
  { value: "parent_citizenship", label: "Parent's citizenship copy" },
];

export const GUARDIAN_RELATIONS: readonly FieldOption[] = [
  { value: "father", label: "Father" },
  { value: "mother", label: "Mother" },
  { value: "grandfather", label: "Grandfather" },
  { value: "other", label: "Other" },
];

const price = (key: string, label: string): FieldDef => ({
  key,
  label,
  type: "number",
  core: true,
  maxLength: 12,
  min: 0,
  max: 10000000,
  decimals: 2,
});
const reorder = (key: string, label: string): FieldDef => ({
  key,
  label,
  type: "number",
  core: true,
  maxLength: 7,
  min: 0,
  max: 1000000,
  decimals: 0,
});
const text = (key: string, label: string, maxLength: number, core = false): FieldDef => ({
  key,
  label,
  type: "text",
  core,
  maxLength,
});

export const HOSTEL_TYPE_OPTIONS: readonly FieldOption[] = [
  { value: "boys", label: "Boys" },
  { value: "girls", label: "Girls" },
  { value: "mixed", label: "Mixed" },
];

export const BS_MONTHS: readonly FieldOption[] = [
  "Baisakh",
  "Jestha",
  "Asar",
  "Shrawan",
  "Bhadra",
  "Ashwin",
  "Kartik",
  "Mangsir",
  "Poush",
  "Magh",
  "Falgun",
  "Chaitra",
].map((label, index) => ({ value: String(index + 1), label }));
export const HEAD_KINDS: readonly FieldOption[] = [
  { value: "income", label: "Income" },
  { value: "expense", label: "Expense" },
];
export const PAYMENT_METHODS: readonly FieldOption[] = [
  { value: "cash", label: "Cash" },
  { value: "bank", label: "Bank" },
  { value: "cheque", label: "Cheque" },
  { value: "ewallet", label: "E-wallet" },
];
export const FEE_CATEGORIES: readonly FieldOption[] = [
  "tuition",
  "admission",
  "exam",
  "transport",
  "hostel",
  "mess",
  "computer",
  "library",
  "sports",
  "other",
].map((value) => ({ value, label: value.charAt(0).toUpperCase() + value.slice(1) }));
export const FEE_FREQUENCIES: readonly FieldOption[] = [
  { value: "monthly", label: "Monthly" },
  { value: "yearly", label: "Yearly" },
  { value: "one_time", label: "One time" },
];
export const APPLIES_TO: readonly FieldOption[] = [
  { value: "all", label: "All students" },
  { value: "new", label: "New students" },
  { value: "old", label: "Old students" },
];
export const CONCESSION_TYPES: readonly FieldOption[] = [
  { value: "discount", label: "Discount" },
  { value: "scholarship", label: "Scholarship" },
  { value: "sibling", label: "Sibling" },
  { value: "staff_child", label: "Staff child" },
];
export const VALUE_KINDS: readonly FieldOption[] = [
  { value: "fixed", label: "Fixed amount" },
  { value: "percent", label: "Percent" },
];
export const SERIES_KINDS: readonly FieldOption[] = [
  { value: "auto", label: "Auto number" },
  { value: "alphanumeric", label: "Alphanumeric" },
  { value: "numeric", label: "Numeric only" },
];

/** BS month (blank = every month). */
const monthField = (): FieldDef => ({
  key: "bs_month",
  label: "BS month (blank = every month)",
  type: "select",
  core: true,
  maxLength: 2,
  options: BS_MONTHS,
});
/** Rupees in the form and API (2 decimals); stored as *_paisa. */
const amountField = (key: string, label: string, required = true): FieldDef => ({
  key,
  label,
  type: "number",
  core: true,
  required,
  maxLength: 14,
  min: 0,
  max: 999999999,
  decimals: 2,
});

/** Who may configure a screen (D-045): Owner all; Manager people and academic; Accountant money. */
export type ScreenArea = "people" | "academic" | "money" | "admin";

export type ScreenDef = {
  key: string;
  label: string;
  area: ScreenArea;
  /** Shown only in development (D-066). */
  devOnly?: boolean;
  fields: readonly FieldDef[];
};

export const CONFIGURE_ROLES: Record<ScreenArea, readonly Role[]> = {
  people: ["owner", "manager"],
  academic: ["owner", "manager"],
  money: ["owner", "accountant"],
  admin: ["owner"],
};

export const FORM_SCREENS: readonly ScreenDef[] = [
  {
    // FIELDS §18 Employee (T1.7, Field Sheet approved). Status, status reason and date
    // are set by Deactivate/Reactivate; the linked login by the Owner; Address comes
    // with the lookups in T1.6; Documents with the attachments task.
    key: "employees",
    label: "Employees",
    area: "people",
    fields: [
      {
        key: "code",
        label: "Employee code",
        type: "text",
        core: true,
        required: true,
        maxLength: 20,
      },
      { key: "full_name", label: "Name", type: "text", core: true, required: true, maxLength: 200 },
      {
        key: "employment_type",
        label: "Employment type",
        type: "select",
        core: true,
        required: true,
        maxLength: 20,
        options: EMPLOYMENT_TYPES,
      },
      {
        key: "designation",
        label: "Designation",
        type: "text",
        core: true,
        required: true,
        maxLength: 100,
      },
      { key: "phone", label: "Phone", type: "phone", core: true, maxLength: 20 },
      {
        key: "joined_on",
        label: "Joining date",
        type: "date",
        core: true,
        required: true,
        maxLength: 10,
      },
      { key: "photo_path", label: "Photo", type: "image", core: false, maxLength: 300 },
      { key: "date_of_birth", label: "Date of birth", type: "date", core: false, maxLength: 10 },
      {
        key: "gender",
        label: "Gender",
        type: "select",
        core: false,
        maxLength: 10,
        options: GENDERS,
      },
      { key: "email", label: "Email", type: "email", core: false, maxLength: 200 },
      { key: "qualification", label: "Qualification", type: "text", core: false, maxLength: 200 },
      {
        key: "pan_or_citizenship_no",
        label: "PAN / citizenship no.",
        type: "text",
        core: false,
        maxLength: 50,
      },
      { key: "bank_name", label: "Salary bank name", type: "text", core: false, maxLength: 100 },
      {
        key: "bank_account_no",
        label: "Salary bank account no.",
        type: "text",
        core: false,
        maxLength: 40,
      },
      {
        key: "bank_account_name",
        label: "Salary bank account name",
        type: "text",
        core: false,
        maxLength: 200,
      },
      { key: "ssf_pf_no", label: "SSF / PF number", type: "text", core: false, maxLength: 50 },
      {
        key: "emergency_contact_name",
        label: "Emergency contact name",
        type: "text",
        core: false,
        maxLength: 200,
      },
      {
        key: "emergency_contact_phone",
        label: "Emergency contact phone",
        type: "phone",
        core: false,
        maxLength: 20,
      },
      {
        key: "emergency_contact_relation",
        label: "Emergency contact relation",
        type: "text",
        core: false,
        maxLength: 50,
      },
      // T1.6: province, district, municipality (lookups), ward and tole.
      { key: "address", label: "Address", type: "address", core: false, maxLength: 100 },
    ],
  },
  {
    // FIELDS §15 Student and §19 Admission (T1.8). Class and section are chosen from the
    // school's classes (rendered by the student form); status, reason and date are set by
    // Deactivate / Re-admit; the family by sibling linking. Restricted (Owner and Manager
    // only, SECURITY §5): birth certificate no., IEMIS code, blood group, emergency
    // contact, medical notes. Transport (T4.2) is one switch: route, stop and fee start
    // month are picked by the form and saved through transport_assign (D-123); fee plan
    // lines and concessions are on the Student Fee Plans screen (T1.12).
    key: "students",
    label: "Students",
    area: "people",
    fields: [
      {
        key: "student_no",
        label: "Student number",
        type: "text",
        core: true,
        required: true,
        maxLength: 30,
      },
      {
        key: "joined_on",
        label: "Date of joining",
        type: "date",
        core: true,
        required: true,
        maxLength: 10,
      },
      { key: "class_id", label: "Class", type: "text", core: true, required: true, maxLength: 36 },
      { key: "section_id", label: "Section", type: "text", core: true, maxLength: 36 },
      {
        key: "roll_no",
        label: "Roll number",
        type: "number",
        core: true,
        maxLength: 4,
        min: 1,
        max: 9999,
        decimals: 0,
      },
      text("iemis_code", "IEMIS code", 30, true),
      { key: "full_name", label: "Name", type: "text", core: true, required: true, maxLength: 200 },
      {
        key: "gender",
        label: "Gender",
        type: "select",
        core: true,
        maxLength: 10,
        options: GENDERS,
      },
      { key: "date_of_birth", label: "Date of birth", type: "date", core: true, maxLength: 10 },
      text("birth_certificate_no", "Birth certificate no.", 50, true),
      {
        key: "blood_group",
        label: "Blood group",
        type: "select",
        core: true,
        maxLength: 3,
        options: BLOOD_GROUPS,
      },
      { key: "address", label: "Address", type: "address", core: true, maxLength: 100 },
      text("old_ledger_name", "Old ledger name", 200, true),
      { key: "opening_date", label: "Opening date", type: "date", core: true, maxLength: 10 },
      {
        // Rupees in the form and API; stored as opening_balance_paisa. Negative = advance.
        key: "opening_balance",
        label: "Opening balance (Rs.)",
        type: "number",
        core: true,
        maxLength: 14,
        min: -99999999,
        max: 99999999,
        decimals: 2,
      },
      { key: "photo_path", label: "Photo", type: "image", core: false, maxLength: 300 },
      text("previous_school", "Previous school", 200),
      text("previous_class", "Previous class", 50),
      text("nationality", "Nationality", 50),
      {
        key: "residence_type",
        label: "Day scholar / hostel",
        type: "select",
        core: false,
        maxLength: 12,
        options: RESIDENCE_TYPES,
      },
      text("emergency_contact_name", "Emergency contact name", 200),
      {
        key: "emergency_contact_phone",
        label: "Emergency contact phone",
        type: "phone",
        core: false,
        maxLength: 20,
      },
      text("emergency_contact_relation", "Emergency contact relation", 50),
      {
        key: "medical_notes",
        label: "Medical notes",
        type: "textarea",
        core: false,
        maxLength: 1000,
      },
      {
        key: "documents_received",
        label: "Documents received",
        type: "checklist",
        core: false,
        maxLength: 500,
        options: DOCUMENTS_RECEIVED,
      },
      {
        // Not a student column: the form shows route, stop and fee start month and the
        // API saves them with transport_assign / transport_end (T4.2, D-050, D-123).
        key: "transport",
        label: "Transport route, stop and fee start month",
        type: "boolean",
        core: false,
        maxLength: 5,
      },
    ],
  },
  {
    // FIELDS §16 Guardian (T1.8): one row per guardian on the admission form.
    key: "guardians",
    label: "Guardians",
    area: "people",
    fields: [
      {
        key: "relation",
        label: "Relation",
        type: "select",
        core: true,
        required: true,
        maxLength: 12,
        options: GUARDIAN_RELATIONS,
      },
      { key: "full_name", label: "Name", type: "text", core: true, required: true, maxLength: 200 },
      { key: "phone", label: "Phone", type: "phone", core: true, maxLength: 20 },
      { key: "email", label: "Email", type: "email", core: true, maxLength: 200 },
      { key: "address", label: "Address", type: "address", core: true, maxLength: 100 },
      { key: "is_primary", label: "Primary contact", type: "boolean", core: true, maxLength: 5 },
      text("occupation", "Occupation", 100),
      { key: "alt_phone", label: "Alternate phone", type: "phone", core: false, maxLength: 20 },
      {
        key: "is_emergency_contact",
        label: "Emergency contact",
        type: "boolean",
        core: false,
        maxLength: 5,
      },
    ],
  },
  // ---- Money setup (T1.11, T1.11b, T1.12): Owner and Accountant configure (money). ----
  {
    // FIELDS §22 Bank account; its ledger account is created automatically.
    key: "bank_accounts",
    label: "Bank accounts",
    area: "money",
    fields: [
      {
        key: "name",
        label: "Account name",
        type: "text",
        core: true,
        required: true,
        maxLength: 100,
      },
      {
        key: "bank_name",
        label: "Bank name",
        type: "text",
        core: true,
        required: true,
        maxLength: 100,
      },
      {
        key: "account_ref_masked",
        label: "Account number (masked, e.g. ****4321)",
        type: "text",
        core: true,
        maxLength: 30,
      },
      { key: "is_active", label: "Active", type: "boolean", core: true, maxLength: 5 },
    ],
  },
  {
    // FIELDS §21 Income and expense heads; each gets its own ledger account.
    key: "income_expense_heads",
    label: "Income and expense heads",
    area: "money",
    fields: [
      { key: "name", label: "Head name", type: "text", core: true, required: true, maxLength: 100 },
      {
        key: "kind",
        label: "Kind",
        type: "select",
        core: true,
        required: true,
        maxLength: 10,
        options: HEAD_KINDS,
      },
      text("head_group", "Head group", 50),
      {
        key: "default_payment_method",
        label: "Default payment method",
        type: "select",
        core: false,
        maxLength: 10,
        options: PAYMENT_METHODS,
      },
      { key: "is_active", label: "Active", type: "boolean", core: true, maxLength: 5 },
    ],
  },
  {
    // FIELDS §23 Fee head. Refundable is stored only; every head posts as income (D-057).
    key: "fee_heads",
    label: "Fee heads",
    area: "money",
    fields: [
      { key: "name", label: "Fee head", type: "text", core: true, required: true, maxLength: 100 },
      {
        key: "display_order",
        label: "Display order",
        type: "number",
        core: true,
        maxLength: 3,
        min: 0,
        max: 999,
        decimals: 0,
      },
      { key: "is_active", label: "Active", type: "boolean", core: true, maxLength: 5 },
      {
        key: "category",
        label: "Category",
        type: "select",
        core: false,
        maxLength: 12,
        options: FEE_CATEGORIES,
      },
      {
        key: "is_refundable",
        label: "Refundable (stored only, D-057)",
        type: "boolean",
        core: false,
        maxLength: 5,
      },
      {
        key: "default_frequency",
        label: "Default frequency",
        type: "select",
        core: false,
        maxLength: 10,
        options: FEE_FREQUENCIES,
      },
    ],
  },
  {
    // FIELDS §24 Fee structure (class default). Year, class and head come from the screen.
    key: "fee_structure_lines",
    label: "Class fees",
    area: "money",
    fields: [
      monthField(),
      amountField("amount", "Amount (Rs.)"),
      {
        key: "due_day",
        label: "Due day of month",
        type: "number",
        core: false,
        maxLength: 2,
        min: 1,
        max: 32,
        decimals: 0,
      },
      {
        key: "applies_to",
        label: "New / old students",
        type: "select",
        core: false,
        maxLength: 3,
        options: APPLIES_TO,
      },
    ],
  },
  {
    // FIELDS §25 Student fee plan line; replaces the class default for this student.
    key: "student_fee_plan_lines",
    label: "Student fee plan",
    area: "money",
    fields: [
      monthField(),
      amountField("amount", "Amount (Rs.)"),
      { key: "reason", label: "Reason", type: "text", core: true, required: true, maxLength: 300 },
      { key: "valid_from", label: "Valid from", type: "date", core: false, maxLength: 10 },
      { key: "valid_to", label: "Valid to", type: "date", core: false, maxLength: 10 },
    ],
  },
  {
    // FIELDS §26 Concession: fixed amount or percent, per head or every head.
    key: "concessions",
    label: "Concessions",
    area: "money",
    fields: [
      {
        key: "concession_type",
        label: "Type",
        type: "select",
        core: true,
        required: true,
        maxLength: 12,
        options: CONCESSION_TYPES,
      },
      {
        key: "value_kind",
        label: "Fixed or percent",
        type: "select",
        core: true,
        required: true,
        maxLength: 8,
        options: VALUE_KINDS,
      },
      amountField("amount", "Amount (Rs.), for fixed", false),
      {
        key: "percent",
        label: "Percent, for percent",
        type: "number",
        core: true,
        maxLength: 6,
        min: 0.01,
        max: 100,
        decimals: 2,
      },
      {
        key: "valid_from",
        label: "Valid from",
        type: "date",
        core: true,
        required: true,
        maxLength: 10,
      },
      { key: "valid_to", label: "Valid to", type: "date", core: true, maxLength: 10 },
      { key: "reason", label: "Reason", type: "text", core: true, required: true, maxLength: 300 },
      { key: "is_active", label: "Active", type: "boolean", core: true, maxLength: 5 },
      text("approved_by", "Approved by", 100),
      text("sponsor_name", "Scholarship / sponsor name", 200),
    ],
  },
  {
    // FIELDS Masters §29 Supplier (T1.17). Name, phone, address are the working fields.
    key: "suppliers",
    label: "Suppliers",
    area: "money",
    fields: [
      {
        key: "name",
        label: "Supplier name",
        type: "text",
        core: true,
        required: true,
        maxLength: 150,
      },
      { key: "phone", label: "Phone", type: "phone", core: true, maxLength: 20 },
      { key: "address", label: "Address", type: "text", core: true, maxLength: 200 },
      text("pan_vat_no", "PAN / VAT no.", 30),
      text("contact_person", "Contact person", 100),
      { key: "email", label: "Email", type: "email", core: false, maxLength: 150 },
    ],
  },
  {
    // FIELDS Masters §19 Founder (T4.1). Status is Archive / Restore on the list.
    key: "founders",
    label: "Founders",
    area: "money",
    fields: [
      {
        key: "name",
        label: "Founder name",
        type: "text",
        core: true,
        required: true,
        maxLength: 150,
      },
      { key: "phone", label: "Phone", type: "phone", core: true, maxLength: 20 },
      text("address", "Address", 200),
      { key: "email", label: "Email", type: "email", core: false, maxLength: 150 },
      {
        key: "share_percent",
        label: "Share (%)",
        type: "number",
        core: false,
        maxLength: 6,
        min: 0,
        max: 100,
        decimals: 2,
      },
    ],
  },
  {
    // FIELDS Masters §32 Transport route (T4.2, D-050). Seats drive the capacity warning.
    key: "transport_routes",
    label: "Transport routes",
    area: "people",
    fields: [
      {
        key: "name",
        label: "Route name",
        type: "text",
        core: true,
        required: true,
        maxLength: 100,
      },
      text("vehicle_no", "Vehicle number", 30),
      text("driver_name", "Driver name", 100),
      { key: "driver_phone", label: "Driver phone", type: "phone", core: false, maxLength: 20 },
      {
        key: "capacity",
        label: "Seats",
        type: "number",
        core: false,
        maxLength: 3,
        min: 1,
        max: 500,
        decimals: 0,
      },
    ],
  },
  {
    // FIELDS Masters §32-33: stops (pickup points) of a route carry the monthly fee and
    // replace the local address list (D-050).
    key: "route_stops",
    label: "Route stops",
    area: "people",
    fields: [
      { key: "name", label: "Stop name", type: "text", core: true, required: true, maxLength: 100 },
      amountField("fee", "Monthly fee (Rs.)"),
      text("ward", "Ward", 30),
      text("municipality", "Municipality", 100),
      {
        key: "sort_no",
        label: "Order on the route",
        type: "number",
        core: false,
        maxLength: 3,
        min: 0,
        max: 999,
        decimals: 0,
      },
    ],
  },
  {
    // T6.1 hostels (blocks): name, boys / girls / mixed, monthly fee (each room may override).
    key: "hostels",
    label: "Hostels",
    area: "people",
    fields: [
      { key: "name", label: "Hostel name", type: "text", core: true, required: true, maxLength: 100 },
      {
        key: "hostel_type",
        label: "Type",
        type: "select",
        core: true,
        required: true,
        maxLength: 10,
        options: HOSTEL_TYPE_OPTIONS,
      },
      amountField("monthly_fee", "Monthly hostel fee (Rs.)"),
      { key: "note", label: "Note", type: "textarea", core: false, maxLength: 300 },
    ],
  },
  {
    // T6.3 mess plans (e.g. Full board, Lunch only) with a monthly fee (the Mess Fee line).
    key: "mess_plans",
    label: "Mess plans",
    area: "people",
    fields: [
      { key: "name", label: "Plan name", type: "text", core: true, required: true, maxLength: 100 },
      amountField("monthly_fee", "Monthly mess fee (Rs.)"),
      { key: "note", label: "Note", type: "textarea", core: false, maxLength: 300 },
    ],
  },
  {
    // T6.1 rooms of a hostel: number, floor and capacity (that many beds are made); an
    // optional room type and a fee that overrides the hostel fee.
    key: "hostel_rooms",
    label: "Hostel rooms",
    area: "people",
    fields: [
      { key: "room_no", label: "Room number", type: "text", core: true, required: true, maxLength: 20 },
      {
        key: "floor",
        label: "Floor (0 = ground)",
        type: "number",
        core: true,
        required: true,
        maxLength: 3,
        min: -5,
        max: 50,
        decimals: 0,
      },
      {
        key: "capacity",
        label: "Capacity (beds)",
        type: "number",
        core: true,
        required: true,
        maxLength: 3,
        min: 1,
        max: 100,
        decimals: 0,
      },
      text("room_type", "Room type (e.g. Single, Dormitory)", 50),
      { ...amountField("fee", "Room fee (Rs., empty = hostel fee)", false), core: false },
    ],
  },
  {
    // FIELDS Masters §30 Inventory item (T1.18). Prices and reorder level are for an item
    // without sizes (its one "Standard" size); items with sizes set them per size.
    key: "items",
    label: "Items",
    area: "money",
    fields: [
      { key: "name", label: "Item name", type: "text", core: true, required: true, maxLength: 150 },
      {
        key: "category",
        label: "Category (e.g. Books, Uniform)",
        type: "text",
        core: true,
        required: true,
        maxLength: 60,
      },
      {
        key: "has_variants",
        label: "Has size variants",
        type: "boolean",
        core: true,
        maxLength: 5,
      },
      price("purchase_price", "Purchase price (Rs., no sizes)"),
      price("sale_price", "Sale price (Rs., no sizes)"),
      reorder("reorder_level", "Reorder level (no sizes)"),
      text("item_code", "Item code", 30),
      text("unit", "Unit", 20),
      { key: "description", label: "Description", type: "textarea", core: false, maxLength: 300 },
    ],
  },
  {
    // FIELDS Masters §31 Item variant (size).
    key: "item_variants",
    label: "Item sizes",
    area: "money",
    fields: [
      { key: "label", label: "Size", type: "text", core: true, required: true, maxLength: 40 },
      price("purchase_price", "Purchase price (Rs.)"),
      price("sale_price", "Sale price (Rs.)"),
      reorder("reorder_level", "Reorder level"),
    ],
  },
  {
    // FIELDS §6 Number series (D-048). Document type is chosen when the series is made.
    key: "number_series",
    label: "Number series",
    area: "money",
    fields: [
      {
        key: "start_no",
        label: "Start number",
        type: "number",
        core: true,
        required: true,
        maxLength: 12,
        min: 0,
        max: 999999999999,
        decimals: 0,
      },
      {
        key: "restart_each_year",
        label: "Restart every fiscal year",
        type: "boolean",
        core: true,
        maxLength: 5,
      },
      { key: "is_active", label: "Active", type: "boolean", core: true, maxLength: 5 },
      {
        key: "kind",
        label: "Numbering style",
        type: "select",
        core: false,
        maxLength: 12,
        options: SERIES_KINDS,
      },
      text("prefix", "Prefix ({FY} = fiscal year)", 20),
      text("suffix", "Suffix", 20),
      {
        key: "body_length",
        label: "Body length (digits)",
        type: "number",
        core: false,
        maxLength: 2,
        min: 1,
        max: 12,
        decimals: 0,
      },
      {
        key: "total_length",
        label: "Total length",
        type: "number",
        core: false,
        maxLength: 2,
        min: 1,
        max: 40,
        decimals: 0,
      },
      {
        key: "end_no",
        label: "End number",
        type: "number",
        core: false,
        maxLength: 12,
        min: 1,
        max: 999999999999,
        decimals: 0,
      },
      { key: "valid_from", label: "Valid from", type: "date", core: false, maxLength: 10 },
      { key: "valid_to", label: "Valid to", type: "date", core: false, maxLength: 10 },
    ],
  },
  {
    // FIELDS §7 Class (T1.6). Its subjects come from the class-subject mapping.
    key: "classes",
    label: "Classes",
    area: "academic",
    fields: [
      { key: "name", label: "Class name", type: "text", core: true, required: true, maxLength: 50 },
      {
        key: "display_order",
        label: "Display order",
        type: "number",
        core: true,
        required: true,
        maxLength: 3,
        min: 0,
        max: 999,
        decimals: 0,
      },
      {
        key: "class_group",
        label: "Class group",
        type: "select",
        core: false,
        maxLength: 10,
        options: CLASS_GROUPS,
      },
      // 2-digit code used by the symbol number pattern (GRADING §6, D-107).
      {
        key: "class_code",
        label: "Class code (2 digits)",
        type: "text",
        core: false,
        maxLength: 2,
      },
    ],
  },
  {
    // FIELDS Entries §27 Certificate issue (T3.7); template fields switch with Configure (D-055).
    key: "certificates",
    label: "Certificates",
    area: "academic",
    fields: [
      {
        key: "issued_on",
        label: "Issue date",
        type: "date",
        core: true,
        required: true,
        maxLength: 10,
      },
      { key: "conduct_remark", label: "Conduct remark", type: "text", core: false, maxLength: 300 },
      {
        key: "last_class_attended",
        label: "Last class attended",
        type: "text",
        core: false,
        maxLength: 100,
      },
      { key: "purpose", label: "Purpose", type: "text", core: false, maxLength: 300 },
    ],
  },
  {
    // FIELDS Entries §23 Exam creation (T3.2). Kind, terminal number, class and academic
    // year are chosen on the exam form itself; subjects come from the class (Marks Setup).
    key: "exams",
    label: "Exams",
    area: "academic",
    fields: [
      { key: "name", label: "Exam name", type: "text", core: true, required: true, maxLength: 100 },
      {
        key: "start_date",
        label: "Start date",
        type: "date",
        core: true,
        required: true,
        maxLength: 10,
      },
      {
        key: "end_date",
        label: "End date",
        type: "date",
        core: true,
        required: true,
        maxLength: 10,
      },
      {
        key: "weightage",
        label: "Weightage in the yearly result (%)",
        type: "number",
        core: false,
        maxLength: 6,
        min: 0,
        max: 100,
        decimals: 2,
      },
    ],
  },
  {
    // FIELDS §9 Subject with defaults (D-049).
    key: "subjects",
    label: "Subjects",
    area: "academic",
    fields: [
      {
        key: "name",
        label: "Subject name",
        type: "text",
        core: true,
        required: true,
        maxLength: 100,
      },
      {
        key: "code",
        label: "Subject code",
        type: "text",
        core: true,
        required: true,
        maxLength: 20,
      },
      {
        key: "subject_type",
        label: "Subject type",
        type: "select",
        core: false,
        maxLength: 12,
        options: SUBJECT_TYPES,
      },
      { key: "is_language", label: "Language subject", type: "boolean", core: false, maxLength: 5 },
      {
        key: "exam_type",
        label: "Exam type",
        type: "select",
        core: false,
        maxLength: 20,
        options: EXAM_TYPES,
      },
      marks("theory_full_marks", "Theory full marks"),
      marks("theory_pass_marks", "Theory pass marks"),
      marks("practical_full_marks", "Practical full marks"),
      marks("practical_pass_marks", "Practical pass marks"),
      // One credit-hour value per subject row (D-101); the old split fields are retired.
      creditHours("credit_hours", "Credit hours"),
    ],
  },
  {
    // FIELDS §10 Class subject; class, subject and teacher are set on the class screen.
    // Marks per component and the one credit-hour value are set in "Marks and credit
    // hours" (T3.1, class_subject_components), seeded from the subject defaults.
    key: "class_subjects",
    label: "Class subjects",
    area: "academic",
    fields: [
      {
        key: "periods_per_week",
        label: "Periods per week",
        type: "number",
        core: false,
        maxLength: 2,
        min: 0,
        max: 60,
        decimals: 0,
      },
      { key: "is_optional", label: "Optional subject", type: "boolean", core: false, maxLength: 5 },
    ],
  },
  {
    // FIELDS §1 School profile (T1.4, Field Sheet approved). Image fields hold the
    // storage path of an uploaded PNG/JPG (private bucket school-assets).
    key: "school_profile",
    label: "School profile",
    area: "admin",
    fields: [
      {
        key: "name",
        label: "School name",
        type: "text",
        core: true,
        required: true,
        maxLength: 200,
      },
      {
        key: "address",
        label: "Address",
        type: "text",
        core: true,
        required: true,
        maxLength: 300,
      },
      {
        key: "registration_no",
        label: "Registration / PAN number",
        type: "text",
        core: true,
        maxLength: 50,
      },
      { key: "logo_path", label: "Logo", type: "image", core: true, maxLength: 300 },
      { key: "phone", label: "Phone", type: "phone", core: false, maxLength: 20 },
      { key: "email", label: "Email", type: "email", core: false, maxLength: 200 },
      { key: "website", label: "Website", type: "url", core: false, maxLength: 200 },
      {
        key: "principal_name",
        label: "Principal's name",
        type: "text",
        core: false,
        maxLength: 200,
      },
      {
        key: "principal_designation",
        label: "Principal's designation",
        type: "text",
        core: false,
        maxLength: 100,
      },
      { key: "school_code", label: "School code", type: "text", core: false, maxLength: 30 },
      // Year established, 4 digits (T3.10); printed as "Estd." on marksheets and certificates.
      {
        key: "established_year",
        label: "Estd. (year established)",
        type: "text",
        core: false,
        maxLength: 4,
      },
      { key: "stamp_path", label: "Stamp image", type: "image", core: false, maxLength: 300 },
      {
        key: "signature_path",
        label: "Signature image",
        type: "image",
        core: false,
        maxLength: 300,
      },
    ],
  },
  {
    // FIELDS §5 Users and roles (T1.3). Roles, status and the forced change are not
    // text fields and are always shown. "Last login" is view-only in the list.
    key: "users",
    label: "Users",
    area: "admin",
    fields: [
      {
        key: "username",
        label: "Username",
        type: "text",
        core: true,
        required: true,
        maxLength: 50,
      },
      {
        key: "full_name",
        label: "Full name",
        type: "text",
        core: true,
        required: true,
        maxLength: 200,
      },
      // Required for an Owner only; checked by the account rules.
      { key: "email", label: "Email", type: "email", core: true, maxLength: 320 },
      { key: "phone", label: "Phone", type: "phone", core: false, maxLength: 20 },
    ],
  },
  {
    // FIELDS §28 (T2.1). Owner and Accountant configure (PRD §4), as for money masters.
    key: "attendance_types",
    label: "Attendance types",
    area: "money",
    fields: [
      { key: "code", label: "Code", type: "text", core: true, required: true, maxLength: 6 },
      { key: "name", label: "Name", type: "text", core: true, required: true, maxLength: 50 },
      {
        key: "applies_to",
        label: "Applies to",
        type: "select",
        core: true,
        required: true,
        maxLength: 10,
        options: [
          { value: "student", label: "Students" },
          { value: "employee", label: "Employees" },
          { value: "both", label: "Both" },
        ],
      },
      {
        key: "paid_fraction",
        label: "Paid fraction (0 to 1)",
        type: "number",
        core: true,
        required: true,
        maxLength: 4,
        min: 0,
        max: 1,
        decimals: 2,
      },
      { key: "is_leave", label: "Is leave", type: "boolean", core: true, maxLength: 5 },
      { key: "is_active", label: "Active", type: "boolean", core: true, maxLength: 5 },
      text("short_code", "Short code on registers", 3),
      {
        key: "display_order",
        label: "Order",
        type: "number",
        core: true,
        maxLength: 3,
        min: 0,
        max: 999,
        decimals: 0,
      },
    ],
  },
  {
    // FIELDS Entries §16 (T2.2). Status popup per D-054; the remark box is optional.
    key: "student_attendance",
    label: "Student attendance",
    area: "academic",
    fields: [
      { key: "type_id", label: "Status", type: "text", core: true, required: true, maxLength: 36 },
      text("remark", "Remark per student", 200),
    ],
  },
  {
    // FIELDS Entries §17 (T2.4).
    key: "employee_attendance",
    label: "Employee attendance",
    area: "people",
    fields: [
      { key: "type_id", label: "Status", type: "text", core: true, required: true, maxLength: 36 },
      text("remark", "Remark", 200),
    ],
  },
  {
    // FIELDS Masters §34 (T2.4, T5.1): events calendar; holidays feed attendance (FR-80).
    // O/M manage. The type and audience decide holidays and who sees an event, so they
    // are core; times (when not all day) and the note can be switched off.
    key: "calendar_events",
    label: "Holidays and events",
    area: "academic",
    fields: [
      { key: "title", label: "Title", type: "text", core: true, required: true, maxLength: 100 },
      {
        key: "event_type",
        label: "Type",
        type: "select",
        core: true,
        required: true,
        maxLength: 10,
        options: [
          { value: "holiday", label: "Holiday (school closed)" },
          { value: "exam", label: "Exam" },
          { value: "event", label: "Event" },
          { value: "meeting", label: "Meeting" },
          { value: "other", label: "Other" },
        ],
      },
      {
        key: "start_date",
        label: "Start date",
        type: "date",
        core: true,
        required: true,
        maxLength: 10,
      },
      { key: "end_date", label: "End date", type: "date", core: true, maxLength: 10 },
      { key: "all_day", label: "All day", type: "boolean", core: true, maxLength: 5 },
      { key: "start_time", label: "Start time (HH:MM)", type: "text", core: false, maxLength: 5 },
      { key: "end_time", label: "End time (HH:MM)", type: "text", core: false, maxLength: 5 },
      {
        key: "applies_to",
        label: "Audience",
        type: "select",
        core: true,
        required: true,
        maxLength: 10,
        options: [
          { value: "both", label: "All" },
          { value: "staff", label: "Staff" },
          { value: "students", label: "Students" },
        ],
      },
      { key: "note", label: "Note", type: "textarea", core: false, maxLength: 500 },
    ],
  },
  {
    // FIELDS Entries §18 (T2.6). Attachment waits (D-097); half day is optional.
    key: "leave_applications",
    label: "Leave applications",
    area: "people",
    fields: [
      {
        key: "reason",
        label: "Reason",
        type: "textarea",
        core: true,
        required: true,
        maxLength: 500,
      },
      { key: "half_day", label: "Half-day option", type: "boolean", core: false, maxLength: 5 },
    ],
  },
  {
    // FIELDS Entries §9 (T2.8): employee advance. Bank account is asked for bank payments.
    key: "employee_advances",
    label: "Employee advance",
    area: "money",
    fields: [
      {
        key: "amount_paisa",
        label: "Amount",
        type: "number",
        core: true,
        required: true,
        maxLength: 15,
      },
      text("reason", "Reason", 300),
    ],
  },
  {
    // FIELDS Entries §11 (T2.9): salary run. Overtime is a one-time earning (D-099).
    key: "salary_runs",
    label: "Salary run",
    area: "money",
    fields: [
      {
        key: "net_paisa",
        label: "Net pay",
        type: "number",
        core: true,
        required: true,
        maxLength: 15,
      },
      text("remarks", "Remarks per employee", 200),
    ],
  },
  {
    // Development demo for T0.8b (D-076): proves Configure end to end.
    key: "dev_demo_contact",
    label: "Demo contact",
    area: "people",
    devOnly: true,
    fields: [
      { key: "name", label: "Name", type: "text", core: true, required: true, maxLength: 100 },
      { key: "phone", label: "Phone", type: "phone", core: false, maxLength: 20 },
      { key: "email", label: "Email", type: "email", core: false, maxLength: 200 },
      { key: "note", label: "Note", type: "textarea", core: false, maxLength: 500 },
    ],
  },
];

export function screenDef(key: string): ScreenDef | undefined {
  return FORM_SCREENS.find((screen) => screen.key === key);
}

export function canConfigureScreen(screen: ScreenDef, roles: readonly Role[]): boolean {
  return CONFIGURE_ROLES[screen.area].some((role) => roles.includes(role));
}
