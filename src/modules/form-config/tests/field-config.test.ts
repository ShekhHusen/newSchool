import { describe, expect, it } from "vitest";
import {
  CONFIGURE_ROLES,
  FORM_SCREENS,
  canConfigureScreen,
  screenDef,
  type ScreenDef,
} from "@/config/form-fields";
import {
  buildRecordSchema,
  buildSettingsSchema,
  mergeFields,
  visibleValues,
} from "../field-config";

const demo = screenDef("dev_demo_contact") as ScreenDef;
const off = (key: string) => ({ key, enabled: false, required: false });
const required = (key: string) => ({ key, enabled: true, required: true });

describe("field registry (D-045)", () => {
  it("has unique screen keys and unique field keys per screen", () => {
    const screens = FORM_SCREENS.map((screen) => screen.key);
    expect(new Set(screens).size).toBe(screens.length);
    for (const screen of FORM_SCREENS) {
      const keys = screen.fields.map((field) => field.key);
      expect(new Set(keys).size, screen.key).toBe(keys.length);
      for (const key of [screen.key, ...keys]) expect(key).toMatch(/^[a-z][a-z0-9_]*$/);
      // class_subjects: its core (class, subject, teacher) is chosen on the class screen.
      if (screen.key === "class_subjects") continue;
      expect(
        screen.fields.some((field) => field.core),
        `${screen.key} needs a core field`,
      ).toBe(true);
    }
  });

  it("lets Owner configure all, Manager people and academic, Accountant money (D-045)", () => {
    expect(CONFIGURE_ROLES).toEqual({
      people: ["owner", "manager"],
      academic: ["owner", "manager"],
      money: ["owner", "accountant"],
      admin: ["owner"],
    });
    const money = { ...demo, area: "money" as const };
    expect(canConfigureScreen(demo, ["manager"])).toBe(true);
    expect(canConfigureScreen(demo, ["accountant"])).toBe(false);
    expect(canConfigureScreen(money, ["accountant"])).toBe(true);
    expect(canConfigureScreen(money, ["manager"])).toBe(false);
    expect(canConfigureScreen(money, ["teacher"])).toBe(false);
    expect(canConfigureScreen(demo, ["teacher", "owner"])).toBe(true);
  });
});

describe("mergeFields", () => {
  it("shows optional fields by default and keeps core locked on", () => {
    const fields = mergeFields(demo, [off("name"), off("phone")]);
    expect(fields.map((field) => [field.key, field.enabled, field.required])).toEqual([
      ["name", true, true],
      ["phone", false, false],
      ["email", true, false],
      ["note", true, false],
    ]);
  });

  it("ignores overrides for fields the registry no longer has", () => {
    expect(mergeFields(demo, [off("fax")])).toHaveLength(4);
  });
});

describe("buildRecordSchema (server validator from the same list)", () => {
  it("accepts visible fields and turns empty text into null", () => {
    const schema = buildRecordSchema(mergeFields(demo, []), { partial: false });
    expect(schema.parse({ name: " Ram ", phone: "", email: "ram@demo.school" })).toEqual({
      name: "Ram",
      phone: null,
      email: "ram@demo.school",
    });
  });

  it("refuses a switched-off field and unknown fields", () => {
    const schema = buildRecordSchema(mergeFields(demo, [off("phone")]), { partial: false });
    const result = schema.safeParse({ name: "Ram", phone: "9800000000", fax: "1" });
    expect(result.success).toBe(false);
    const issues = result.error!.issues.map((issue) => [issue.path.join("."), issue.message]);
    expect(issues).toContainEqual(["phone", "Phone is switched off for this school."]);
    expect(issues).toContainEqual(["fax", "Unknown field."]);
  });

  it("enforces core and school-required fields", () => {
    const schema = buildRecordSchema(mergeFields(demo, [required("email")]), { partial: false });
    const result = schema.safeParse({ name: "", email: "" });
    expect(result.error!.issues.map((issue) => issue.message)).toEqual(
      expect.arrayContaining(["Name is required.", "Email is required."]),
    );
  });

  it("checks email, phone and length", () => {
    const schema = buildRecordSchema(mergeFields(demo, []), { partial: false });
    const result = schema.safeParse({ name: "x".repeat(101), email: "nope", phone: "abc" });
    expect(result.error!.issues.map((issue) => issue.path[0])).toEqual(
      expect.arrayContaining(["name", "email", "phone"]),
    );
  });

  it("on edit leaves missing fields out, so hidden data is never overwritten", () => {
    const schema = buildRecordSchema(mergeFields(demo, [off("phone")]), { partial: true });
    expect(schema.parse({ note: "new note" })).toEqual({ note: "new note" });
  });
});

describe("visibleValues (list and read)", () => {
  it("drops hidden fields from a stored record", () => {
    const record = { id: "1", name: "Ram", phone: "980", email: null, note: "x", created_at: "t" };
    expect(visibleValues(record, mergeFields(demo, [off("phone"), off("note")]))).toEqual({
      id: "1",
      name: "Ram",
      email: null,
    });
  });
});

describe("buildSettingsSchema (PUT body)", () => {
  const schema = buildSettingsSchema(demo);

  it("accepts optional fields and drops required on a hidden field", () => {
    expect(schema.parse({ fields: [{ key: "phone", enabled: false, required: true }] })).toEqual({
      fields: [{ key: "phone", enabled: false, required: false }],
    });
  });

  it("refuses core fields, unknown fields and duplicates", () => {
    for (const fields of [
      [{ key: "name", enabled: false, required: false }],
      [{ key: "fax", enabled: true, required: false }],
      [
        { key: "phone", enabled: true, required: false },
        { key: "phone", enabled: false, required: false },
      ],
      [],
    ]) {
      expect(schema.safeParse({ fields }).success).toBe(false);
    }
  });
});
