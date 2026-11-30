import { describe, expect, it } from "vitest";
import { passwordProblems } from "../password-policy";

describe("password policy (SECURITY §2)", () => {
  it("accepts a long, uncommon password", () => {
    expect(passwordProblems("blue-river-candle-42", { username: "teacher" })).toEqual([]);
  });

  it("needs at least 10 characters", () => {
    expect(passwordProblems("Short1!")).toContain("Use at least 10 characters.");
    expect(passwordProblems("abcdefgh1!")).toEqual([]);
  });

  it.each(["password123", "PASSWORD123", "1234567890", "qwertyuiop", "nepal@1234", "aaaaaaaaaaaa"])(
    "refuses the common password %s",
    (password) => {
      expect(passwordProblems(password)).toContain("This password is too common. Choose another.");
    },
  );

  it("refuses the username or the email name inside the password", () => {
    expect(passwordProblems("myteacher2083!", { username: "teacher" })).toContain(
      "Do not use your username or email in the password.",
    );
    expect(passwordProblems("hariprasad-2083", { email: "hariprasad@demo.school" })).toContain(
      "Do not use your username or email in the password.",
    );
  });

  it("refuses more than 72 bytes and leading or trailing spaces", () => {
    expect(passwordProblems("x".repeat(73))).toContain("Use at most 72 characters.");
    expect(passwordProblems(" blue-river-candle ")).toContain("Do not start or end with a space.");
  });
});
