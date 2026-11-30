import { describe, expect, it } from "vitest";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import {
  buildRecordSchema,
  mergeFields,
  type ScreenConfig,
} from "@/modules/form-config/field-config";
import { PRIVATE_STUDENT_FIELDS, paisaToRupees, rupeesToPaisa } from "../schemas";
import { parseStudentBody } from "../server/body";

const config = (
  key: string,
  overrides: { key: string; enabled: boolean; required: boolean }[] = [],
) =>
  ({
    screen: key,
    label: key,
    canConfigure: true,
    fields: mergeFields(screenDef(key) as ScreenDef, overrides),
  }) satisfies ScreenConfig;

const CLASS = "6f1c2b9e-4b7a-4e3a-9a77-0d2b8f6a1c11";
const base = {
  student_no: "STU-0001",
  joined_on: "2025-04-14",
  class_id: CLASS,
  full_name: "Asha Gurung",
};

describe("student registry (FIELDS §15, §16)", () => {
  it("keeps the identity fields core and the restricted fields present", () => {
    const fields = screenDef("students")?.fields ?? [];
    for (const key of [
      "student_no",
      "joined_on",
      "class_id",
      "full_name",
      "birth_certificate_no",
    ]) {
      expect(fields.find((field) => field.key === key)?.core).toBe(true);
    }
    for (const key of PRIVATE_STUDENT_FIELDS) {
      expect(fields.some((field) => field.key === key)).toBe(true);
    }
    expect(fields.find((field) => field.key === "medical_notes")?.core).toBe(false);
  });
});

describe("parseStudentBody", () => {
  it("turns the opening balance in rupees into paisa", () => {
    const parsed = parseStudentBody(
      { ...base, opening_balance: "2500.50" },
      config("students"),
      config("guardians"),
      {
        partial: false,
      },
    );
    expect(parsed.ok && parsed.values.opening_balance_paisa).toBe(250050);
    expect(parsed.ok && "opening_balance" in parsed.values).toBe(false);
  });

  it("ignores a roll number: it is set on Roll Numbers only (T3.3)", () => {
    const created = parseStudentBody(
      { ...base, roll_no: 7 },
      config("students"),
      config("guardians"),
      {
        partial: false,
      },
    );
    expect(created.ok && "roll_no" in created.values).toBe(false);
    const edited = parseStudentBody({ roll_no: 3 }, config("students"), config("guardians"), {
      partial: true,
    });
    expect(edited.ok && "roll_no" in edited.values).toBe(false);
  });

  it("accepts a negative opening balance (advance)", () => {
    const parsed = parseStudentBody(
      { ...base, opening_balance: -100 },
      config("students"),
      config("guardians"),
      {
        partial: false,
      },
    );
    expect(parsed.ok && parsed.values.opening_balance_paisa).toBe(-10000);
  });

  it("refuses a class that is not an id", () => {
    const parsed = parseStudentBody(
      { ...base, class_id: "Class 5" },
      config("students"),
      config("guardians"),
      {
        partial: false,
      },
    );
    expect(parsed.ok).toBe(false);
  });

  it("validates each guardian and reports its row", () => {
    const parsed = parseStudentBody(
      {
        ...base,
        guardians: [
          { relation: "father", full_name: "Hari" },
          { relation: "uncle", full_name: "" },
        ],
      },
      config("students"),
      config("guardians"),
      { partial: false },
    );
    expect(parsed.ok).toBe(false);
    if (!parsed.ok) {
      expect(
        parsed.error.issues.some((issue) => issue.path.join(".").startsWith("guardians.1")),
      ).toBe(true);
    }
  });

  it("keeps a guardian id and refuses a hidden optional guardian field", () => {
    const id = "0b9c7a1e-5d4f-4c3b-8a2e-1f0e9d8c7b6a";
    const ok = parseStudentBody(
      { ...base, guardians: [{ id, relation: "mother", full_name: "Sita", is_primary: true }] },
      config("students"),
      config("guardians"),
      { partial: false },
    );
    expect(ok.ok && ok.guardians?.[0]?.id).toBe(id);
    const hidden = parseStudentBody(
      { ...base, guardians: [{ relation: "mother", full_name: "Sita", occupation: "Nurse" }] },
      config("students"),
      config("guardians", [{ key: "occupation", enabled: false, required: false }]),
      { partial: false },
    );
    expect(hidden.ok).toBe(false);
  });

  it("leaves guardians unchanged when the edit does not send them", () => {
    const parsed = parseStudentBody(
      { full_name: "New Name" },
      config("students"),
      config("guardians"),
      {
        partial: true,
      },
    );
    expect(parsed.ok && parsed.guardians).toBeNull();
  });

  it("refuses a switched-off medical notes field", () => {
    const parsed = parseStudentBody(
      { ...base, medical_notes: "x" },
      config("students", [{ key: "medical_notes", enabled: false, required: false }]),
      config("guardians"),
      { partial: false },
    );
    expect(parsed.ok).toBe(false);
  });
});

describe("checklist field", () => {
  const fields = config("students").fields;
  const schema = buildRecordSchema(fields, { partial: true });
  it("accepts listed documents and refuses others", () => {
    expect(schema.safeParse({ documents_received: "birth_certificate,photos" }).success).toBe(true);
    expect(schema.safeParse({ documents_received: "passport" }).success).toBe(false);
  });
});

describe("rupees and paisa", () => {
  it("round-trips without drift", () => {
    expect(rupeesToPaisa(0.1 + 0.2)).toBe(30);
    expect(rupeesToPaisa(1234.56)).toBe(123456);
    expect(paisaToRupees(250050)).toBe("2500.50");
    expect(paisaToRupees(-5)).toBe("-0.05");
  });
});
