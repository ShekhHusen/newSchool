import { WEEKDAY_LABELS, periodRows, usedWeekdays } from "../schemas";

/** One cell of a printed or read-only week: subject, who / where, time, room. */
export type WeekCell = {
  id: string;
  weekday: number;
  period_no: number;
  start_time: string;
  end_time: string;
  title: string;
  detail: string | null;
  room: string | null;
  clashes: number;
};

/**
 * Week table, periods down and weekdays across (only the days that have a period, so a
 * week fits one A4 page). Dark lines, no fills; a cell may hold more than one slot when
 * a teacher was saved with a confirmed clash. No hooks: used by screens and print pages.
 */
export function WeekTable({
  cells,
  compact = false,
}: {
  cells: readonly WeekCell[];
  compact?: boolean;
}) {
  const days = usedWeekdays(cells);
  const pad = compact ? "px-1 py-0.5" : "px-2 py-1";
  const line = compact ? "border-ink" : "border-line";
  return (
    <table className="w-full table-fixed border-collapse text-xs">
      <thead>
        <tr>
          <th className={`w-12 border ${line} ${pad} text-left font-medium`}>Period</th>
          {days.map((day) => (
            <th key={day} className={`border ${line} ${pad} text-left font-medium`}>
              {WEEKDAY_LABELS[day]}
            </th>
          ))}
        </tr>
      </thead>
      <tbody>
        {periodRows(cells).map((period) => (
          <tr key={period} className="align-top">
            <th className={`border ${line} ${pad} text-left font-medium`}>{period}</th>
            {days.map((day) => (
              <td key={day} className={`border ${line} ${pad}`}>
                {cells
                  .filter((cell) => cell.weekday === day && cell.period_no === period)
                  .map((cell) => (
                    <div key={cell.id} className="break-words">
                      <div className="font-medium">{cell.title}</div>
                      {cell.detail && <div>{cell.detail}</div>}
                      <div>
                        {cell.start_time}–{cell.end_time}
                        {cell.room ? ` · ${cell.room}` : ""}
                        {cell.clashes > 0 ? " · Clash" : ""}
                      </div>
                    </div>
                  ))}
              </td>
            ))}
          </tr>
        ))}
      </tbody>
    </table>
  );
}
