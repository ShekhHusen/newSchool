// Small RFC 4180 CSV reader and writer (no dependency). Handles quotes, doubled quotes,
// commas and new lines inside quotes, CRLF, and a UTF-8 byte-order mark.

export function parseCsv(text: string): string[][] {
  const source = text.charCodeAt(0) === 0xfeff ? text.slice(1) : text;
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = "";
  let quoted = false;
  for (let index = 0; index < source.length; index += 1) {
    const char = source[index];
    if (quoted) {
      if (char === '"' && source[index + 1] === '"') {
        cell += '"';
        index += 1;
      } else if (char === '"') {
        quoted = false;
      } else {
        cell += char;
      }
      continue;
    }
    if (char === '"' && cell === "") quoted = true;
    else if (char === ",") {
      row.push(cell);
      cell = "";
    } else if (char === "\n" || char === "\r") {
      if (char === "\r" && source[index + 1] === "\n") index += 1;
      row.push(cell);
      rows.push(row);
      row = [];
      cell = "";
    } else cell += char;
  }
  if (cell !== "" || row.length > 0) {
    row.push(cell);
    rows.push(row);
  }
  // Drop fully empty lines (for example a trailing newline).
  return rows.filter((line) => line.some((value) => value.trim() !== ""));
}

const needsQuotes = /[",\r\n]/;

/** A plain number such as -5 or -1500.50: safe to leave as it is. */
const plainNumber = /^-?\d+(\.\d+)?$/;
/** First characters a spreadsheet may treat as a formula (SECURITY §6). */
const formulaStart = /^[=+\-@\t\r]/;

/** Cell text a spreadsheet will not run: = + - @ (and tab, CR) get a leading quote. */
export function safeCell(value: string | number | null | undefined): string {
  const text = value === null || value === undefined ? "" : String(value);
  return formulaStart.test(text) && !plainNumber.test(text) ? `'${text}` : text;
}

/** CSV text; cells starting with = + - @ are prefixed with ' so spreadsheets do not run them. */
export function toCsv(rows: readonly (readonly (string | number | null | undefined)[])[]): string {
  return rows
    .map((row) =>
      row
        .map((value) => {
          const text = safeCell(value);
          return needsQuotes.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
        })
        .join(","),
    )
    .join("\r\n");
}
