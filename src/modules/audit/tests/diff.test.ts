import { describe, expect, it } from "vitest";
import { auditChanges, humanize } from "../diff";

describe("auditChanges", () => {
  it("lists only the changed fields of an update", () => {
    expect(auditChanges({ value: 5, name: "A" }, { value: 7, name: "A" })).toEqual([
      { field: "value", before: "5", after: "7" },
    ]);
  });

  it("shows every value of a create and a removal", () => {
    expect(auditChanges(null, { roles: ["owner"], email: null })).toEqual([
      { field: "roles", before: "—", after: '["owner"]' },
    ]);
    expect(auditChanges({ locked_until: "2026-11-25T10:15:00" }, { locked_until: null })).toEqual([
      { field: "locked_until", before: "2026-11-25T10:15:00", after: "—" },
    ]);
  });

  it("handles entries without values", () => {
    expect(auditChanges(null, null)).toEqual([]);
  });

  it("humanizes keys", () => {
    expect(humanize("school_settings")).toBe("School settings");
    expect(humanize("reset_password")).toBe("Reset password");
  });
});
