import { describe, expect, it } from "vitest";
import { bsToAd } from "@/lib/dates-bs";
import {
  BEYOND_CALENDAR,
  eventListQuerySchema,
  eventTimesSchema,
  eventWhen,
  holidayDays,
  monthCells,
  monthParam,
  parseBsMonth,
  stepMonth,
  type CalendarEvent,
} from "../calendar";

const event = (patch: Partial<CalendarEvent>): CalendarEvent => ({
  id: "e1",
  title: "Fake festival",
  event_type: "holiday",
  is_holiday: true,
  start_date: bsToAd("2083-08-10"),
  end_date: bsToAd("2083-08-10"),
  all_day: true,
  start_time: null,
  end_time: null,
  note: null,
  applies_to: "both",
  is_draft: false,
  archived: false,
  used: false,
  ...patch,
});

describe("BS month view (T5.1)", () => {
  it("lays out Mangsir 2083 Sunday first with each day's events", () => {
    const holiday = event({
      start_date: bsToAd("2083-08-10"),
      end_date: bsToAd("2083-08-12"),
    });
    const meeting = event({
      id: "e2",
      title: "Parents meeting",
      event_type: "meeting",
      is_holiday: false,
      start_date: bsToAd("2083-08-20"),
      end_date: bsToAd("2083-08-20"),
      all_day: false,
      start_time: "10:00",
      end_time: "12:30",
    });
    const layout = monthCells({ year: 2083, month: 8 }, [holiday, meeting]);
    expect(layout).not.toBeNull();
    if (!layout) return;
    expect(layout.cells).toHaveLength(29);
    // 2083 Mangsir 1 = 2026-11-17, a Tuesday: two blank cells before it.
    expect(layout.from).toBe("2026-11-17");
    expect(layout.blanks).toBe(2);
    expect(layout.cells[9]?.events.map((e) => e.id)).toEqual(["e1"]);
    expect(layout.cells[11]?.events.map((e) => e.id)).toEqual(["e1"]);
    expect(layout.cells[12]?.events).toHaveLength(0);
    expect(layout.cells[19]?.events.map((e) => e.id)).toEqual(["e2"]);
    expect(holidayDays(layout.cells)).toBe(3);
    expect(eventWhen(meeting)).toBe("20 Mangsir 2083, 10:00–12:30");
    expect(eventWhen(holiday)).toBe("10 Mangsir 2083 – 12 Mangsir 2083");
  });

  it("answers null, not a crash, beyond the BS table (2090 Chaitra, D-150)", () => {
    expect(stepMonth({ year: 2090, month: 12 }, 1)).toBeNull();
    expect(stepMonth({ year: 2083, month: 12 }, 1)).toEqual({ year: 2084, month: 1 });
    expect(stepMonth({ year: 2083, month: 1 }, -1)).toEqual({ year: 2082, month: 12 });
    expect(parseBsMonth("2091-01")).toBeNull();
    expect(parseBsMonth("2083-13")).toBeNull();
    expect(parseBsMonth("nonsense")).toBeNull();
    expect(parseBsMonth("2083-8")).toEqual({ year: 2083, month: 8 });
    expect(monthCells({ year: 2091, month: 1 }, [])).toBeNull();
    expect(monthParam({ year: 2083, month: 8 })).toBe("2083-08");
    expect(BEYOND_CALENDAR).toContain("2090 Chaitra");
  });

  it("checks the list query and the HH:MM times", () => {
    expect(
      eventListQuerySchema.safeParse({ from: "2026-11-17", to: "2026-12-15" }).data?.view,
    ).toBe("active");
    expect(
      eventListQuerySchema.safeParse({ from: "2026-12-15", to: "2026-11-17" }).success,
    ).toBe(false);
    expect(
      eventListQuerySchema.safeParse({ from: "2026-11-17", to: "2026-11-17", type: "party" })
        .success,
    ).toBe(false);
    expect(eventTimesSchema.safeParse({ start_time: "09:30", end_time: null }).success).toBe(true);
    expect(eventTimesSchema.safeParse({ start_time: "9:30" }).success).toBe(false);
    expect(eventTimesSchema.safeParse({ end_time: "24:00" }).success).toBe(false);
  });
});
