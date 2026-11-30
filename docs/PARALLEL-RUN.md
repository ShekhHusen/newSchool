# Parallel run (T7.6)

Version 1.0 · D-144. One month in which the old software and SchoolFlow are both used for
every money entry, so SchoolFlow's figures are proven on the school's real work before the
old software stops.

## Before day 1

1. Training done and signed ([training/README.md](training/README.md)).
2. Cut-over done: openings as of the cut-off imported and every check OK
   (Administration > Cut-over, T7.3). The parallel month normally is the **first month
   after go-live** (Baisakh), so the openings are already in.
3. Print Test signed (T7.5); two Owners with two-factor (T7.4).

## Every working day

1. Every receipt, journal receipt and payment is entered in **both** systems the same day.
   SchoolFlow's receipt goes to the student; write SchoolFlow's receipt number in the old
   software's remark (or the other way round) so the two can be matched.
2. At the end of the day the Accountant opens **Administration > Parallel Run**, chooses
   the day and enters the old software's figures:
   - Student receipts: how many, and the total
   - Journal receipts: how many, and the total
   - Cash in hand at the end of the day
   - Each bank at the end of the day
   - Student dues (Student Receivable): at least at the **month end**
3. Every figure shows **Matches** or **Differs** with the difference. A difference is
   found the **same day**: compare the two systems' receipt lists (Reports > Receipt
   register in SchoolFlow), correct the system that is wrong (in SchoolFlow with Reverse
   or Adjust, never by deleting) and write what happened in the **Note**.
4. Close the Day Book in SchoolFlow.

## Every week

The Owner and the Accountant look at the **Last 31 days** list: every working day should be
**Matches**; a day **Differs** or **Incomplete** is cleared before the next week.

## Month end

- Dues generated in both systems; Student dues (Student Receivable) entered and matching.
- Salary run in both (or in SchoolFlow with the old payslips compared by hand).
- Trial balance in SchoolFlow: difference Rs. 0.00 and the reconciliation checks OK.

## Done (the old software can stop) when

- [ ] at least **20 working days** were entered;
- [ ] the **last 10 working days** in a row show **Matches** (or every difference has a note
      explaining a mistake in the old software);
- [ ] the month-end student dues match;
- [ ] the Owner and the Accountant sign below.

| Owner | Accountant | Date | Last day of the old software |
|---|---|---|---|
| | | | |
