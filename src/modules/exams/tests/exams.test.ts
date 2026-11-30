import { describe, expect, it } from "vitest";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { canOpenPath } from "@/config/modules";
import { buildRecordSchema, mergeFields } from "@/modules/form-config/field-config";
import {
  DEFAULT_SYMBOL_PATTERN,
  formatSymbolNo,
  symbolPatternSchema,
} from "@/modules/grading/symbol";
import { examCreateExtraSchema, examKindLabel, examSubjectSaveSchema } from "../schemas";


describe("symbol number pattern (GRADING §6, D-107)", () => {
  const sample = { yearBs: 2083, month: 8, day: 5, classCode: "05", roll: 7, serial: 12 };

  it("default is year + month + day + class code + roll", () => {
    expect(symbolPatternSchema.parse(DEFAULT_SYMBOL_PATTERN)).toEqual(DEFAULT_SYMBOL_PATTERN);
    expect(formatSymbolNo(DEFAULT_SYMBOL_PATTERN, sample)).toBe("0830805" + "05" + "007");
  });

  it("fixed text and serial", () => {
    expect(
      formatSymbolNo(
        [{ type: "text", value: "S-" }, { type: "year" }, { type: "serial", digits: 4 }],
        sample,
      ),
    ).toBe("S-0830012");
  });

  it("needs roll or serial; refuses bad tokens", () => {
    expect(symbolPatternSchema.safeParse([{ type: "year" }]).success).toBe(false);
    expect(symbolPatternSchema.safeParse([{ type: "roll", digits: 7 }]).success).toBe(false);
    expect(
      symbolPatternSchema.safeParse([
        { type: "roll", digits: 2 },
        { type: "text", value: "a b" },
      ]).success,
    ).toBe(false);
    expect(symbolPatternSchema.safeParse([{ type: "roll", digits: 2, extra: 1 }]).success).toBe(
      false,
    );
    expect(symbolPatternSchema.safeParse([]).success).toBe(false);
  });
});

describe("exam bodies", () => {
  const ids = {
    academic_year_id: "6f1f6c3e-0000-4000-8000-000000000001",
    class_id: "6f1f6c3e-0000-4000-8000-000000000002",
  };

  it("a terminal needs its number 1-4; other kinds drop it", () => {
    expect(examCreateExtraSchema.safeParse({ ...ids, kind: "terminal" }).success).toBe(false);
    expect(
      examCreateExtraSchema.safeParse({ ...ids, kind: "terminal", terminal_no: 5 }).success,
    ).toBe(false);
    expect(
      examCreateExtraSchema.parse({ ...ids, kind: "terminal", terminal_no: 2 }).terminal_no,
    ).toBe(2);
    expect(examCreateExtraSchema.parse({ ...ids, kind: "final", terminal_no: 2 }).terminal_no).toBe(
      null,
    );
    expect(examCreateExtraSchema.safeParse({ ...ids, kind: "mock" }).success).toBe(false);
  });

  it("Configure fields: name and dates required, weightage 0-100 with 2 decimals", () => {
    const fields = mergeFields(screenDef("exams") as ScreenDef, []);
    const create = buildRecordSchema(fields, { partial: false });
    expect(
      create.parse({
        name: "Second Terminal",
        start_date: "2026-12-01",
        end_date: "2026-12-07",
        weightage: "25",
      }),
    ).toEqual({
      name: "Second Terminal",
      start_date: "2026-12-01",
      end_date: "2026-12-07",
      weightage: 25,
    });
    expect(create.safeParse({ name: "X", start_date: "", end_date: "2026-12-07" }).success).toBe(
      false,
    );
    expect(
      create.safeParse({
        name: "X",
        start_date: "2026-12-01",
        end_date: "2026-12-07",
        weightage: 100.5,
      }).success,
    ).toBe(false);
    const hidden = mergeFields(screenDef("exams") as ScreenDef, [
      { key: "weightage", enabled: false, required: false },
    ]);
    expect(buildRecordSchema(hidden, { partial: true }).safeParse({ weightage: 10 }).success).toBe(
      false,
    );
  });

  it("Marks Setup body: paper date, credit hours, components", () => {
    expect(
      examSubjectSaveSchema.parse({
        credit_hours: 4,
        components: [{ component: "theory", full_marks: 75, pass_marks: 30 }],
      }).paper_date,
    ).toBeNull();
    expect(
      examSubjectSaveSchema.safeParse({
        credit_hours: 4,
        paper_date: "2026-13-01x",
        components: [{ component: "theory", full_marks: 75, pass_marks: 30 }],
      }).success,
    ).toBe(false);
  });

  it("labels", () => {
    expect(examKindLabel("terminal", 2)).toBe("Terminal 2");
    expect(examKindLabel("class_test", null)).toBe("Class test");
  });
});

describe("pages are Owner and Manager only", () => {
  it("Teacher and Accountant cannot open exams, Marks Setup or Settings > Academics", () => {
    for (const path of ["/academics/exams", "/academics/exams/abc", "/admin/settings/academics"]) {
      expect(canOpenPath(path, ["teacher"]), path).toBe(false);
      expect(canOpenPath(path, ["accountant"]), path).toBe(false);
      expect(canOpenPath(path, ["owner"]), path).toBe(true);
      expect(canOpenPath(path, ["manager"]), path).toBe(true);
    }
  });
});
