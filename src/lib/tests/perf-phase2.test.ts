import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { EMPTY_PACK_TTL_MS, packIsEmpty, packNeedsRefresh } from "@/modules/attendance/offline/pack";
import type { OfflinePack } from "@/modules/attendance/schemas";

/*
 * Perf phase 2 (owner's request 2026-11-29): fewer calls per page without changing what
 * anyone sees or may do.
 */
const NOW = Date.parse("2026-11-29T05:00:00Z");
const pack = (extra: Partial<OfflinePack> = {}): OfflinePack => ({
  user_id: "u1",
  today: "2026-11-29",
  generated_at: new Date(NOW - 60_000).toISOString(),
  types: [],
  sections: [],
  ...extra,
});
const section = { section_id: "s", class_id: "c", class_name: "Class 5", section_name: "A", students: [] };

describe("offline pack on app start", () => {
  it("an empty pack of today younger than 15 minutes is not asked for again", () => {
    expect(packIsEmpty(pack())).toBe(true);
    expect(packNeedsRefresh(pack(), NOW, "2026-11-29")).toBe(false);
  });

  it("is asked for when there is none, it has anything in it, it is old, of another day or from the future", () => {
    expect(packNeedsRefresh(null, NOW, "2026-11-29")).toBe(true);
    expect(packNeedsRefresh(pack({ sections: [section] }), NOW, "2026-11-29")).toBe(true);
    expect(packNeedsRefresh(pack({ marks: [{} as never] }), NOW, "2026-11-29")).toBe(true);
    expect(packNeedsRefresh(pack({ hostels: [{ hostel_id: "h", hostel_name: "H", students: [] }] }), NOW, "2026-11-29")).toBe(true);
    expect(
      packNeedsRefresh(pack({ generated_at: new Date(NOW - EMPTY_PACK_TTL_MS).toISOString() }), NOW, "2026-11-29"),
    ).toBe(true);
    expect(packNeedsRefresh(pack(), NOW, "2026-11-30")).toBe(true);
    expect(packNeedsRefresh(pack({ generated_at: new Date(NOW + 5 * 60_000).toISOString() }), NOW, "2026-11-29")).toBe(true);
    expect(packNeedsRefresh(pack({ generated_at: "not a date" }), NOW, "2026-11-29")).toBe(true);
  });

  it("the provider still refreshes the pack when the line comes back", () => {
    const provider = readFileSync("src/modules/attendance/offline/sync-provider.tsx", "utf8");
    expect(provider).toMatch(/const onOnline = \(\) => \{\s+void runSync\(\);\s+refreshPack\(\);/);
    expect(provider).toContain("if (packNeedsRefresh(own, Date.now(), todayAd())) refreshPack();");
  });
});

describe("years check at most once a day while there is nothing to show (D-039)", () => {
  const fake = (answers: { data: unknown; error: unknown }[]) => {
    let calls = 0;
    return {
      calls: () => calls,
      client: {
        rpc: async () => answers[Math.min(calls++, answers.length - 1)],
      } as never,
    };
  };
  const nothing = { data: { next: null, calendarMissing: false }, error: null };
  const draft = { data: { next: { label: "2084/85", status: "draft", startDate: "2027-04-14" }, calendarMissing: false }, error: null };

  it("runs once per school and day; later pages skip it", async () => {
    const { ensureYearsOncePerDay, resetEnsureYearsMemory } = await import("@/modules/organization/server/years");
    resetEnsureYearsMemory();
    const db = fake([nothing]);
    expect((await ensureYearsOncePerDay(db.client, 15, "school-a", "2026-11-29")).skipped).toBe(false);
    expect((await ensureYearsOncePerDay(db.client, 15, "school-a", "2026-11-29")).skipped).toBe(true);
    expect(db.calls()).toBe(1);
    await ensureYearsOncePerDay(db.client, 15, "school-b", "2026-11-29"); // another school
    await ensureYearsOncePerDay(db.client, 20, "school-a", "2026-11-29"); // another setting
    await ensureYearsOncePerDay(db.client, 15, "school-a", "2026-11-30"); // a new day
    expect(db.calls()).toBe(4);
  });

  it("while a notice shows, or after an error, it runs on every page as before", async () => {
    const { ensureYearsOncePerDay, resetEnsureYearsMemory, noticeShows } = await import("@/modules/organization/server/years");
    resetEnsureYearsMemory();
    const withNotice = fake([draft]);
    const first = await ensureYearsOncePerDay(withNotice.client, 15, "school-a", "2026-11-29");
    const second = await ensureYearsOncePerDay(withNotice.client, 15, "school-a", "2026-11-29");
    expect(noticeShows(first.notice) && noticeShows(second.notice)).toBe(true);
    expect(withNotice.calls()).toBe(2);
    resetEnsureYearsMemory();
    const failing = fake([{ data: null, error: { message: "down" } }, nothing]);
    await ensureYearsOncePerDay(failing.client, 15, "school-a", "2026-11-29");
    await ensureYearsOncePerDay(failing.client, 15, "school-a", "2026-11-29");
    expect(failing.calls()).toBe(2);
    expect(noticeShows({ next: null, calendarMissing: true })).toBe(true);
    expect(noticeShows({ next: null, calendarMissing: false })).toBe(false);
  });

  it("the layout lists the years only after the check, the other reads at the same time", () => {
    const layout = readFileSync("src/app/(app)/layout.tsx", "utf8");
    const ready = layout.slice(layout.indexOf("const yearsReady"), layout.indexOf("const [{ notice, years }"));
    expect(ready.indexOf("ensureYearsOncePerDay")).toBeGreaterThan(0);
    expect(ready.indexOf("listYears")).toBeGreaterThan(ready.indexOf("ensureYearsOncePerDay"));
    expect(layout).toMatch(/await Promise\.all\(\[\s+yearsReady\(\),/);
    expect(layout).not.toContain("ensureYearsToday(supabase");
  });
});

describe("links: no prefetch on view", () => {
  it("every link goes through AppLink (prefetch on pointer, focus or touch only)", async () => {
    const { readdirSync, statSync } = await import("node:fs");
    const walk = (dir: string): string[] =>
      readdirSync(dir).flatMap((name) => {
        const path = `${dir}/${name}`;
        return statSync(path).isDirectory() ? walk(path) : /\.tsx?$/.test(name) ? [path] : [];
      });
    const users = walk("src").filter((file) => !file.endsWith("components/ui/app-link.tsx"));
    const direct = users.filter((file) => /from "next\/link"/.test(readFileSync(file, "utf8")));
    expect(direct).toEqual([]);
    expect(users.filter((file) => readFileSync(file, "utf8").includes('from "@/components/ui/app-link"')).length).toBeGreaterThan(30);
    const link = readFileSync("src/components/ui/app-link.tsx", "utf8");
    expect(link).toContain("prefetch={prefetch ?? false}");
    expect(link).toMatch(/onMouseEnter[\s\S]+onFocus[\s\S]+onTouchStart/);
    expect(link).toContain('target.startsWith("/") && !target.startsWith("//")');
  });
});

describe("year-end reminder", () => {
  it("is read by the layout for the office roles only, not by an API call from every page", () => {
    const banner = readFileSync("src/components/shell/year-end-banner.tsx", "utf8");
    const layout = readFileSync("src/app/(app)/layout.tsx", "utf8");
    expect(banner).not.toContain("apiFetch");
    expect(banner).not.toContain("/api/v1/year-end/reminder");
    expect(layout).toContain('.rpc("year_end_reminder")');
    expect(layout).toMatch(/role === "owner" \|\| role === "manager" \|\| role === "accountant"/);
  });
});
