/*
 * Shown at once while a signed-in page loads (DESIGN §7: skeletons instead of blocking
 * spinners). The menu and top bar stay; only the page area is replaced. Same shapes as
 * a usual screen: a title row, a toolbar and a list, so the page does not jump.
 * prefers-reduced-motion stops the pulse (globals.css).
 */
const ROWS = 6;

export default function Loading() {
  return (
    <div className="flex flex-col gap-4" role="status" aria-busy="true" aria-live="polite">
      <span className="sr-only">Loading…</span>
      <div className="flex flex-wrap items-center justify-between gap-2" aria-hidden="true">
        <div className="h-7 w-48 max-w-full animate-pulse rounded bg-line" />
        <div className="h-9 w-28 animate-pulse rounded bg-line" />
      </div>
      <div className="flex flex-wrap gap-2" aria-hidden="true">
        <div className="h-9 w-full animate-pulse rounded bg-line sm:w-64" />
        <div className="h-9 w-32 animate-pulse rounded bg-line" />
      </div>
      <div className="rounded border border-line bg-surface p-3" aria-hidden="true">
        <div className="flex flex-col gap-3">
          {Array.from({ length: ROWS }, (_, index) => (
            <div key={index} className="h-4 animate-pulse rounded bg-line" />
          ))}
        </div>
      </div>
    </div>
  );
}
