# GRADING

Version 0.1 · Phase 3 rules from the owner's answers and the school's sample admit card and mark sheet (D-101 to D-108). All values are settings unless stated. Use fake student names in tests and docs; never real children's data. Features follow the school's needs; the wording and design are our own (AGENT.md).

## 1. Settings (Settings > Academics, Owner and Manager)

| Setting | Options | Default |
|---|---|---|
| Result shows | Percentage and division / Grade and CGPA / Both | Both |
| Overall grade from | CGPA / Overall percentage | CGPA |
| Combine theory and practical for pass | off / on | off |
| Rank scope | Class (all sections) / Section | Class |
| Rank order | Pass, then Fail, then Absent / Pass and Fail together, then Absent / Everyone together | Pass, then Fail, then Absent |
| Yearly result | Terminal-wise only / Yearly with weightage / Yearly without weightage | Yearly with weightage |
| Attendance box on marksheet | Automatic / Entered by class teacher / Hidden | Automatic |
| Extra marks components | Discipline, Homework, Attendance, Handwriting, Presentation (each on or off) | all off |
| Symbol number pattern | token builder (section 6) | see section 6 |

Changing a setting affects only results calculated from then on; a published result keeps its numbers until it is unpublished and published again.

## 2. Grading bands (editable table: Min %, Max %, Grade, Grade point, Division, Remark)

Bands must be contiguous and cover 0 to 100. Defaults:

| Min | Max | Grade | GP | Division | Remark |
|---|---|---|---|---|---|
| 90 | 100 | A+ | 4.0 | Distinction | Outstanding |
| 80 | 89.99 | A | 3.6 | Distinction | Excellent |
| 70 | 79.99 | B+ | 3.2 | First Division | Very Good |
| 60 | 69.99 | B | 2.8 | First Division | Good |
| 50 | 59.99 | C+ | 2.4 | Second Division | Satisfactory |
| 45 | 49.99 | C | 2.0 | Second Division | Acceptable |
| 40 | 44.99 | C | 2.0 | Third Division | Acceptable |
| 0 | 39.99 | NG | 0.0 | Fail | Not Graded |

## 3. Calculation rules

1. **Marks** have decimals (0.5 steps are common, e.g. 97.5); store as numeric(6,2). Money rules (paisa) do not apply.
2. **Subject row** = one subject of the class (an oral or practical-only paper is its own subject row, e.g. "English Oral"). Each row has full marks and pass marks per component (Theory, Practical, Internal, and any extra component switched on), and **one credit-hour value**.
3. **Pass marks are set when the exam is created** (Marks Setup per exam and subject, defaulting from the class subject), and results use them. Default: every component must reach its own pass mark; if "Combine theory and practical" is on, the two are added and the subject passes when the combined total reaches the combined pass mark. Each component's own grade still prints.
4. **Subject percentage** = obtained / full x 100 over all components that count (extra components count when switched on). Subject grade and grade point come from the band of that percentage. A subject passes or fails by rule 3, not by its band.
5. **Total** = sum of obtained; **full total** = sum of full marks; **percentage** = total / full total x 100, round half up to 2 decimals.
6. **CGPA** = sum(grade point x credit hours) / sum(credit hours), round half up to 2 decimals.
7. **Overall grade:** from CGPA, the band with the highest grade point that is not above the CGPA (CGPA 3.90 gives A; only 4.00 gives A+). If the setting is "Overall percentage", use the percentage band.
8. **Division** comes from the band of the overall percentage. A failed student shows Fail.
9. **Result** = PASS only when every subject passes. A student marked absent in any paper has result FAIL (printed as Absent) in the rank group "Absent".
10. **Highest (reference)** per subject = the highest obtained by any student of the class in that exam, absent students ignored. It is printed for reference and is not part of the student's score.
11. **Rank** by percentage within the rank scope. Equal percentages share a rank and the next rank is skipped (1, 2, 2, 4). The rank order setting decides the groups: "Pass, then Fail, then Absent" ranks all passed students first, then failed, then absent, numbering continuing across groups; "Pass and Fail together" ranks everyone who sat every paper by marks, absent last; "Everyone together" counts a missed paper as zero.
12. **Terminal-wise result** per exam. **Yearly result** over the year's terminals: with weightage = each exam's weightage (D-055) applied to its percentages per subject and overall, weights normalised to 100; without weightage = total obtained over total full marks across the exams. Grades, CGPA, division, result and rank then follow rules 4 to 11 on the yearly figures.

## 4. Worked example (fake student, use as the T3.5 test)

Class PG, one exam. Rows: subject, credit hours, full marks, obtained.
English 5.0, 100, 96 · English Oral 5.0, 50, 49 · Nepali 5.0, 100, 81 · Nepali Oral 5.0, 50, 49 · Mathematics 5.0, 100, 97.5 · Mathematics Oral 5.0, 50, 40 · Drawing 5.0, 50, 45 · Rhymes 4.0, 50, 48.
Expected: full total 550, total 505.5, percentage 91.91, subject GPs 4.0, 4.0, 3.6, 4.0, 4.0, 3.6, 4.0, 4.0, credit hours 39.0, CGPA 3.90, overall grade A (from CGPA), division Distinction, result PASS.

## 5. Marksheet and admit card (A4, our own design)

**Marksheet (A4 portrait, one student per page, class set printable in batch):** school header (name, address, phone, estd, registration no., IEMIS no. from the school profile), academic year, title, exam name; student full name, class and section, roll, symbol no., date of birth (BS), exam period (BS); table: S.N., subject, credit hours, full marks (theory, practical, total), marks obtained (theory, practical, total), percentage, grade, grade point, highest (reference); grand total row; result box: result, grade, CGPA, division, percentage, rank; grading scale table; attendance box (working days, present days, absent days, percentage); issued date (BS); class teacher and principal signature lines (principal signature image from settings). Extra components appear as extra columns only when switched on. The student's name is the one full name on the student record, on every document.

**Admit card (several per A4):** school header, exam name and academic year, student full name, symbol no., class and section, roll no., instruction text (setting), principal signature. Optional via Configure: photo, exam routine.

## 6. Symbol number

Generated per student per exam when roll numbers are fixed (T3.3), unique within the exam, editable by hand. The pattern is built in Number Series from tokens: academic year (last 3 digits), exam start month (2), exam start day (2), class code (2, new field on the class), roll number (n digits), running serial (n digits), plus fixed text. The school's sample looks like year + month + day + class code + roll; the default pattern is that, and the school confirms it before T3.3.

## 7. Attendance box

Automatic: working, present and absent days from the student attendance records between the term start and the exam end (or year to date, setting). Entered: the class teacher types the numbers. Hidden: the box is not printed. Percentage = present / working x 100.
