import { describe, expect, it } from "vitest";
import { bodyFrom, formValuesFrom } from "@/components/form-config/form-values";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { canOpenPath } from "@/config/modules";
import { buildRecordSchema, mergeFields } from "@/modules/form-config/field-config";
import { classSubjectLinkSchema, lookupQuerySchema, sectionSchema } from "../schemas";

const subjects = mergeFields(screenDef("subjects") as ScreenDef, []);
const employees = mergeFields(screenDef("employees") as ScreenDef, []);

describe("subject fields (FIELDS §9, D-049)", () => {
  const create = buildRecordSchema(subjects, { partial: false });

  it("accepts marks with two decimals and credit hours, from numbers or form text", () => {
    expect(
      create.parse({
        name: "Science",
        code: "SCI",
        exam_type: "theory_practical",
        theory_full_marks: "75",
        theory_pass_marks: 26.25,
        credit_hours: "3.75",
        is_language: false,
      }),
    ).toEqual({
      name: "Science",
      code: "SCI",
      exam_type: "theory_practical",
      theory_full_marks: 75,
      theory_pass_marks: 26.25,
      credit_hours: 3.75,
      is_language: false,
    });
  });

  it("refuses marks out of range, too many decimals, words and an unknown exam type", () => {
    const result = create.safeParse({
      name: "X",
      code: "X",
      theory_full_marks: 1001,
      theory_pass_marks: "12.345",
      practical_full_marks: "abc",
      exam_type: "oral",
    });
    expect(result.error?.issues.map((issue) => issue.path[0])).toEqual(
      expect.arrayContaining([
        "theory_full_marks",
        "theory_pass_marks",
        "practical_full_marks",
        "exam_type",
      ]),
    );
  });

  it("treats an empty number as no value", () => {
    expect(create.parse({ name: "Nepali", code: "NEP", theory_full_marks: "" })).toEqual({
      name: "Nepali",
      code: "NEP",
      theory_full_marks: null,
    });
  });
});

describe("address field (T1.6)", () => {
  it("sends five columns and checks ward and sizes", () => {
    const edit = buildRecordSchema(employees, { partial: true });
    expect(
      edit.parse({
        province_id: "3",
        district_id: "27",
        municipality_id: "12",
        ward_no: "4",
        tole: " Baneshwor ",
      }),
    ).toEqual({
      province_id: 3,
      district_id: 27,
      municipality_id: 12,
      ward_no: 4,
      tole: "Baneshwor",
    });
    expect(edit.safeParse({ ward_no: 36 }).success).toBe(false);
    expect(edit.safeParse({ province_id: 8 }).success).toBe(false);
  });

  it("a required address needs province, district and municipality", () => {
    const required = mergeFields(screenDef("employees") as ScreenDef, [
      { key: "address", enabled: true, required: true },
    ]);
    const result = buildRecordSchema(required, { partial: false }).safeParse({
      code: "E1",
      full_name: "A",
      employment_type: "contract",
      designation: "Driver",
      joined_on: "2026-01-01",
      province_id: "3",
    });
    expect(result.error?.issues.map((issue) => issue.path[0])).toEqual([
      "district_id",
      "municipality_id",
    ]);
  });

  it("a hidden address refuses every part and keeps the data", () => {
    const hidden = mergeFields(screenDef("employees") as ScreenDef, [
      { key: "address", enabled: false, required: false },
    ]);
    const edit = buildRecordSchema(hidden, { partial: true });
    expect(edit.safeParse({ tole: "x" }).error?.issues[0]?.message).toBe(
      "Address is switched off for this school.",
    );
    expect(edit.parse({ designation: "Head Driver" })).toEqual({ designation: "Head Driver" });
  });
});

describe("form helpers", () => {
  it("reads address parts and booleans into form text and back into a body", () => {
    const values = formValuesFrom(employees, {
      province_id: 3,
      district_id: 27,
      tole: null,
      full_name: "Ram",
    });
    expect(values).toMatchObject({
      province_id: "3",
      district_id: "27",
      tole: "",
      full_name: "Ram",
    });
    const edited = { ...values, tole: "Baneshwor" };
    expect(bodyFrom(employees, edited, values)).toEqual({ tole: "Baneshwor" });
    expect(bodyFrom(subjects, { is_language: "true", name: "Nepali" }, null)).toMatchObject({
      is_language: true,
      name: "Nepali",
    });
  });
});

describe("structure rules", () => {
  it("sections and class subjects need valid references", () => {
    expect(sectionSchema.safeParse({ class_id: "nope", name: "A" }).success).toBe(false);
    expect(
      classSubjectLinkSchema.parse({
        class_id: "5d3e9b8a-1c2d-4e5f-8a9b-0c1d2e3f4a5b",
        subject_id: "6d3e9b8a-1c2d-4e5f-8a9b-0c1d2e3f4a5b",
      }).teacher_employee_id,
    ).toBeNull();
  });

  it("lookups: districts and municipalities take a parent", () => {
    expect(lookupQuerySchema.parse({ kind: "districts", parent: "3" })).toEqual({
      kind: "districts",
      parent: 3,
    });
    expect(lookupQuerySchema.safeParse({ kind: "villages" }).success).toBe(false);
  });

  it("everyone opens Classes and Subjects (A/T read only)", () => {
    for (const role of ["owner", "manager", "accountant", "teacher"] as const) {
      expect(canOpenPath("/academics/classes", [role])).toBe(true);
      expect(canOpenPath("/academics/subjects", [role])).toBe(true);
    }
  });
});
