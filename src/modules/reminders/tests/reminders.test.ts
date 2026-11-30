import { describe, expect, it } from "vitest";
import {
  logBodySchema,
  outstandingQuerySchema,
  renderReminder,
  templateBodySchema,
  whatsappLink,
  whatsappNumber,
} from "../schemas";

const school = { name: "Demo School", phone: "061-000111" };
const template =
  "{school}: {student} owes {amount}, due {due_date}. Call {contact}. Again: {student}.";

describe("reminder text (D-124)", () => {
  it("fills every placeholder from one student's own row", () => {
    const text = renderReminder(template, school, {
      full_name: "Asha Gurung",
      due_paisa: 750000,
      due_date: "2026-11-25",
    });
    expect(text).toBe(
      "Demo School: Asha Gurung owes Rs. 7,500.00, due 9 Mangsir 2083. Call 061-000111. Again: Asha Gurung.",
    );
  });

  it("never carries another student's data", () => {
    const rows = [
      { full_name: "Asha Gurung", due_paisa: 750000, due_date: null },
      { full_name: "Bikash Rai", due_paisa: 200000, due_date: null },
    ];
    const [first, second] = rows.map((row) => renderReminder(template, school, row));
    expect(first).not.toContain("Bikash");
    expect(first).not.toContain("2,000");
    expect(second).not.toContain("Asha");
    expect(second).not.toContain("7,500");
  });

  it("uses plain words when the school has no phone and the due has no date", () => {
    const text = renderReminder(
      template,
      { name: "S", phone: "  " },
      {
        full_name: "A",
        due_paisa: 100,
        due_date: null,
      },
    );
    expect(text).toContain("Call the school office");
    expect(text).toContain("due the due date");
  });
});

describe("WhatsApp link", () => {
  it("turns Nepal mobile numbers into 977 numbers", () => {
    expect(whatsappNumber("9801111001")).toBe("9779801111001");
    expect(whatsappNumber("+977 980-111-1001")).toBe("9779801111001");
    expect(whatsappNumber("00977 9801111001")).toBe("9779801111001");
  });

  it("refuses landlines, short numbers and empty values", () => {
    expect(whatsappNumber("061-520000")).toBeNull();
    expect(whatsappNumber("98011")).toBeNull();
    expect(whatsappNumber(null)).toBeNull();
    expect(whatsappLink("", "x")).toBeNull();
  });

  it("encodes the text into a wa.me link", () => {
    expect(whatsappLink("9801111001", "Rs. 7,500.00 & more")).toBe(
      "https://wa.me/9779801111001?text=Rs.%207%2C500.00%20%26%20more",
    );
  });
});

describe("request schemas", () => {
  it("reads filters from the URL", () => {
    const parsed = outstandingQuerySchema.parse({
      classId: "",
      minRupees: "3000",
      monthsOverdue: "2",
    });
    expect(parsed).toEqual({ minRupees: 3000, monthsOverdue: 2 });
    expect(outstandingQuerySchema.safeParse({ minRupees: "-1" }).success).toBe(false);
    expect(outstandingQuerySchema.safeParse({ classId: "x" }).success).toBe(false);
  });

  it("logs only WhatsApp or copy, never an amount from the browser", () => {
    const id = "6f9b1c2e-1d3a-4b5c-8d7e-9f0a1b2c3d4e";
    expect(logBodySchema.parse({ studentId: id, channel: "copy", amount_paisa: 1 })).toEqual({
      studentId: id,
      channel: "copy",
    });
    expect(logBodySchema.safeParse({ studentId: id, channel: "sms" }).success).toBe(false);
  });

  it("keeps {amount} in a template, allows empty for the default", () => {
    expect(templateBodySchema.safeParse({ template: "Please pay soon." }).success).toBe(false);
    expect(templateBodySchema.safeParse({ template: "Pay {amount}." }).success).toBe(true);
    expect(templateBodySchema.safeParse({ template: "" }).success).toBe(true);
  });
});
