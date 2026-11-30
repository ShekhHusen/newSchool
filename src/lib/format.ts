// Display formatting. Money is integer paisa (D-004); no floating point here.

const indianGrouping = new Intl.NumberFormat("en-IN", { maximumFractionDigits: 0 });

/** Accepts paisa as bigint, or as a number only when it is a safe integer. */
function toBigIntPaisa(paisa: bigint | number): bigint {
  if (typeof paisa === "bigint") return paisa;
  if (!Number.isSafeInteger(paisa)) {
    throw new Error(`Paisa must be a whole number, got ${paisa}.`);
  }
  return BigInt(paisa);
}

/** Whole numbers with lakh-crore grouping: 1250000 → "12,50,000". */
export function formatCount(value: bigint | number): string {
  return indianGrouping.format(toBigIntPaisa(value));
}

/** Paisa to rupees text: 12500000 → "Rs. 1,25,000.00", -50 → "-Rs. 0.50". */
export function formatRs(paisa: bigint | number): string {
  const amount = toBigIntPaisa(paisa);
  const negative = amount < 0n;
  const absolute = negative ? -amount : amount;
  const rupees = indianGrouping.format(absolute / 100n);
  const fraction = String(absolute % 100n).padStart(2, "0");
  return `${negative ? "-" : ""}Rs. ${rupees}.${fraction}`;
}
