# BS calendar (D-060, D-150, D-151)

SchoolFlow converts between BS (Bikram Sambat) and AD with its own month table. There is no date library at run time.

## The one data file

`src/lib/bs-calendar.json` has one row per BS year. Each row holds the year, its 12 month lengths (Baisakh to Chaitra), a `status` and the `sources` of the row.

- The app reads this file through `src/lib/dates-bs-data.ts` and `src/lib/dates-bs.ts`.
- The database has the same years in `bs_years` (start, end, `month_days`, `provisional`). `src/lib/tests/bs-calendar.test.ts` fails if any migration's row differs from the file.
- Range: **2000 Baisakh 1 (1943-04-14) to 2090 Chaitra end (2034-04-13)**. A date outside this range is refused with a clear message. It is never guessed.
- Checked on **2026-11-28**.

| Years | Status | Sources |
|---|---|---|
| 2000-2083 | verified | All five libraries below agree on every month, and 2083 matches the published calendar. These rows are unchanged since D-060. |
| 2084-2089 | **provisional** | nepali-date-converter, @sbmdkl/nepali-date-converter and bikram-sambat agree. englishtonepali.com shows the same lengths. |
| 2090 | **provisional** | Only those three libraries. englishtonepali.com stops at 2089. |

No official calendar is published yet for 2084 onwards (Nepal Panchang Nirnayak Samiti). meromiti.com marks those years "Not Published Yet". Two other libraries, @remotemerge/nepali-date-converter and nepali-datetime, disagree with the three above in every year 2084-2090. Their rows repeat earlier years (2084 = 2003, 2085 = 2000 and so on), so they were not used.

**Are the sources independent?** Not fully. The three agreeing libraries probably share an ancestor table, and englishtonepali.com is probably built on such a library (it stops at 2089, like the libraries). For 2084-2090 the data is the agreement of community libraries only. That is why those years are provisional.

### Sources

| Source | Where |
|---|---|
| nepali-date-converter 3.4.2 | npm; https://github.com/subeshb1/Nepali-Date |
| @sbmdkl/nepali-date-converter 2.0.5 | npm; https://github.com/sbmdkl/nepali-date-converter |
| bikram-sambat 1.8.1 | npm; https://github.com/medic/bikram-sambat |
| @remotemerge/nepali-date-converter 1.2.7 | npm (agrees for 2000-2083 only) |
| nepali-datetime 2.0.0 | npm; https://github.com/opensource-nepal/node-nepali-datetime (agrees for 2000-2083 only) |
| englishtonepali.com | https://www.englishtonepali.com/calendar-bs/2084 (year pages 2083-2089 read) |
| meromiti.com | https://meromiti.com/nepali-calendar/2084 (2083 matches; 2084 onwards "Not Published Yet") |
| hamropatro.com | https://hamropatro.com/en/date/2084-1-1 (Baisakh 1 anchors) |

The library tables were read as text. No package code was run.

### Anchors (Baisakh 1, from englishtonepali.com and hamropatro.com)

| BS year | 1 Baisakh (AD) |
|---|---|
| 2000 | 1943-04-14 |
| 2050 | 1993-04-13 |
| 2081 | 2024-04-13 |
| 2082 | 2025-04-14 |
| 2083 | 2026-04-14 |
| 2084 | 2027-04-14 |

Both sites agree on every row. The test checks each one.

### 2084-2090 (provisional)

| Year | Bai | Jes | Asa | Shr | Bha | Aso | Kar | Man | Pou | Mag | Fal | Cha | Days | 1 Baisakh |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2084 | 31 | 31 | 32 | 31 | 31 | 30 | 30 | 30 | 29 | 30 | 30 | 30 | 365 | 2027-04-14 |
| 2085 | 31 | 32 | 31 | 32 | 30 | 31 | 30 | 30 | 29 | 30 | 30 | 30 | 366 | 2028-04-13 |
| 2086 | 30 | 32 | 31 | 32 | 31 | 30 | 30 | 30 | 29 | 30 | 30 | 30 | 365 | 2029-04-14 |
| 2087 | 31 | 31 | 32 | 31 | 31 | 31 | 30 | 30 | 29 | 30 | 30 | 30 | 366 | 2030-04-14 |
| 2088 | 30 | 31 | 32 | 32 | 30 | 31 | 30 | 30 | 29 | 30 | 30 | 30 | 365 | 2031-04-15 |
| 2089 | 30 | 32 | 31 | 32 | 31 | 30 | 30 | 30 | 29 | 30 | 30 | 30 | 365 | 2032-04-14 |
| 2090 | 30 | 32 | 31 | 32 | 31 | 30 | 30 | 30 | 29 | 30 | 30 | 30 | 365 | 2033-04-14 |

## Provisional years in the app

The app shows a short note wherever a provisional year is used: "This year's calendar is provisional. Check it against the official calendar." The note appears on:

- every BS date field (under the date),
- Organization > years (the year row),
- Year-End (the "next year" check),
- New-Year Setup (the "To year").

A school's **Owner** confirms a provisional year against the official calendar:

1. Open Administration > Cut-over > **BS <year> calendar** > **Confirm BS <year> month lengths**.
2. Confirm the popup: "I checked BS <year> month lengths against the official calendar".

The confirmation saves the Owner's name, the date and the 12 lengths (`bs_year_confirmations`), and writes an audit row with the same snapshot. For that school the year is then no longer provisional, so the notes go and the cut-over check becomes OK.

A confirmation counts only while the stored month lengths are the ones that were confirmed. If the lengths change, the year is provisional again and must be confirmed again.

Cut-over readiness puts a **Problem** on a provisional go-live year until the Owner confirms it.

## When the official calendar is published

**The year has not started yet and no record uses it.** This is the usual case: confirm the year before it starts. Then:

1. Put the official month lengths in `src/lib/bs-calendar.json`, set `status: "verified"` and write the source.
2. Add a new migration that updates `bs_years` (`month_days`, the year's end, and the start and end of every later year) and sets `provisional = false`.
3. Run the tests.

**The year is already in use and a length differs.** Follow the procedure in D-151. Stored AD dates keep their day, but BS labels shift, and month periods (dues, bills, salary runs) need care.

## Adding a year after 2090

Add its row from the official calendar to `src/lib/bs-calendar.json` and add a migration with its `bs_years` row. The tests then check every month, the round trip and that the migrations match the file.
