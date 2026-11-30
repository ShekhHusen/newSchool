import { describe, expect, it } from "vitest";
import { BS_MAX_YEAR, bsDaysInMonth, bsToAd, todayAd } from "@/lib/dates-bs";

// T3.10: the BS calendar must reach past the coming year end in time. The year-end close
// creates the next year and every date screen needs it, so this test fails from 60 days
// before the last supported day: add the next BS year from the official calendar
// (Nepal Panchanga Nirnayak Samiti) to src/lib/dates-bs-data.ts and the bs_years table.

describe("BS calendar horizon", () => {
  it("covers at least 60 days past today", () => {
    const last = bsToAd(`${BS_MAX_YEAR}-12-${String(bsDaysInMonth(BS_MAX_YEAR, 12)).padStart(2, "0")}`);
    const days = (Date.parse(`${last}T00:00:00Z`) - Date.parse(`${todayAd()}T00:00:00Z`)) / 86_400_000;
    expect(days, `BS ${BS_MAX_YEAR} ends on ${last}; add BS ${BS_MAX_YEAR + 1}`).toBeGreaterThanOrEqual(60);
  });
});
