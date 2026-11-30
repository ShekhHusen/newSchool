import { readFileSync } from "node:fs";
import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { CalendarStatusProvider, ProvisionalNote } from "@/components/ui/provisional-note";
import { PROVISIONAL_TEXT, bsYearOf, isProvisionalYear, provisionalYearsOf } from "@/lib/calendar-status";
import { confirmStatement } from "@/app/(app)/admin/cutover/calendar-confirm";

/*
 * D-150: the provisional-year note (dates, year rows, year-end, new-year setup), the
 * school's list from calendar_status(), and the Owner-only confirmation route. The database
 * rules are in supabase/tests/bs_calendar.sql.
 */
const state = vi.hoisted(() => ({
  roles: ["owner"] as string[],
  calls: [] as { fn: string; args: Record<string, unknown> }[],
}));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000e1",
    username: "owner",
    fullName: "Fake Owner",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000e2", name: "Fake School" },
    settings: {},
    isWarden: false,
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  return { data: { bs_year: 2084, changed: true }, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));
beforeEach(() => {
  state.roles = ["owner"];
  state.calls = [];
});

const html = (node: Parameters<typeof renderToStaticMarkup>[0]) => renderToStaticMarkup(node).replace(/&#x27;/g, "'");

describe("provisional years (D-150)", () => {
  it("the note text is the owner's sentence", () => {
    expect(PROVISIONAL_TEXT).toBe("This year's calendar is provisional. Check it against the official calendar.");
  });
  it("reads the BS year of a date or a year label", () => {
    expect(bsYearOf("2084-01-01")).toBe(2084);
    expect(bsYearOf("2084/85")).toBe(2084);
    expect(bsYearOf("2084/85 (draft)")).toBe(2084);
    expect(bsYearOf("abc")).toBeNull();
    expect(bsYearOf(undefined)).toBeNull();
    expect(isProvisionalYear([2084], 2084)).toBe(true);
    expect(isProvisionalYear([2084], 2083)).toBe(false);
    expect(isProvisionalYear([2084], null)).toBe(false);
  });
  it("the school's list comes from calendar_status(); without it, the data file's years", () => {
    expect(provisionalYearsOf({ provisional_years: [2085], years: [] })).toEqual([2085]);
    expect(provisionalYearsOf(null)).toEqual([2084, 2085, 2086, 2087, 2088, 2089, 2090]);
  });
  it("the note shows for a provisional year only, and not for a year the Owner confirmed", () => {
    expect(html(createElement(ProvisionalNote, { year: 2084 }))).toContain(PROVISIONAL_TEXT);
    expect(html(createElement(ProvisionalNote, { year: 2083 }))).toBe("");
    // The provider called directly: the school confirmed 2084 (only 2085 is left).
    const confirmed = CalendarStatusProvider({ years: [2085], children: createElement(ProvisionalNote, { year: 2084 }) });
    expect(html(confirmed)).toBe("");
  });
  it("the BS date field shows the note under a 2084 date, not under a 2083 date", () => {
    const field = (value: string) => html(createElement(BsDatePicker, { label: "Date", value, onChange: () => undefined }));
    expect(field("2084-01-01")).toContain(PROVISIONAL_TEXT);
    expect(field("2084-01-01")).toContain("AD 14 Apr 2027");
    expect(field("2083-12-30")).not.toContain(PROVISIONAL_TEXT);
  });
  it("the year screens carry the note: years list, year-end, new-year setup", () => {
    for (const page of [
      "src/app/(app)/admin/organization/years-panel.tsx",
      "src/app/(app)/generation/year-end/year-end-page.tsx",
      "src/app/(app)/generation/new-year/new-year-page.tsx",
    ]) {
      expect(readFileSync(page, "utf8"), page).toContain("<ProvisionalNote");
    }
  });
});

describe("the Owner's confirmation (D-150)", () => {
  it("the popup says the owner's sentence", () => {
    expect(confirmStatement(2084)).toBe("I checked BS 2084 month lengths against the official calendar");
  });
  it("the Owner reaches bs_year_confirm; Manager, Accountant and Teacher are refused before the database", async () => {
    const route = await import("@/app/api/v1/calendar/confirm/route");
    const post = () =>
      new NextRequest("http://localhost/api/v1/calendar/confirm", {
        method: "POST",
        body: JSON.stringify({ year: 2084 }),
        headers: { "content-type": "application/json" },
      });
    expect((await route.POST(post())).status).toBe(200);
    expect(state.calls[0]).toMatchObject({ fn: "bs_year_confirm", args: { p_year: 2084 } });
    for (const role of ["manager", "accountant", "teacher"]) {
      state.roles = [role];
      expect((await route.POST(post())).status).toBe(403);
    }
    expect(state.calls).toHaveLength(1);
  });
  it("the status read is open to every signed-in staff role", async () => {
    const route = await import("@/app/api/v1/calendar/status/route");
    state.roles = ["teacher"];
    expect((await route.GET(new NextRequest("http://localhost/api/v1/calendar/status"))).status).toBe(200);
    expect(state.calls[0]?.fn).toBe("calendar_status");
  });
});
