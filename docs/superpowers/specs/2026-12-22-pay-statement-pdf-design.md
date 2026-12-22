---
name: pay-statement-pdf
phase: v1 (wave 6, billing stream)
modules: [billing]
status: approved
created: 2026-12-22
closed: null
---

## Goal

Let a teacher download a PDF statement for each month they have been paid. `/earnings/<YYYY-MM>`
(`pay-earnings-dashboard`) already shows the month's sessions, adjustments and total; a teacher
has nothing to keep or file.

The owner decided the shape on 2026-12-22 (`dec-pay-statement`, option 1): an **informational**
statement, marked as not a tax document, in the teacher's own language, with each student shown as
**first name and initial**. The accountant's review (`hg-pay-tax-review`) is deferred with the
other legal items and does not block.

It puts money and children's names in a file that leaves kaleem, so the **owner approves this
spec** (`dec-spec-approval`). No real rate or amount appears here, in the plan, code or tests.

Read for this spec: backend `origin/main` 39f916d (`billing/payouts.py`, `billing/api/views.py`,
`platform/session_students.py`, `identity/services.py`, `Dockerfile`), dashboard `origin/main`
706100f (`EarningsMonthPage.tsx`, `lib/download.ts`, `e2e/earnings.spec.ts`).

## User flow

1. A teacher opens a **paid** month from Earnings. Under the status line is a **Download statement
   (PDF)** button with the text "For information only. Not a tax document."
2. The button shows it is working, then the browser saves `kaleem-statement-2026-11.pdf`.
3. An **approved** month that is not paid yet has no button: its statement does not exist yet.
4. Errors: a failure shows "We couldn't make the statement. Try again." next to the button; too
   many requests shows the existing "Too many requests" text. The page stays as it was.

### What the statement says

| Part | Content |
| --- | --- |
| Heading | "kaleem", "Earnings statement", the month, the teacher's name, "Paid on <date>" |
| Notice | "For information only. This is not an invoice, a payslip or a tax document." Under the heading and in the footer of every page |
| Sessions | One row each, in session order: date and time, student, what it was paid for (held, student absent, late cancellation, missed and taken back), amount |
| Adjustments | Amount and the reason staff wrote, or "Balance carried forward from <month>". Left out when there are none |
| Total | Sessions, adjustments, net, **amount paid**. A net below zero says 0 was paid and the balance moved to the next month |
| Footer | Page x of y, the date the file was made, the time zone the times are shown in |

It never carries: a student's full surname, a staff name, any internal id, a bank detail, an
address, a tax number, a legal entity name, or a statement number (a number reads as an invoice).

**Student names.** The given name plus the first letter of the last name: "Sara Khan" is
"Sara K.". The given name is the first word, or the first two when the first is a prefix that
cannot stand alone (`عبد`, `أبو`, `أم`, `Abd`, `Abdul`, `Abdel`, `Abu`, `Umm`): "عبد الرحمن محمد" is
"عبد الرحمن م.", not "عبد م.". A name with nothing after the given name is shown as it is. A line
whose student has no name any more (an erased account) says "Name not available".

**Language and zone.** `identity.services.get_recipient_locale`: the language saved on the account,
English if none was ever chosen (as for email), and the account's time zone. Switching language in
the dashboard saves it to the account, so the two normally agree.

**Formats.** Money is `USD 8.00`: the code, then the amount, Western digits, left to right in both
languages, computed from integer minor units. Dates use Django's localised formats.

## Data model delta

None. No migration. **The PDF is never stored**: it is made from the frozen payout on each request
and sent.

**Personal data (ADR-0023).**

- *What:* the teacher's name and pay, and a shortened name for each student they taught that month.
- *Who:* the teacher who was paid. They already see the student's **full** name on the same
  month's page; the file carries less.
- *Leaves kaleem:* yes. After the download kaleem cannot recall or correct the file. That is why
  the name is shortened, and it is the main thing the owner is approving.
- *How long:* kaleem keeps nothing new. A copy made after a student's account is erased no longer
  names them.
- The registry and the personal-data export do not change.

## API delta

`GET /api/v1/billing/me/payouts/<YYYY-MM>/statement/` returns `200 application/pdf` with
`Content-Disposition: attachment; filename="kaleem-statement-<YYYY-MM>.pdf"` and
`Cache-Control: no-store`.

| Case | Answer |
| --- | --- |
| Signed out | as every endpoint |
| No teacher profile (parent, student, staff) | 403 `permission_denied` |
| Not a **paid** month of this teacher: approved, draft, another teacher's, unknown or malformed | the same 404 `not_found`, naming no identifier |
| Over 30 an hour | 429 (scope `pay-statement`) |

The path names no teacher, so there is no way to ask for another person's statement. One log line
per file: user id, month, size. Never a name or an amount.

## Frontend

- Route: `/earnings/{-$period}`, unchanged; teachers only. `EarningsMonthPage` renders a new
  `StatementDownload` when `status` is `paid`. States: idle, working, failed, throttled.
- `payoutsApi.myStatement(period)` fetches a blob; `lib/download.ts` gains `saveBlob`, which
  `saveJson` then uses.
- New keys under `payouts.earnings.month.statement.*`, `en` and `ar`. Tokens only, RTL, target at
  least 24x24, `aria-busy` while working. All in lazy chunks; the bundle budget must stay green.
- Done = built, deployed to staging and verified in the browser.

## The PDF tool (ADR to be written in this unit)

**WeasyPrint**, in the API image, called in the request. Tried on 2026-12-22 with version 70.0 in
throwaway containers (Python 3.13 slim, and Ubuntu 24.04 as in CI):

- The output is tagged, declares its language, and was written in the `pdf/ua-1` variant. No
  PDF/UA validator was run.
- Arabic is shaped and laid out right to left, checked by eye on sample pages.
- 0.06 s for 8 rows, 0.6 s for 200, on the development machine. So no queue and no stored file.
- Cost: about 100 MB on a bare Python image, with three Debian packages. A process that has made
  a PDF used about 45 MB more memory. The import is therefore lazy.

What the trial found, and what the build must do about it:

1. **A font that fails to load is silent**: the page fell back to another font with no error. A
   test asserts the embedded font by name. The font is IBM Plex Sans Arabic (Regular and Bold,
   OFL), the dashboard's Arabic font, which also has Latin letters; it is committed to the backend.
2. **A mixed-direction name needs an explicit direction**: "Sara K." in an Arabic page printed as
   ".Sara K" until the element had `dir="ltr"`. The renderer sets `dir` from the name's own script.
3. **Copying some Arabic words out of the PDF swaps letters.** Words with a joined pair (`بر`,
   `لا`) read back out of order in `pdftotext`, though they look right. Turning the ligatures off
   fixed the text and broke the look of `لا`, so the look wins. How a screen reader reads these
   words was not tested. The month page carries the same facts as accessible HTML.
4. **pypdf could not read the text** of files made on the Debian image; `pdftotext` could. Tests use
   `pdftotext` (`poppler-utils`), in the dev image and CI only, never in production.
5. **A name in a script the fonts lack prints as empty boxes.** Seen with Chinese characters. Latin
   and Arabic names are covered. Fonts for every script are large, so this unit accepts the limit
   and records it in `ISSUES.md`.

**Control on what the renderer may load.** Staff-written reasons and people's names are
autoescaped, and the renderer's fetcher serves the two bundled font files and refuses every other
address, file or network. The statement has no image, so it decodes none, and the reason given
for the Pillow exception in ADR-0078 still holds.

## Module boundaries

**billing** owns it, in a new `billing/statements.py` re-exported from `billing.services`. It uses
the existing `teacher_payout_month` (which reads names through the `platform.session_students`
port) and `identity.services`. No import contract, event, beat entry or environment variable changes.

## Out of scope

- A tax document, invoice or self-billing; a statement number; legal entity details.
- A bilingual file, or a language picker.
- Statements for approved months, a yearly summary, staff downloading a teacher's statement.
- Emailing the file, or telling the teacher a month was paid.
- Storing or signing the file.

## Test plan

- **Names** (table): two and three words, one word, each prefix in both scripts, extra spaces,
  blank.
- **Content**, on the context the template gets and on the text read back with `pdftotext`: every
  part above; the notice on every page of a two-page file; a reversal is negative; a net below zero;
  a carried-forward balance; no adjustments; an erased student. The student's surname, the
  adjustment's author and every id are **absent**.
- **Arabic**: catalogue language is `ar`, the embedded font is IBM Plex, and known words without a
  joined pair are present. English when no language is saved. Times follow the account's zone.
- **Safety**: a reason containing HTML with an image address prints as text and fetches nothing;
  the fetcher refuses a network address and any other file.
- **API**: headers; 401, 403 for a parent, a student and staff; the same 404 body for approved,
  draft, unknown, malformed and another teacher's month; 429; query count constant at 1 and 50 lines.
- **Dashboard**: button only on a paid month; working, failed and throttled states; blob saved under
  the right name; axe; RTL.
- **e2e**: 2 flows, in the plan.
- **Not covered:** a PDF/UA validator, a screen reader, printing, a phone (`hg-phone-pass`), Safari
  and iOS (no Apple device here), and the Arabic wording (`hg-arabic-review`).

## Open questions

None open. **The owner approved this spec on 2026-12-22, as written, with every choice listed here:**

1. **Children's names in a file.** First name and initial, in a file kaleem cannot recall.
2. **The shortening rule**, including two-word given names, and a single name shown whole.
3. **Paid months only.** An approved month has no statement until staff mark it paid.
4. **Money shown:** each session's amount, adjustments, totals, amount paid and the date paid.
5. **Staff's adjustment reason is printed as written.** The teacher already sees it on screen, but
   staff could type a person's name into it.
6. **The notice wording** above, and "kaleem" as the only issuer: no legal entity, address, tax
   number or statement number until the tax review.
7. **Language and times** from the account: the saved language, English if none; the account's zone.
8. **Nothing is stored.** Each download is made fresh, so a later copy can lose an erased student's
   name; the amounts cannot change.
9. **No password prompt**, unlike the personal-data export. The page already shows the same facts.
10. **A new library in the API image** (WeasyPrint, about 100 MB).
11. **Names in some scripts** (Chinese, for example) print as empty boxes for now.
