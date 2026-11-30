import { adToBs, formatBs } from "@/lib/dates-bs";
import { componentLabel } from "@/modules/grading/settings";
import type { MarksheetBatch, MarksheetStudent } from "@/modules/results/marksheet";
import { fixed2, marksText } from "@/modules/results/schemas";

/** Component columns in print order (GRADING §5). */
export const MARKSHEET_ORDER = [
  "theory",
  "practical",
  "internal",
  "discipline",
  "homework",
  "attendance",
  "handwriting",
  "presentation",
];
const bs = (ad: string | null | undefined) => (ad ? formatBs(adToBs(ad), "D MMMM YYYY") : "—");

/**
 * One A4 marksheet or report card (GRADING §5, D-114) from a PUBLISHED result as stored;
 * nothing is calculated here. Used by the staff print (T3.6) and the portal (T5.3).
 */
export function MarksheetSheet({
  batch,
  student,
  columns,
  signature,
  estd,
}: {
  batch: MarksheetBatch;
  student: MarksheetStudent;
  columns: string[];
  signature: string | null;
  estd: string | null;
}) {
  const yearly = batch.publication.kind === "year";
  const showPct = batch.settings.result_display !== "grade";
  const showGrade = batch.settings.result_display !== "percentage";
  const cell = "border border-ink px-1 py-0.5";
  const of = (subject: MarksheetStudent["subjects"][number], component: string) =>
    subject.components.find((row) => row.component === component);
  return (
    <section className="mb-6 flex flex-col gap-3 border border-line-strong p-5 text-xs print:mb-0 print:break-after-page print:border-0 print:p-0">
      <header className="text-center">
        <p className="text-lg font-semibold">{batch.school.name}</p>
        {batch.school.address && <p>{batch.school.address}</p>}
        <p>
          {[
            batch.school.phone && `Phone: ${batch.school.phone}`,
            batch.school.registration_no && `Reg. no.: ${batch.school.registration_no}`,
            batch.school.school_code && `IEMIS no.: ${batch.school.school_code}`,
            estd && `Estd. ${estd}`,
          ]
            .filter(Boolean)
            .join(" · ")}
        </p>
        <p className="mt-1 text-sm font-semibold">
          {yearly ? "Report Card" : "Marksheet"} · Academic year {batch.year_label}
        </p>
        <p className="font-medium">
          {yearly
            ? `Yearly result (${batch.publication.exams.map((exam) => exam.name).join(", ")})`
            : batch.exam?.name}
        </p>
      </header>

      <dl className="grid grid-cols-4 gap-x-2 gap-y-1">
        <dt className="text-ink-muted">Student name</dt>
        <dd className="col-span-3 font-semibold">{student.full_name}</dd>
        <dt className="text-ink-muted">Class and section</dt>
        <dd>
          {batch.class_name}
          {student.section_name ? ` · ${student.section_name}` : ""}
        </dd>
        <dt className="text-ink-muted">Roll no.</dt>
        <dd>{student.roll_no ?? "—"}</dd>
        {batch.settings.show_symbol && !yearly && (
          <>
            <dt className="text-ink-muted">Symbol no.</dt>
            <dd>{student.symbol_no ?? "—"}</dd>
          </>
        )}
        <dt className="text-ink-muted">Date of birth</dt>
        <dd>{bs(student.date_of_birth)}</dd>
        {!yearly && batch.exam && (
          <>
            <dt className="text-ink-muted">Exam period</dt>
            <dd className="col-span-3">
              {bs(batch.exam.start_date)} – {bs(batch.exam.end_date)}
            </dd>
          </>
        )}
      </dl>

      <table className="w-full border-collapse text-center">
        <thead>
          <tr>
            <th rowSpan={2} className={cell}>
              S.N.
            </th>
            <th rowSpan={2} className={`${cell} text-left`}>
              Subject
            </th>
            <th rowSpan={2} className={cell}>
              Credit hours
            </th>
            <th colSpan={columns.length + 1} className={cell}>
              Full marks
            </th>
            <th colSpan={columns.length + 1} className={cell}>
              Marks obtained
            </th>
            {showPct && (
              <th rowSpan={2} className={cell}>
                %
              </th>
            )}
            {showGrade && (
              <th rowSpan={2} className={cell}>
                Grade
              </th>
            )}
            {showGrade && (
              <th rowSpan={2} className={cell}>
                GP
              </th>
            )}
            <th rowSpan={2} className={cell}>
              Highest
            </th>
            <th rowSpan={2} className={cell}>
              Remarks
            </th>
          </tr>
          <tr>
            {[0, 1].map((group) => (
              <FragmentHeads key={group} columns={columns} cell={cell} />
            ))}
          </tr>
        </thead>
        <tbody>
          {student.subjects.map((subject, index) => (
            <tr key={subject.class_subject_id}>
              <td className={cell}>{index + 1}</td>
              <td className={`${cell} text-left`}>{subject.subject_name}</td>
              <td className={cell}>{marksText(subject.credit_hours)}</td>
              {columns.map((component) => (
                <td key={`f-${component}`} className={cell}>
                  {marksText(of(subject, component)?.full_marks)}
                </td>
              ))}
              <td className={cell}>{marksText(subject.full_marks)}</td>
              {columns.map((component) => {
                const part = of(subject, component);
                return (
                  <td key={`o-${component}`} className={cell}>
                    {part ? (part.absent ? "Abs" : marksText(part.obtained)) : "—"}
                    {part?.grade && showGrade ? ` (${part.grade})` : ""}
                  </td>
                );
              })}
              <td className={cell}>{subject.absent ? "Abs" : marksText(subject.obtained)}</td>
              {showPct && <td className={cell}>{fixed2(subject.percentage)}</td>}
              {showGrade && <td className={cell}>{subject.grade ?? "—"}</td>}
              {showGrade && <td className={cell}>{fixed2(subject.grade_point)}</td>}
              <td className={cell}>{marksText(subject.highest)}</td>
              <td className={cell}>
                {subject.passed ? (subject.remark ?? "") : subject.absent ? "Absent" : "Not passed"}
              </td>
            </tr>
          ))}
          <tr className="font-semibold">
            <td colSpan={3 + columns.length} className={`${cell} text-right`}>
              Grand total
            </td>
            <td className={cell}>{marksText(student.full_total)}</td>
            <td colSpan={columns.length} className={cell} />
            <td className={cell}>{marksText(student.total)}</td>
            {showPct && <td className={cell}>{fixed2(student.percentage)}</td>}
            <td colSpan={(showGrade ? 2 : 0) + 2} className={cell} />
          </tr>
        </tbody>
      </table>

      <div className="grid grid-cols-2 gap-3">
        <table className="w-full border-collapse">
          <caption className="text-left font-semibold">Result</caption>
          <tbody>
            <Row
              cell={cell}
              label="Result"
              value={student.result === "ABSENT" ? "Absent" : student.result}
            />
            {showGrade && <Row cell={cell} label="Grade" value={student.grade ?? "—"} />}
            {showGrade && <Row cell={cell} label="CGPA" value={fixed2(student.cgpa)} />}
            {showPct && <Row cell={cell} label="Division" value={student.division ?? "—"} />}
            {showPct && <Row cell={cell} label="Percentage" value={fixed2(student.percentage)} />}
            {batch.settings.show_rank && (
              <Row
                cell={cell}
                label="Rank"
                value={student.rank === null ? "—" : String(student.rank)}
              />
            )}
          </tbody>
        </table>
        <table className="w-full border-collapse text-center">
          <caption className="text-left font-semibold">Grading scale</caption>
          <thead>
            <tr>
              <th className={cell}>%</th>
              <th className={cell}>Grade</th>
              <th className={cell}>GP</th>
              <th className={cell}>Division</th>
            </tr>
          </thead>
          <tbody>
            {batch.bands.map((band) => (
              <tr key={`${band.min_percent}`}>
                <td className={cell}>
                  {marksText(band.min_percent)}–{marksText(band.max_percent)}
                </td>
                <td className={cell}>{band.grade}</td>
                <td className={cell}>{fixed2(band.grade_point)}</td>
                <td className={cell}>{band.division}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      {batch.settings.attendance_box !== "hidden" && (
        <table className="w-1/2 border-collapse text-center">
          <caption className="text-left font-semibold">Attendance</caption>
          <thead>
            <tr>
              <th className={cell}>Working days</th>
              <th className={cell}>Present days</th>
              <th className={cell}>Absent days</th>
              <th className={cell}>%</th>
            </tr>
          </thead>
          <tbody>
            <tr>
              <td className={cell}>{student.attendance?.working_days ?? "—"}</td>
              <td className={cell}>{student.attendance?.present_days ?? "—"}</td>
              <td className={cell}>{student.attendance?.absent_days ?? "—"}</td>
              <td className={cell}>{fixed2(student.attendance?.percentage)}</td>
            </tr>
          </tbody>
        </table>
      )}

      <footer className="mt-auto flex items-end justify-between gap-4 pt-8">
        <p>Issued on: {bs(batch.issued_on)}</p>
        <div className="flex w-40 flex-col items-center gap-1">
          <span className="h-10" />
          <span className="w-full border-t border-ink pt-1 text-center">Class teacher</span>
        </div>
        <div className="flex w-40 flex-col items-center gap-1">
          {signature ? (
            // eslint-disable-next-line @next/next/no-img-element -- signed URL from private storage
            <img src={signature} alt="Principal signature" className="h-10 object-contain" />
          ) : (
            <span className="h-10" />
          )}
          <span className="w-full border-t border-ink pt-1 text-center">
            {batch.school.principal_name ?? "Principal"}
          </span>
          <span className="text-ink-muted">
            {batch.school.principal_designation ?? "Principal"}
          </span>
        </div>
      </footer>
    </section>
  );
}

function FragmentHeads({ columns, cell }: { columns: string[]; cell: string }) {
  return (
    <>
      {columns.map((component) => (
        <th key={component} className={cell}>
          {componentLabel(component)}
        </th>
      ))}
      <th className={cell}>Total</th>
    </>
  );
}

function Row({ cell, label, value }: { cell: string; label: string; value: string }) {
  return (
    <tr>
      <th className={`${cell} text-left font-medium`}>{label}</th>
      <td className={cell}>{value}</td>
    </tr>
  );
}
