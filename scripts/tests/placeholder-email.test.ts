import { describe, expect, it } from "vitest";
import { placeholderEmail as fromApp } from "@/modules/auth/identifier";
import { placeholderEmail as fromScript } from "../placeholder-email.mjs";

describe("check script uses the app's placeholder format (D-074)", () => {
  it.each(["zz-check-a1b2c3", "ram.thapa", "hari_kc"])("%s", (username) => {
    const school = "d0000000-0000-4000-8000-000000000001";
    expect(fromScript(username, school)).toBe(fromApp(username, school));
  });
});
