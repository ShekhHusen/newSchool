import { describe, expect, it } from "vitest";
import { lockPlacesText, lockedFromText } from "../lock-places";

const at = "2026-11-28T10:15:00Z";

describe("lock places (D-153)", () => {
  it("counts places", () => {
    expect(lockedFromText([{ place: "203.0.113.x", lockedUntil: at }])).toBe("Locked from 1 place");
    expect(
      lockedFromText([
        { place: "203.0.113.x", lockedUntil: at },
        { place: "this school's network", lockedUntil: at },
      ]),
    ).toBe("Locked from 2 places");
  });

  it("lists each place once", () => {
    expect(
      lockPlacesText([
        { place: "203.0.113.x", lockedUntil: at },
        { place: "203.0.113.x", lockedUntil: at },
        { place: "every place", lockedUntil: at },
      ]),
    ).toBe("203.0.113.x, every place");
  });
});
