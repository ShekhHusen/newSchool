import { describe, expect, it } from "vitest";
import { formatCount, formatRs } from "@/lib/format";
import { allocate, mulDivRound, sumPaisa, toPaisa } from "@/lib/money";

describe("toPaisa", () => {
  it.each([
    ["1250.50", 125050n],
    ["1250.5", 125050n],
    ["1250", 125000n],
    ["0.01", 1n],
    ["1,25,000.00", 12500000n],
    [" 99.99 ", 9999n],
    ["-500", -50000n],
    ["90071992547409.93", 9007199254740993n], // beyond Number.MAX_SAFE_INTEGER, still exact
  ])("parses %s", (input, expected) => {
    expect(toPaisa(input)).toBe(expected);
  });

  it.each(["", "abc", "1.234", "1e3", "12.", ".5", "Rs. 10", "--1"])("rejects %j", (input) => {
    expect(() => toPaisa(input)).toThrow();
  });
});

describe("paisa math", () => {
  it("adds without float drift (0.10 + 0.20 = 0.30)", () => {
    expect(sumPaisa([toPaisa("0.10"), toPaisa("0.20")])).toBe(30n);
    expect(sumPaisa([])).toBe(0n);
  });

  it("rounds half up once (PRD §6.1)", () => {
    expect(mulDivRound(3000000n, 29n, 30n)).toBe(2900000n); // 30,000 salary, 29 of 30 days
    expect(mulDivRound(100001n, 1n, 2n)).toBe(50001n); // 500.005 → 500.01
    expect(mulDivRound(100003n, 1n, 3n)).toBe(33334n); // 333.343… → 333.34
    expect(mulDivRound(125000n, 75n, 1000n)).toBe(9375n); // 7.5% of 1,250
    expect(mulDivRound(-100001n, 1n, 2n)).toBe(-50001n); // mirror of a reversal
  });

  it("refuses a zero or negative denominator and a negative numerator", () => {
    expect(() => mulDivRound(100n, 1n, 0n)).toThrow();
    expect(() => mulDivRound(100n, -1n, 2n)).toThrow();
  });
});

describe("allocate (remainder paisa)", () => {
  it("splits evenly and gives leftover paisa to the first parts", () => {
    expect(allocate(10000n, [1n, 1n, 1n])).toEqual([3334n, 3333n, 3333n]);
    expect(allocate(2n, [1n, 1n, 1n])).toEqual([1n, 1n, 0n]);
  });

  it("splits by weight with largest remainder first", () => {
    // 100.00 split 1:2:2 → 20.00, 40.00, 40.00 exactly
    expect(allocate(10000n, [1n, 2n, 2n])).toEqual([2000n, 4000n, 4000n]);
    // 0.10 split 3:3:4 → 3, 3, 4
    expect(allocate(10n, [3n, 3n, 4n])).toEqual([3n, 3n, 4n]);
    // 1.00 split 1:1:1:4 → 14, 14, 14, 57 with remainders 2, 2, 2, 1: the one leftover
    // paisa goes to the largest remainder, tie broken by the earlier part
    expect(allocate(100n, [1n, 1n, 1n, 4n])).toEqual([15n, 14n, 14n, 57n]);
  });

  it("always adds back to the total, including negative totals", () => {
    for (const total of [1n, 99n, 10001n, 123457n, -10000n]) {
      const parts = allocate(total, [7n, 3n, 5n, 1n]);
      expect(sumPaisa(parts)).toBe(total);
    }
    expect(allocate(-10000n, [1n, 1n, 1n])).toEqual([-3334n, -3333n, -3333n]);
  });

  it("keeps zero-weight parts at zero and rejects bad weights", () => {
    expect(allocate(500n, [0n, 1n])).toEqual([0n, 500n]);
    expect(() => allocate(100n, [])).toThrow();
    expect(() => allocate(100n, [0n, 0n])).toThrow();
    expect(() => allocate(100n, [1n, -1n])).toThrow();
  });
});

describe("formatRs", () => {
  it.each<[bigint | number, string]>([
    [12500000, "Rs. 1,25,000.00"],
    [125050n, "Rs. 1,250.50"],
    [0, "Rs. 0.00"],
    [5, "Rs. 0.05"],
    [99, "Rs. 0.99"],
    [1000000000, "Rs. 1,00,00,000.00"], // one crore
    [-125050n, "-Rs. 1,250.50"],
    [9007199254740993n, "Rs. 9,00,71,99,25,47,409.93"],
  ])("formats %s paisa as %s", (paisa, expected) => {
    expect(formatRs(paisa)).toBe(expected);
  });

  it("refuses fractional paisa", () => {
    expect(() => formatRs(12.5)).toThrow();
    expect(() => formatRs(Number.NaN)).toThrow();
  });

  it("groups plain counts the same way", () => {
    expect(formatCount(1250000)).toBe("12,50,000");
    expect(formatCount(999)).toBe("999");
  });
});
