import { describe, expect, it } from "vitest";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import {
  mergeFields,
  type FieldOverride,
  type ScreenConfig,
} from "@/modules/form-config/field-config";
import { parseStudentBody } from "@/modules/students/server/body";
import { assignSchema, seatsNote, stopToDatabase, stopToForm } from "../schemas";
import { parseStudentTransport } from "../server/student-body";

const students = screenDef("students") as ScreenDef;
const guardians = screenDef("guardians") as ScreenDef;
const stop = "6f9b1c2e-1d3a-4b5c-8d7e-9f0a1b2c3d4e";
const buildScreenConfig = (screen: ScreenDef, overrides: FieldOverride[]): ScreenConfig => ({
  screen: screen.key,
  label: screen.label,
  canConfigure: false,
  fields: mergeFields(screen, overrides),
});

describe("transport assignment body (D-050, D-123)", () => {
  it("needs a stop and a BS fee start month", () => {
    expect(
      assignSchema.safeParse({ stopId: stop, startBsYear: 2083, startBsMonth: 8 }).success,
    ).toBe(true);
    expect(
      assignSchema.safeParse({ stopId: stop, startBsYear: 2083, startBsMonth: 13 }).success,
    ).toBe(false);
    expect(
      assignSchema.safeParse({ stopId: "x", startBsYear: 2083, startBsMonth: 1 }).success,
    ).toBe(false);
  });

  it("reads transport from the student body only while the switch is on", () => {
    const on = buildScreenConfig(students, []);
    const off = buildScreenConfig(students, [
      { key: "transport", enabled: false, required: false },
    ]);
    const body = { transport: { stopId: stop, startBsYear: 2083, startBsMonth: 8 } };
    const read = parseStudentTransport(body, on);
    expect(read.ok && read.change).toEqual(body.transport);
    const ignored = parseStudentTransport(body, off);
    expect(ignored.ok && ignored.change).toBeUndefined();
    const ended = parseStudentTransport({ transport: null }, on);
    expect(ended.ok && ended.change).toBeNull();
    const bad = parseStudentTransport({ transport: { stopId: stop } }, on);
    expect(bad.ok).toBe(false);
    if (!bad.ok) expect(bad.error.issues[0]?.path[0]).toBe("transport");
  });

  it("never sends transport to the student columns", () => {
    const config = buildScreenConfig(students, []);
    const parsed = parseStudentBody(
      { transport: { stopId: stop, startBsYear: 2083, startBsMonth: 8 }, full_name: "Bus One" },
      config,
      buildScreenConfig(guardians, []),
      { partial: true },
    );
    expect(parsed.ok).toBe(true);
    if (parsed.ok) expect("transport" in parsed.values).toBe(false);
  });
});

describe("stops and seats", () => {
  it("turns the rupee fee into paisa and back", () => {
    expect(stopToDatabase({ name: "Lakeside", fee: 1500.5 })).toEqual({
      name: "Lakeside",
      fee_paisa: 150050,
    });
    expect(stopToForm({ name: "Lakeside", fee_paisa: 150050 }).fee).toBe("1500.50");
  });

  it("warns when a route is full or over its seats", () => {
    expect(seatsNote(10, null)).toEqual({ text: "10 students", warn: false });
    expect(seatsNote(28, 30)).toEqual({ text: "28 of 30 seats", warn: false });
    expect(seatsNote(30, 30)).toEqual({ text: "30 of 30 seats · full", warn: true });
    expect(seatsNote(32, 30)).toEqual({ text: "32 of 30 seats · over by 2", warn: true });
  });
});
