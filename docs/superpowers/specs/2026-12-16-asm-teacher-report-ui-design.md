---
name: asm-teacher-report-ui
phase: v1 (wave 4, assessment stream; roadmap B4)
modules: [assessment (dashboard), scheduling (dashboard close-out control)]
status: approved
created: 2026-12-16
closed: null
approved: 2026-12-16 (owner; the rating of the student moves to asm-ratings)
---

## Goal

A teacher can write the report on a held lesson and see which lessons still need one.
The API has existed since asm-report-api (`GET`/`PUT assessment/sessions/<id>/report/`,
`GET assessment/reports-due/`), but no screen writes a report: a teacher-only viewer of
`/assessments` still sees the scaffold placeholder, and Home's "Needs a report" rows
(ana-report-panels) carry no action. This unit is dashboard only. It adds the report form,
with a zod schema that mirrors the backend's Pydantic schema v1. It opens the form from the
close-out control's **Delivered** choice. It adds a Reports due list to `/assessments` and
the write link to Home's rows. Everything is in English and Arabic.

## Decisions this spec rests on

| Id | Answer used here |
| --- | --- |
| `asm-d-report-content` | Option 2 (asm-module-foundation spec). The form edits schema v1 exactly: `covered` (required), `next_plan`, `homework`, `passage {surah, from_ayah, to_ayah}`, `focus`. |
| `asm-d-report-mandatory` | Option 2, prompted but optional (asm-report-api spec). Reports due is the prompt, and nothing blocks on a report. The form has a "Not now" exit. |
| `dec-quran-reference-source` | Option 2. A passage is a surah number and an ayah range, with no surah names and no Quran text. |
| `dec-lesson-outcomes` | The 7-day window. The client never computes it: the server's `may_write`, `may_edit` and `editable_until` decide. |
| `dec-cur-terminology` | A booked occurrence is a *session* in all copy. |

**A scope call for the owner: the rating of the student moves to asm-ratings.** The
programme summary puts "the rating of the student" in this form. That rating is a `Rating`
row, not report content (asm-module-foundation spec), and no rating route exists:
asm-report-api left "ratings and their endpoint" to asm-ratings, and the visibility rule
for ratings of students (`dec-student-rating-visibility`) is also listed under asm-ratings.
This unit is dashboard only and cannot add the route. So the form ships without a star
control, and asm-ratings adds its `RatingInput` (asm-ui-primitives) to this form along with
the endpoint. If the owner wants the rating in this unit, the unit gains a backend part and
grows to the size of a separate unit.

## User flow

1. **From close-out.** A teacher confirms **Delivered** in the close-out control, on a
   session card, in the To close list or in Home's agenda. The confirmation adds one line,
   "Next, you can write the session report." Once the server accepts the close, the app
   opens the form at `/assessments/reports/<sessionId>`. **Student absent** stays where it
   is, because that lesson cannot have a report.
2. **From Reports due.** On `/assessments`, a teacher sees "Reports due". The list shows
   the held lessons in their window with no report, oldest first. Each row shows the date,
   subject, student and "Report by <date>", and a **Write report** link to the same form.
   Home's "Needs a report" rows gain the same link.
3. **The form.** It has a heading, "Write session report" or "Edit session report", above
   the lesson's facts (date, subject, student) and "You can change it until <date>". The
   fields are:
   - **Covered**, a required textarea;
   - **Homework** and **Plan for next time**, optional textareas;
   - **Focus**, a select of the seven slugs plus "None";
   - **Passage (optional)**, a fieldset holding three whole-number inputs: surah, from
     ayah and to ayah.

   Every textarea has `maxLength=2000` and `dir="auto"`.
4. **Save.** The client checks the zod schema first. A blank Covered shows "This field is
   required." under the field, sets `aria-invalid`, focuses the first invalid field and
   sends no request. A partly filled passage, or one outside the surah, shows an error
   under the passage. A valid form is sent with `PUT`. On 200 the form switches to edit
   mode with a polite status, "Report saved", and the lesson leaves Reports due and Home's
   list. A second save replaces the report.
5. **Refusals from the server:**
   - 400 `validation_error`: the message is shown under the named field, or in a form
     alert when the field has no input;
   - 409 `conflict`: the server's sentence (for example "the window has passed") is shown
     in a form alert, and the report view is refetched, so the form turns read-only;
   - 403 or 404: the existing "This report isn't available" state;
   - a network error: an alert with the input kept.
6. **Who sees the form.** Only a viewer whose `GET` answers `may_write` or `may_edit` sees
   it. Everyone else on that URL gets today's read-only `ReportDetail`. That includes the
   student, the parent, staff, and the teacher once the window closes or when the lesson
   was not held. A lesson that is still `scheduled` shows "No report for this session yet",
   the same as today.
7. **Not now.** This link goes back to the previous page, or to `/assessments` when there
   is no previous page. The draft is not kept.
8. **Roles on `/assessments`.** A teacher only sees Reports due. A teacher who is also a
   student or a parent sees Reports due above their reports list. A student or parent with
   no teacher profile sees exactly what they see today.

## Data model delta

None. There is no backend change and no migration.

**ADR-0023, the four points.** Nothing new is stored. The form writes children's data,
free text about a child's lesson, through the existing `PUT`.
- **What:** the schema v1 fields, plus the lesson facts the teacher already sees in
  Reports due (date, subject, student name, deadline).
- **Why:** lesson continuity and family visibility (roadmap B4), unchanged.
- **How long:** unchanged. A report lives as long as its lesson. An unsent draft lives in
  the component's memory only: it is never written to `localStorage`, and leaving the page
  drops it.
- **Who sees:** the `asm-d-report-audience` rule, enforced by the server. The form is shown
  only on the server's flags.

**Expand/contract.** Not applicable: there is no API or schema change, and the client only
consumes shipped routes.

## API delta

None. The unit consumes these existing routes:
- `GET` and `PUT assessment/sessions/<id>/report/`;
- `GET assessment/reports-due/`;
- the close-out `POST`s, which are unchanged.

## Frontend

**Routes.** No new route, and `routeTree.gen.ts` does not change.
`/assessments/reports/$sessionId` already exists. Its page renders `ReportForm` when the
view allows a write, and `ReportDetail` otherwise. `/assessments` (`AssessmentsPage`) adds
`ReportsDueSection` for anyone with a teacher profile.

**Files** (`src/features/assessment/`):
- `schemas.ts` gains `reportFormSchema`, a zod schema imported from `@/lib/zod`, plus the
  `ReportDue` type.
- `quran.ts` (new) holds the 114 ayah counts. They are copied from backend `quran.py`, so
  the client can check a passage the way the server does.
- `api.ts` gains `saveReport` and `reportsDue`.
- `queries.ts` gains `useReportsDue` and `useSaveReport`. `reportsDueQueryKey` is
  `[...sessionsQueryKey, "reports-due"]`, so a close-out, which already invalidates
  `["sessions"]`, refreshes the list. A save puts the response into the report's cache and
  invalidates `["sessions"]` (Reports due and Home's teacher dashboard) and
  `["student-reports"]`.
- `components/ReportForm.tsx` and `components/ReportsDueSection.tsx` are new.

**Other changed files:**
- `CloseOutControl` (booking) navigates to the form after a confirmed Delivered, by path
  string only. Booking imports nothing from assessment. Its three mounts get this with no
  change of their own.
- `features/analytics/teacher/ReportsDue.tsx` gains the write link on each row.

**Form mechanics.** The form uses react-hook-form with `zodResolver`, `Field`, `Textarea`
(`surface="card"`), `Select` and `Input`, as the identity forms do. Messages come from the
global zod error map, so the schema carries no message of its own. The `validation`
catalogue gains two refine keys, `surahRange` and `ayahRange`, both added to
`REFINE_KEYS` in `src/lib/zod.ts`. The payload drops blank optional fields and an empty
passage, and sends `schema_version: 1` with whole numbers. The backend is strict and
refuses numbers sent as strings.

**States:**
- loading: a `Skeleton` with an sr-only spinner;
- empty: "No reports waiting";
- error: an `Alert` with a retry;
- success: the polite status;
- saving: the submit button is disabled.

**Links.** Each Write report link has a unique accessible name that begins with its
visible text, for example "Write report for Quran with <name>, <date>" (SC 2.5.3). Each
link is a target of at least 44px.

**Copy.** New keys go in the `assessment` catalogue, in EN and AR. One key goes in
`closeout` (`deliveredNext`) and one in `teacherDashboard` (the link). The two refine keys
go in `validation`. The focus labels already exist in `assessment`. The Arabic, the
religious terms included, is a draft until `hg-arabic-review`.

**Budget.** Everything new loads in route chunks. The entry chunk grows only by the
`closeout` line and the navigate call in `CloseOutControl`. The bundle-budget check must
pass unchanged.

**Styling.** Styles use tokens only and logical properties throughout. The target is WCAG
2.2 AA. The form reflows at 320px with no sideways scroll.

## Module boundaries

`assessment` (dashboard) owns the form, the list and the queries. It imports
`sessionsQueryKey` from `@/features/booking`, as analytics already does. Booking reaches
the form only by URL. There is no backend change, no event and no notice: notices belong
to asm-report-notices.

## Out of scope

- The rating of the student, and every rating route and control: asm-ratings (see above).
- A teacher's list of reports already filed. Once its row leaves Reports due, a filed
  report is reachable to edit only by its URL until the window closes. A teacher-facing
  report list was already left out by asm-report-views.
- Correcting a report after its window: asm-admin-oversight.
- Mounting the close-out control on the form page for a lesson that is not closed yet.
  The report view does not carry `may_complete`.
- Surah names, Quran text, autosaved drafts, and a character counter.
- Report notices and reminders: asm-report-notices.

## Test plan

**Unit tests (vitest, jsdom, jest-axe):**
- **`reportFormSchema`** mirrors `content.py` case by case:
  - Covered is required after trimming, and capped at 2,000 characters;
  - blank optional text is dropped;
  - a passage that is wholly blank is absent;
  - a partly filled passage is refused;
  - surah 0 and 115 are refused;
  - `from > to` is refused;
  - a `to` past the surah's count is refused, for example 1:8 against 1:7;
  - every focus slug is accepted and any other value is refused.

  `quran.ts` has 114 entries summing to 6,236, the backend's own check.
- **`ReportForm`:**
  - write and edit modes;
  - a blank Covered sends no request and focuses the field;
  - the payload drops blank optional fields;
  - a 400 lands under its field;
  - a 409 shows the server's sentence, refetches and turns the form read-only;
  - a viewer without the flags gets `ReportDetail`;
  - axe passes in both directions.
- **`ReportsDueSection`:** the rows with their link names, the empty, error and retry
  states, and that a save invalidates the list.
- **`AssessmentsPage`** covers each role combination: teacher only, teacher and parent, and
  student only, the last unchanged.
- **`CloseOutControl`:** navigation happens after Delivered only, never after Student
  absent or a refusal.
- **Home's `ReportsDue`:** the link and its name.
- **Locale parity** for the new keys, and the terminology test.

**e2e** (`dashboard/e2e/report-form.spec.ts`, serial, as `asmTeacher` on the `toClose`
lesson, which asm-e2e-fixtures assigns to this unit):
1. Close `toClose` as Delivered from the To close list. The app lands on its form. Reports
   due on `/assessments` lists the lesson with a Write report link, and the link opens the
   same form.
2. **A missing field is refused.** A blank Covered shows the field error and sends no
   `PUT`. A direct `PUT` without `covered` gets 400 `validation_error` naming `covered`,
   which proves the server's refusal behind the mirror.
3. **A filed report persists and leaves Reports due.** Fill the form and save it (a real
   `PUT` with CSRF across the app./api. boundary). After a reload the form holds the saved
   text, and `/assessments` no longer lists the lesson. The positive control is the
   lesson's row seen in flow 1.
4. **RTL.** The form in Arabic at 320px, in both themes: `dir="rtl"`, no sideways scroll,
   axe clean (asserting that `color-contrast` ran), and every control at least 24x24.

Retry-safe: a retry that finds `toClose` already closed, or already reported, skips the
step it already did. `/assessments` as `asmTeacher` joins `e2e/routes/assessment.ts`, so
the Arabic, reflow and target-size sweeps see Reports due. The detail route stays in
`NOT_SWEPT`, and its reason names flow 4. `close-out.spec.ts` flow 1 now expects the form
after Delivered, then reloads `/schedule` as before. The time budget is about 40 s.

**Not covered by e2e:**
- the 409 path, which a unit test covers with a mocked response, because the e2e window
  cannot be made to pass;
- Safari and iOS, because this project has no Apple device;
- the Arabic wording (`hg-arabic-review`);
- a real phone (`hg-phone-pass`).

The last two are owed at the owner's final pass and do not block the build.

**Staging (D9).** After deploy, the conductor runs the click-through on the
`pool.asm-teacher-report-ui.*` accounts (`hg-staging-accounts`, satisfied 2026-12-16).

## Open questions

One for the owner, carried by this approval: whether the rating of the student may move to
asm-ratings, as described above.
