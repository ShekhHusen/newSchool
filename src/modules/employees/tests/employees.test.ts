import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { canOpenPath } from "@/config/modules";
import { buildRecordSchema, mergeFields } from "@/modules/form-config/field-config";
import {
  PRIVATE_EMPLOYEE_FIELDS,
  deactivateSchema,
  linkLoginSchema,
  statusChangeSchema,
} from "../schemas";

const screen = screenDef("employees") as ScreenDef;
const fields = mergeFields(screen, []);

describe("employee fields (FIELDS §18, Field Sheet T1.7)", () => {
  it("has the approved core fields, locked on", () => {
    expect(screen.fields.filter((field) => field.core).map((field) => field.key)).toEqual([
      "code",
      "full_name",
      "employment_type",
      "designation",
      "phone",
      "joined_on",
    ]);
    expect(screen.area).toBe("people");
  });

  it("has every approved optional field for Configure", () => {
    expect(screen.fields.filter((field) => !field.core).map((field) => field.key)).toEqual([
      "photo_path",
      "date_of_birth",
      "gender",
      "email",
      "qualification",
      "pan_or_citizenship_no",
      "bank_name",
      "bank_account_no",
      "bank_account_name",
      "ssf_pf_no",
      "emergency_contact_name",
      "emergency_contact_phone",
      "emergency_contact_relation",
      "address",
    ]);
  });
});

describe("employee validator", () => {
  const create = buildRecordSchema(fields, { partial: false });
  const good = {
    code: "EMP-0001",
    full_name: "Ram Thapa",
    employment_type: "daily_wage",
    designation: "Driver",
    phone: "9800000001",
    joined_on: "2026-04-14",
  };

  it("accepts a complete new employee", () => {
    expect(create.safeParse(good).success).toBe(true);
  });

  it("checks employment type, dates and required fields", () => {
    const result = create.safeParse({
      ...good,
      employment_type: "volunteer",
      joined_on: "2026-02-30",
      date_of_birth: "14/04/2000",
      full_name: "",
    });
    expect(result.error?.issues.map((issue) => issue.path[0])).toEqual(
      expect.arrayContaining(["employment_type", "joined_on", "date_of_birth", "full_name"]),
    );
  });

  it("refuses a field the school switched off, keeps the data on edit", () => {
    const hidden = mergeFields(screen, [
      { key: "bank_account_no", enabled: false, required: false },
    ]);
    const edit = buildRecordSchema(hidden, { partial: true });
    expect(edit.safeParse({ bank_account_no: "123" }).error?.issues[0]?.message).toBe(
      "Salary bank account no. is switched off for this school.",
    );
    expect(edit.parse({ designation: "Senior Driver" })).toEqual({ designation: "Senior Driver" });
  });
});

describe("private employee fields (D-081)", () => {
  it("the app hides the same five fields the database protects", () => {
    const sql = readFileSync(
      "supabase/migrations/20261126090000_employee_private_fields.sql",
      "utf8",
    );
    const keys = /employee_private_keys\(\)[\s\S]*?array\[([^\]]+)\]/.exec(sql)?.[1] ?? "";
    expect(keys.match(/'([a-z_]+)'/g)?.map((key) => key.slice(1, -1))).toEqual([
      ...PRIVATE_EMPLOYEE_FIELDS,
    ]);
    for (const key of PRIVATE_EMPLOYEE_FIELDS) {
      expect(screen.fields.some((field) => field.key === key && !field.core)).toBe(true);
    }
  });
});

describe("status and login rules", () => {
  it("deactivation needs a reason and a date; reactivation only a date", () => {
    expect(deactivateSchema.safeParse({ reason: "  ", date: "2026-11-25" }).success).toBe(false);
    expect(deactivateSchema.safeParse({ reason: "Resigned", date: "" }).success).toBe(false);
    expect(deactivateSchema.parse({ reason: " Resigned ", date: "2026-11-25" })).toEqual({
      reason: "Resigned",
      date: "2026-11-25",
    });
    expect(statusChangeSchema.parse({ date: "2026-11-26" })).toEqual({
      reason: "",
      date: "2026-11-26",
    });
  });

  it("link takes a user id or null to unlink", () => {
    expect(linkLoginSchema.safeParse({ userId: null }).success).toBe(true);
    expect(linkLoginSchema.safeParse({ userId: "nope" }).success).toBe(false);
  });

  it("a Teacher cannot open the employee list or the inactive list", () => {
    expect(canOpenPath("/people/employees", ["teacher"])).toBe(false);
    expect(canOpenPath("/people/inactive", ["teacher"])).toBe(false);
    expect(canOpenPath("/people/employees", ["accountant"])).toBe(true);
  });
});
