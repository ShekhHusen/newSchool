// Money is integer paisa in bigint (D-004). 1 Rs = 100 paisa. Never use floats.

export { formatRs } from "./format";

const RUPEES_PATTERN = /^(-)?(\d+)(?:\.(\d{1,2}))?$/;

/** Parses typed rupees into paisa: "1,250.50" → 125050n. Throws on anything else. */
export function toPaisa(rupees: string): bigint {
  const cleaned = rupees.trim().replace(/,/g, "");
  const match = RUPEES_PATTERN.exec(cleaned);
  if (!match) throw new Error(`"${rupees}" is not a valid amount (max 2 decimals).`);
  const [, sign, whole = "0", fraction = ""] = match;
  const paisa = BigInt(whole) * 100n + BigInt(fraction.padEnd(2, "0"));
  return sign ? -paisa : paisa;
}

export function sumPaisa(values: readonly bigint[]): bigint {
  return values.reduce((total, value) => total + value, 0n);
}

/**
 * amount × numerator ÷ denominator, rounded half up once (PRD §6.1).
 * Halves of negative amounts round away from zero, so a reversal mirrors the original.
 * Example: salary 30,000.00 × 29 ÷ 30 days, or a 7.5% concession as 75 ÷ 1000.
 */
export function mulDivRound(amount: bigint, numerator: bigint, denominator: bigint): bigint {
  if (denominator <= 0n) throw new Error("Denominator must be positive.");
  if (numerator < 0n) throw new Error("Numerator must not be negative.");
  const negative = amount < 0n;
  const product = (negative ? -amount : amount) * numerator;
  const rounded = (product * 2n + denominator) / (denominator * 2n);
  return negative ? -rounded : rounded;
}

/**
 * Splits total across parts in proportion to their weights. The result always adds up
 * to total exactly: leftover paisa go one each to the largest remainders, ties to the
 * earlier part. allocate(10000n, [1n, 1n, 1n]) → [3334n, 3333n, 3333n].
 */
export function allocate(total: bigint, weights: readonly bigint[]): bigint[] {
  if (weights.length === 0) throw new Error("Need at least one part.");
  if (weights.some((weight) => weight < 0n)) throw new Error("Weights must not be negative.");
  const weightSum = sumPaisa(weights);
  if (weightSum === 0n) throw new Error("Weights must not all be zero.");

  const negative = total < 0n;
  const absolute = negative ? -total : total;
  const shares = weights.map((weight) => (absolute * weight) / weightSum);
  const remainders = weights.map((weight, index) => ({
    index,
    rest: (absolute * weight) % weightSum,
  }));
  let leftover = absolute - sumPaisa(shares);

  remainders.sort((a, b) => (a.rest === b.rest ? a.index - b.index : a.rest > b.rest ? -1 : 1));
  for (const { index } of remainders) {
    if (leftover === 0n) break;
    shares[index] = (shares[index] ?? 0n) + 1n;
    leftover -= 1n;
  }
  return negative ? shares.map((share) => -share) : shares;
}
