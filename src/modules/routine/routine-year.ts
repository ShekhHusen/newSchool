/**
 * D-039 for the routine (B3, D-163): until New-Year Setup copies the routine, the Routine
 * page opens on the newest academic year that has at least one routine entry, at most one
 * year back. Viewing only: nothing is copied. Pure, so the route and the page agree.
 */
export type RoutineYear = { id: string; label_bs: string; start_date: string; end_date: string };

export type RoutineYearChoice = {
  /** The year the page opens on. */
  yearId: string | null;
  current: { id: string; label: string } | null;
  previous: { id: string; label: string } | null;
  /** True when the page opens on last year because this year has no routine yet. */
  fallback: boolean;
};

const dayBefore = (iso: string): string => {
  const date = new Date(`${iso}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() - 1);
  return date.toISOString().slice(0, 10);
};

/** This year (today inside it) and the year just before it, when that one has ended. */
export function currentAndPrevious(
  years: readonly RoutineYear[],
  today: string,
): { current: RoutineYear | null; previous: RoutineYear | null } {
  const current = years.find((year) => year.start_date <= today && today <= year.end_date) ?? null;
  if (!current) return { current: null, previous: null };
  const before = dayBefore(current.start_date);
  const previous = years.find((year) => year.end_date === before && year.end_date < today) ?? null;
  return { current, previous };
}

/**
 * This year when it has a routine entry (or when last year has none either); last year
 * when only last year has one. With no year around today, the newest year as before.
 */
export function pickRoutineYear(
  years: readonly RoutineYear[],
  today: string,
  hasRoutine: ReadonlySet<string>,
): RoutineYearChoice {
  const { current, previous } = currentAndPrevious(years, today);
  const short = (year: RoutineYear | null) => (year ? { id: year.id, label: year.label_bs } : null);
  if (!current) {
    return { yearId: years[0]?.id ?? null, current: null, previous: null, fallback: false };
  }
  const fallback = !hasRoutine.has(current.id) && previous !== null && hasRoutine.has(previous.id);
  return {
    yearId: fallback && previous ? previous.id : current.id,
    current: short(current),
    previous: short(previous),
    fallback,
  };
}

/** The line shown above a routine taken from last year. */
export function routineFallbackLine(previousLabel: string, currentLabel: string): string {
  return `Showing last year's routine (${previousLabel}). Copy it into ${currentLabel} in New-Year Setup.`;
}

/**
 * The teacher's own week: when it shows this year and the teacher has no period in it,
 * it shows last year's week (one year back) with the same line.
 */
export function teacherWeekFallbackYear(
  choice: RoutineYearChoice | null,
  shownYearId: string,
  periodsThisYear: number,
): string | null {
  if (!choice?.current || !choice.previous) return null;
  if (shownYearId !== choice.current.id || periodsThisYear > 0) return null;
  return choice.previous.id;
}
