import { describe, expect, it } from "vitest";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { parseCsv, toCsv } from "@/lib/csv";
import { mergeFields, type ScreenConfig } from "@/modules/form-config/field-config";
import { autoMap, importTargets } from "../targets";
import { validateImport, type ImportContext } from "../validate";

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

const CLASS_ID = "6f1c2b9e-4b7a-4e3a-9a77-0d2b8f6a1c11";
const SECTION_ID = "7a2d3c0f-5c8b-4f4b-8b88-1e3c9a7b2d22";
const context = (existing: string[] = []): ImportContext => ({
  classes: new Map([["class 5", { id: CLASS_ID, sections: new Map([["a", SECTION_ID]]) }]]),
  provinces: new Map([["bagmati", 3]]),
  districts: new Map([["kathmandu", { id: 27, provinceId: 3 }]]),
  existingKeys: new Set(existing),
});

const FILE = [
  "Student number,Date of joining,Class,Section,Name,Gender,Blood group,Address district,Guardian name,Guardian phone,Opening balance (Rs.)",
  "STU-0101,2082-01-01,Class 5,A,Asha Gurung,Female,B+,Kathmandu,Hari Gurung,9801111111,1500",
  "STU-0102,2082-01-01,Class 9,A,Bad Class,Male,,,,,",
  "STU-0103,2082-13-01,Class 5,,Bad Date,Male,,,,,",
  "STU-0104,2082-01-01,Class 5,A,Bad Blood,Male,Z+,,,,",
  "STU-0105,2082-01-02,Class 5,A,Bikash Rai,male,,,,,",
].join("\n");

function run(text: string, existing: string[] = []) {
  const lines = parseCsv(text);
  const students = config("students");
  const targets = importTargets("students", students);
  return validateImport({
    kind: "students",
    rows: lines.slice(1),
    mapping: autoMap(lines[0] ?? [], targets),
    targets,
    dateFormat: "bs",
    config: students,
    guardianConfig: config("guardians"),
    context: context(existing),
  });
}

describe("csv", () => {
  it("reads quotes, commas and new lines inside quotes", () => {
    expect(parseCsv('a,"b, c","d ""e"""\r\n1,"two\nlines",3\n\n')).toEqual([
      ["a", "b, c", 'd "e"'],
      ["1", "two\nlines", "3"],
    ]);
  });
  it("writes safe cells", () => {
    expect(toCsv([["x,y", "=SUM(A1)", "-5"]])).toBe('"x,y",\'=SUM(A1),-5');
  });
});

describe("import validation (T1.9)", () => {
  it("reports exactly the three bad rows", () => {
    const result = run(FILE);
    expect([...new Set(result.errors.map((error) => error.row))]).toEqual([3, 4, 5]);
    expect(result.payloads.map((item) => item.row)).toEqual([2, 6]);
  });

  it("builds the student and guardian rows", () => {
    const first = run(FILE).payloads[0]?.payload;
    expect(first?.kind).toBe("students");
    if (first?.kind !== "students") return;
    expect(first.values).toMatchObject({
      student_no: "STU-0101",
      class_id: CLASS_ID,
      section_id: SECTION_ID,
      joined_on: "2025-04-14",
      gender: "female",
      blood_group: "B+",
      district_id: 27,
      province_id: 3,
      opening_balance_paisa: 150000,
    });
    expect(first.guardians[0]).toMatchObject({ full_name: "Hari Gurung", is_primary: true });
  });

  it("skips numbers already in the system (re-import makes no duplicates)", () => {
    const clean = FILE.split("\n")
      .filter((_, index) => index === 0 || index === 1 || index === 5)
      .join("\n");
    const result = run(clean, ["stu-0101", "stu-0105"]);
    expect(result.errors).toEqual([]);
    expect(result.payloads).toEqual([]);
    expect(result.skipped).toEqual([2, 3]);
  });

  it("refuses a number repeated inside the file", () => {
    const result = run(
      `${FILE.split("\n")[0]}\nSTU-1,2082-01-01,Class 5,,A,,,,,,\nstu-1,2082-01-01,Class 5,,B,,,,,,`,
    );
    expect(result.errors.map((error) => error.row)).toEqual([3]);
  });

  it("asks for the required columns before reading rows", () => {
    const result = run("Name\nAsha");
    expect(result.errors.some((error) => error.column === "Student number")).toBe(true);
    expect(result.payloads).toEqual([]);
  });

  it("leaves switched-off fields out of the template", () => {
    const labels = importTargets(
      "students",
      config("students", [{ key: "nationality", enabled: false, required: false }]),
    ).map((target) => target.label);
    expect(labels).not.toContain("Nationality");
    expect(labels).toContain("Class");
    expect(labels).not.toContain("Photo");
  });

  it("hides PAN and bank from a Manager's employee import", () => {
    const labels = importTargets("employees", config("employees"), [
      "pan_or_citizenship_no",
      "bank_name",
    ]).map((target) => target.key);
    expect(labels).not.toContain("pan_or_citizenship_no");
    expect(labels).toContain("code");
  });
});
