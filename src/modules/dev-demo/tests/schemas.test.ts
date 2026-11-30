import { describe, expect, it } from "vitest";
import { demoListQuerySchema } from "../schemas";

describe("demo list query", () => {
  it("defaults to offset paging of 50", () => {
    expect(demoListQuerySchema.parse({ from: "2026-11-25", to: "2026-11-25" })).toMatchObject({
      mode: "offset",
      page: 1,
      pageSize: 50,
      limit: 50,
    });
  });

  it("accepts keyset mode with a cursor", () => {
    const query = demoListQuerySchema.parse({
      from: "2026-04-14",
      to: "2027-04-13",
      mode: "keyset",
      cursor: "abc",
    });
    expect(query).toMatchObject({ mode: "keyset", cursor: "abc" });
  });

  it.each([
    [{ from: "2026-11-31", to: "2026-12-01" }, "from"],
    [{ from: "2026-12-02", to: "2026-12-01" }, "from"],
    [{ from: "2026-12-01", to: "2026-12-01", pageSize: "500" }, "pageSize"],
    [{ from: "2026-12-01", to: "2026-12-01", mode: "random" }, "mode"],
    [{ to: "2026-12-01" }, "from"],
  ])("refuses %j", (input, path) => {
    const result = demoListQuerySchema.safeParse(input);
    expect(result.success).toBe(false);
    expect(result.error?.issues.map((issue) => issue.path.join("."))).toContain(path);
  });
});
