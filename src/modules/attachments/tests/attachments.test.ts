import { describe, expect, it } from "vitest";
import { attachmentPath, attachmentSchema, uploadUrlSchema } from "../schemas";

const SCHOOL = "6f1c2b9e-4b7a-4e3a-9a77-0d2b8f6a1c11";

describe("attachments (D-051)", () => {
  it("allows PNG, JPG and PDF up to 2 MB", () => {
    expect(
      uploadUrlSchema.safeParse({
        ownerType: "purchase",
        contentType: "application/pdf",
        size: 2097152,
      }).success,
    ).toBe(true);
    expect(
      uploadUrlSchema.safeParse({
        ownerType: "purchase",
        contentType: "application/pdf",
        size: 2097153,
      }).success,
    ).toBe(false);
    expect(
      uploadUrlSchema.safeParse({ ownerType: "voucher", contentType: "image/gif", size: 10 })
        .success,
    ).toBe(false);
  });

  it("only for purchases and vouchers", () => {
    expect(
      attachmentSchema.safeParse({
        ownerType: "student",
        ownerId: SCHOOL,
        contentType: "image/png",
        size: 10,
        path: `${SCHOOL}/student/x.png`,
        fileName: "x.png",
      }).success,
    ).toBe(false);
  });

  it("puts files in the school's folder by record type", () => {
    expect(attachmentPath(SCHOOL, "purchase", "image/jpeg", "abc")).toBe(
      `${SCHOOL}/purchase/abc.jpg`,
    );
  });
});
