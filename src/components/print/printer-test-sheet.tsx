import { formatRs } from "@/lib/format";
import { PRINT_DIALOG } from "@/modules/print-test/layouts";

const TICKS = Array.from({ length: 10 }, (_, index) => index);

/** A 100 mm ruler, across or down, with a line every 10 mm. */
function Ruler({ down = false }: { down?: boolean }) {
  return (
    <div
      data-ruler={down ? "down" : "across"}
      className={
        down
          ? "flex h-[100mm] w-[8mm] flex-col border-b border-ink"
          : "flex h-[8mm] w-[100mm] border-r border-ink"
      }
    >
      {TICKS.map((tick) => (
        <div
          key={tick}
          className={
            down
              ? "h-[10mm] border-l border-t border-ink pl-0.5 text-xs"
              : "w-[10mm] border-l border-t border-ink pl-0.5 text-xs"
          }
        >
          {tick * 10}
        </div>
      ))}
    </div>
  );
}

/**
 * T7.5 (D-143): printer calibration on one A4 sheet. The frame is the printable area inside
 * the 10 mm margins; the rulers are exactly 100 mm when the printer prints at 100 %.
 */
export function PrinterTestSheet({ schoolName }: { schoolName: string }) {
  return (
    <div
      data-frame
      className="flex h-[270mm] w-[190mm] flex-col gap-4 border-2 border-ink p-4 text-sm"
    >
      <header>
        <h1 className="text-xl font-semibold">{schoolName} · Printer test sheet</h1>
        <p className="text-ink-muted">
          Frame 190 × 270 mm inside 10 mm margins. All four frame lines must be on the paper.
        </p>
      </header>
      <section className="flex gap-6">
        <Ruler down />
        <div className="flex flex-col gap-3">
          <p className="font-medium">
            1. Size: measure both lines with a ruler. Each must be 100 mm (± 1 mm).
          </p>
          <Ruler />
          <p className="font-medium">2. Text: every line must be sharp and readable.</p>
          <p className="text-xs">
            Smallest (registers): Roll 12. Sita Kumari Shrestha · P A L H · 31
          </p>
          <p className="text-sm">
            Normal (receipts): Receipt SR-2083-000123 · {formatRs(12500000)}
          </p>
          <p className="text-base">Totals: Received {formatRs(1234567)}</p>
          <p className="text-lg font-semibold">School name size</p>
          <p className="text-ink-muted">Grey text (labels) must still be easy to read.</p>
          <p className="font-medium">
            3. Lines: all four must show; the thinnest must not break up.
          </p>
          <div className="flex flex-col gap-2">
            <div className="border-t border-line" aria-label="thin grey line" />
            <div className="border-t border-line-strong" aria-label="table line" />
            <div className="border-t-2 border-ink" aria-label="thick line" />
            <p className="border-t border-dashed border-ink-muted pt-1 text-center text-xs text-ink-muted">
              Cut here
            </p>
          </div>
        </div>
      </section>
      <section className="flex flex-col gap-1">
        <p className="font-medium">4. Print dialog settings for every SchoolFlow print</p>
        <ul className="list-disc pl-5">
          {PRINT_DIALOG.map((line) => (
            <li key={line}>{line}</li>
          ))}
        </ul>
      </section>
      <footer className="mt-auto grid grid-cols-3 gap-4 pt-6 text-sm">
        <p>Printer: ____________________</p>
        <p>Checked by: ____________________</p>
        <p>Date: ____________________</p>
      </footer>
    </div>
  );
}
