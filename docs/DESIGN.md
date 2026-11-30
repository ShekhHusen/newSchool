# DESIGN

Version 0.2 · UI rules for SchoolFlow. Original design (D-019). English only (D-025).

## 1. Principles

1. **Lean.** Small type, tight spacing, no decoration. Show only what the task needs.
2. **Headings and paragraphs only where important.** No subtitles, banners or explanatory paragraphs by default. Helper text only for fields that are not obvious. Empty states are one line.
3. **No unnecessary bold.** Regular weight almost everywhere (see §3).
4. **Three sizes done well:** large (office PC), medium (tablet or small laptop), phone (teachers).
5. **Feels good to use:** quick, no layout jumps, keyboard friendly, sensible defaults, remembers your last class and month.
6. **Safe:** every delete, reverse, salary verify, dues generation and year-end step asks for confirmation that states what will happen.
7. **Light and fast** on old PCs (Chrome 109). Tailwind 3.4 only; no `:has()`, container queries, `color-mix()`, `oklch()`, native nesting.

## 2. One theme file (D-031)

Everything visual comes from `src/styles/theme.css`. Change a value there and the whole app changes. No hex colours, `rgb()` values, font names or pixel font sizes anywhere else (a test fails the build if found). Tailwind's config only reads these variables.

**Maximum three colours** (tints and shades of the same colour are allowed; white is part of Neutral):

| Colour | Used for |
|---|---|
| Primary | brand, buttons, links, active menu, focus |
| Neutral | text, borders, backgrounds, tables, disabled |
| Alert | errors, destructive actions, negative amounts, overdue |

Success and warning use Primary or Neutral plus an icon and text, never a fourth colour.

```css
:root {
  /* the only three colours: edit these */
  --primary-h: 214; --primary-s: 60%; --primary-l: 36%;
  --neutral-h: 215; --neutral-s: 14%; --neutral-l: 28%;
  --alert-h:   2;   --alert-s:   60%; --alert-l:   45%;

  /* derived tints, same hue (explicit, no color-mix) */
  --primary:        hsl(var(--primary-h) var(--primary-s) var(--primary-l));
  --primary-soft:   hsl(var(--primary-h) var(--primary-s) 95%);
  --text:           hsl(var(--neutral-h) var(--neutral-s) 16%);
  --text-muted:     hsl(var(--neutral-h) var(--neutral-s) 42%);
  --border:         hsl(var(--neutral-h) var(--neutral-s) 88%);
  --bg:             hsl(var(--neutral-h) var(--neutral-s) 97%);
  --surface:        #fff;                     /* the only literal; part of Neutral */
  --alert:          hsl(var(--alert-h) var(--alert-s) var(--alert-l));
  --alert-soft:     hsl(var(--alert-h) var(--alert-s) 96%);

  /* one font family; self-hosted Latin subset; system fallback */
  --font-ui: "Inter", system-ui, "Segoe UI", Roboto, Arial, sans-serif;

  --text-xs: 12px; --text-sm: 13px; --text-base: 14px; --text-lg: 16px; --text-xl: 18px;
  --weight-normal: 400; --weight-medium: 500; --weight-strong: 600;
  --radius: 6px; --space-1: 4px; --space-2: 8px; --space-3: 12px; --space-4: 16px; --space-6: 24px;
  --row-h: 36px;  --tap-h: 44px;
}
```

**Typography:** one font family for everything, self-hosted (no external font CDN because the internet is unstable). Body 14 px, tables 13 px, small labels 12 px, page title 18 px.
**Weights:** 400 by default. 500 for form labels, buttons, table headers. 600 only for the page title and money totals. Nothing else is bold.
**Prints** use the same font; reports may use a slightly larger base size (11–12 pt) set in the print stylesheet, still from the theme.

## 3. Layout for three sizes

| Size | Width | Layout |
|---|---|---|
| Large | 1024 px and up | fixed left sidebar, top bar, full tables |
| Medium | 640–1023 px | collapsible sidebar (icons), tables hide low-priority columns |
| Phone | below 640 px | top bar with drawer menu, bottom bar of 3–4 shortcuts, tables become cards, single-column forms, 44 px tap targets |

- Sidebar groups follow PRD §4.1 and show only what the role may use. "Updated soon" items carry a small "Soon" tag.
- Top bar: school name, today's BS date, connection indicator, user menu.
- Teacher phone shortcuts: Attendance, My Attendance, My Account.

## 4. Components (T0.4)

Button · Input, Select, Textarea, Checkbox · **MoneyInput** (rupees in, paisa out) · **BSDatePicker** (English month names) · **DataTable** (always server-paged with a pager, sort, search, sticky header; cards on phone) · **ReportToolbar** · **ConfigureFields** · **AsyncSelect** · Badge · Modal · **ConfirmDialog** · Toast · EmptyState · Skeleton · Tabs · **ComingSoon** · PrintLayout.

Rules:
- Forms show errors beside the field; Enter submits, Esc closes a dialog, Tab order follows reading order.
- Every list has loading, empty and error states; money columns are right-aligned with tabular numerals.
- Create or edit uses a modal or page form, then a short toast ("Saved"). **Delete, reverse, adjust, verify and run actions use ConfirmDialog** with a summary (for example "Reverse receipt SR-2083-000124, Rs. 3,000, Ram Shrestha?") and a required reason where the PRD asks for one.
- Leaving a form with unsaved changes asks first.
- Disabled buttons say why on hover or in a short line.

## 5. Key screens

- **Attendance (teacher, phone):** own class preselected; today's BS date; one row per student with a large Present/Absent toggle; sticky "Mark all present" and "Save"; counts at the top; result line "Saved: 38 present, 2 absent".
- **Fee collection (accountant, desktop):** search by student number or name; dues list with oldest preselected; discount and reason; payment mode (cash or choose a bank); one confirm, then print. Fully keyboard operable.
- **Journal receipt:** payer name, head, purpose, amount, mode.
- **Day Book and day closing:** date, sections as in PRD §8, closing panel with expected and counted cash and each bank; difference note.
- **Salary run:** month selector; table of payable days, gross, deductions, advance, net; flags for unmarked days; status Draft, Verified, Paid; Verify opens a confirmation.
- **Inventory:** items with size variants, stock count, ledger; create/edit in a modal; delete with confirmation or archive when used.
- **Dashboard:** role-based small cards; no marketing text.
- **Updated soon:** icon, module name, one line, link back.

- **Entry screens:** a small Configure button (icon and word) at the top right opens the field list (D-045). Hidden fields disappear at once after save.
- **Report toolbar:** one compact row: preset buttons (Today, Yesterday, This month, Previous month, Q1-Q4, Year), custom range, search, then the table with the pager at the bottom (rows per page, page x of y, total). On phones the presets become a select.
- **Attendance status:** Status column opens a small popup (Present/Absent/Leave); Absent and Leave show a remarks box; the main Mark all present button stays.

## 6. Printing (A4 laser printer only)

- Receipts (student and journal): A4 with one or two copies per page (office and payer), cut line, copy label; setting chooses.
- Day Book, registers, ledgers: A4 portrait or landscape for wide tables. Report card, marksheet, certificates, payslip: A4 portrait.
- Header from settings (logo, school name, address, registration/PAN), document title, BS and AD date. Black on white, no menus; rows never split across pages.
- Reversed receipts print REVERSED. All print text is English.

## 7. Feel

Instant feedback (buttons show progress within 100 ms), skeletons instead of blocking spinners, transitions of 100–150 ms only (respect reduced motion), no layout shift, defaults that save clicks (current BS month, last used class), and clear online/offline state (§8).

## 8. Connection states (unstable internet)

- Top bar indicator: Online (subtle), Offline (Neutral dark line with an icon, D-067: "No internet. Attendance is saved on this device."), Syncing, N pending.
- Pending Sync screen: saved-but-unsent items with status, "Sync now", conflict reasons.
- Money actions offline are disabled: "Needs internet. Nothing was recorded."
- A failed submit keeps typed values: "Could not save. Your data is kept. Try again."
- Logout with unsynced items warns first. Saved states are explicit: "Saved on this device" vs "Saved to server".

## 9. Quality bar

A screen is done when it works at 360, 768 and 1366 px in Chrome 109, has loading/empty/error states, uses only theme tokens, shows real data from the backend, and has no console errors.

## 10. Year-end reminders

- **Banner** under the top bar for Owner, Manager and Accountant from 15 days before the year ends: "Fiscal year ends in 12 days. 5 items pending." Normal colours until the last 3 days, then the Alert colour. After the year ends: "Old year still open. Close it after pending bills are in." until the close.
- **Popup (Modal, never blocking):** title "Before the year ends"; a short checklist of only the items for this user's role, each row with a pending count and a link; buttons "Open checklist" and "Remind me tomorrow". Everything done: one line "All set" and, for Accountant and Owner, a "Go to fiscal close" button.
- Shows on the first login of each day in the window and at every login in the last 3 days; it can always be closed and daily work continues.
- Teachers see only a one-line banner when their own class has unmarked attendance days.
- Uses theme tokens only; no new colours.

## 11. Login screens

- **Login:** school logo and name, one field "Username or email", one "Password" with show/hide, a "Sign in" button, and a small "Forgot password?" link. No year selector, no marketing text. Errors are one line and the same for every wrong input.
- **First login:** a single "Set your password" form (new password, confirm) with the rules shown inline. Nothing else is reachable until it is done.
- **Forgot password:** one field and a neutral message "If this account has an email, a link was sent. Otherwise ask the Owner."
- **Locked account:** "Too many attempts. Try again in 15 minutes or ask the Owner."
- **Owner two-factor:** a code field after the password; enrolment shows the QR once with a short instruction.
- **Temporary password dialog (Owner):** shows the password once with a Copy button and the line "The user must change it at first login."

