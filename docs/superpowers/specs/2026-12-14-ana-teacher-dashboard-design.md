---
name: ana-teacher-dashboard
phase: v1 (wave 4, ana stream)
modules: [analytics, home (dashboard), booking (dashboard, type only)]
status: approved (owner, 2026-12-14; the three readings below approved as proposed)
created: 2026-12-14
closed: null
---

## Goal

Give a teacher a working view of their teaching on Home: **today's lessons**, a **strip of
the next seven days** with a lesson count for each, and **how many lessons they still have to
close**. Today's agenda carries the close-out control, so a lesson can be closed where the
teacher sees it.

Today (backend `origin/main` 7790060, dashboard `origin/main` 62f1dff), Home's Teaching
section shows only the To close list (`features/home/TeacherToClose.tsx`, from
`pay-lesson-completion`), and `/schedule` shows upcoming lessons only: `GET sessions/` drops a
lesson at its end (`services.upcoming_sessions`). Nothing shows a teacher their day as a whole,
or their week.

Decisions applied:
- **`ana-dec-dashboard-placement`**, answered 2026-11-22 with the recommended option: the
  dashboard is the Teaching section's `Panel` on Home (`features/home/sections.ts`). No new
  route. This unit replaces the To close Panel, as the `pay-lesson-completion` spec planned.
- **`dec-lesson-outcomes`**: the close-out window and outcomes are unchanged. The agenda
  mounts the existing `CloseOutControl`, gated only on the server's `may_complete`.

Human gate **`hg-arabic-review`** is owed for this unit's Arabic copy: the `teacherDashboard`
catalogue and analytics' first Arabic `.po` are drafts. It is deferred to the owner's final
pass (owner standing decision, 2026-12) and holds this spec's closure, not the build or the
merge.

## User flow

A person with a teacher profile opens `/`. The Teaching section's panel shows, in order:

1. **To close: N.** The number of their lessons that have started, are still `scheduled`
   and are inside the 7-day close-out window (the count of `GET sessions/to-close/`). When N
   is above zero it links to `/schedule`, where the To close list is. When N is zero it reads
   "Nothing to close".
2. **The next seven days.** Seven cells, today first, in the browser's time zone. Each shows
   the weekday, the day of the month and the number of lessons that day. Today is marked.
   A lesson counts on every local day it overlaps, so one running across midnight counts on
   both days. Cancelled lessons are not counted. Delivered and closed ones are.
3. **Today.** Every lesson that overlaps the teacher's local today, oldest first, in every
   status. A row shows the start and end time, the subject, the student and one of:
   - the close-out control (**Delivered** / **Student absent**), when the server sets
     `may_complete`: the lesson has started, is still scheduled and the window is open;
   - an outcome chip: **Delivered**, **Student absent** or **Teacher absent**, or
     **Completed** when a closed lesson has no outcome;
   - a **Cancelled** chip;
   - nothing, for a lesson that has not started.

   When there are none: "No lessons today."

Closing a lesson from the agenda uses the existing confirmation dialog. On success a polite
status message is announced, the row shows its outcome chip, and the count and strip
refresh. A 409 keeps the dialog open with the existing conflict copy (unchanged
`CloseOutControl` behaviour).

States: a skeleton while loading. On failure, an error alert with **Try again**; the rest of
Home is unaffected. If the page stays open past local midnight, the panel refetches at that
moment, so "today" is never yesterday.

Students, parents and staff never get this panel or its request. The endpoint answers 403
to anyone without a teacher profile.

## Data model delta

None. No model, no migration, no cache.

**Personal data (ADR-0023).**
- **What:** the teacher's own lessons: times, subject, the student's name, status and
  outcome. Outcomes are students' attendance, and students may be minors.
- **Why:** so the teacher can plan their day and close lessons (`dec-lesson-outcomes`).
- **For how long:** nothing is stored. The response is computed per request from `Session`
  rows, whose retention is unchanged.
- **Who sees it:** only the lesson's teacher, who already reads the same rows through
  `GET sessions/` and `GET sessions/to-close/`. No new aggregate about a student is created.
  Analytics stores nothing, so it registers no export or erase hook.

**Expand/contract.** Additive only: one new read endpoint. The previous dashboard bundle
never calls it. A tab still on the new bundle during a rollback gets a 404 from the older
API and shows the panel's error state; the rest of Home works.

## API delta

**New:** `GET /api/v1/analytics/teacher/dashboard/?timezone=<IANA zone>` (ADR-0029: under
the existing `analytics/` mount).

| Case | Response |
| --- | --- |
| teacher profile, valid zone | 200, body below |
| no teacher profile (student, parent, staff-only) | 403 `permission_denied` |
| signed out | 403 `not_authenticated` |
| `timezone` missing or not an IANA name | 400 `validation_error`, field `timezone` (`identity.services.validate_timezone`) |
| any other method | 405 |

```json
{
  "timezone": "Africa/Cairo",
  "to_close": 2,
  "days": [{ "date": "2026-12-14", "lessons": 3 }, "... seven in all, today first"],
  "today": [{
    "id": 41, "starts_at": "2026-12-14T08:00:00Z", "duration_minutes": 60,
    "status": "scheduled", "outcome": null,
    "subject_name": "Quran", "student_name": "Amina", "may_complete": true
  }]
}
```

`today` rows carry only what the agenda shows and what `CloseOutControl` reads. No teacher
name (it is the viewer), no ids of people.

**Python** (`kaleem/analytics/services.py`), a `@read_only` function added to `__all__`:

```python
get_teacher_dashboard(user, *, zone: str, now: dt.datetime | None = None) -> TeacherDashboard
```

- `TeacherDashboard(timezone, to_close: int, days: tuple[TeachingDay, ...], today: tuple[AgendaLesson, ...])`,
  `TeachingDay(date, lessons)`, `AgendaLesson(session: SessionInfo, may_complete: bool)`:
  frozen dataclasses.
- **Local days.** Day `d` spans `[start(d), start(d + 1))`, where `start(d)` is
  `datetime.combine(d, 00:00, tzinfo=ZoneInfo(zone))` in UTC. With zoneinfo this is the
  first instant of that local date, including on a day whose midnight is skipped
  (America/Santiago 2026-09-06 begins at 01:00). Days are 23 or 25 hours on a clock change.
- **Reads:** one `scheduling_services.sessions_between(user, start(today), start(today + 7), role="teacher")`
  (≤ 31 days), bucketed in Python; one `scheduling_services.sessions_to_close(user, now=now)`,
  counted; `scheduling_services.may_close` per today row. `role="teacher"` keeps a
  teacher-who-is-a-parent's child's lessons out.
- The view checks the teacher profile (`identity_services.get_teacher_profile`) and validates
  the zone before calling the service. The 403 carries one new `pgettext_lazy("error action", …)`
  string, so analytics gains its first Arabic catalogue.

## Frontend

- **Where:** `src/features/analytics/teacher/` (new), exported from `features/analytics/index.ts`.
  - `api.ts`: zod schema (every field required; `outcome` the three values or null; exactly
    seven `days`) and `teacherDashboardApi.get(zone)`, a relative path.
  - `queries.ts`: `useTeacherDashboard()`, zone from `lib/timezone.detectTimezone()`, key
    `[...sessionsQueryKey, "teacher-dashboard", zone]`. It sits under booking's `["sessions"]`
    prefix on purpose: every session mutation already invalidates `["sessions"]` (close-out,
    cancel, reschedule, claim), so all of them refresh the dashboard with no booking change.
    `retry: false`; the panel has its own Try again.
  - `TeacherDashboardPanel.tsx`: the three parts, loading, error, and a timer that refetches
    at the next local midnight (capped, re-armed, as `useNow` does).
  - `WeekStrip.tsx`: an `<ol>` with an accessible name; each `<li>` reads in full to a screen
    reader ("Monday 14 December, 3 lessons"); today has `aria-current="date"`. A `YYYY-MM-DD`
    date is formatted from `Date.UTC(...)` with `timeZone: "UTC"`, so no zone can shift it a
    day. Counts use i18next plurals, with all six Arabic forms. Seven columns fit at 320 px
    (about 41 px each) with a narrow weekday below `sm`.
  - `TodayAgenda.tsx`: `h3` "Today", rows as `Card as="li"`, `CloseOutControl` per row, a
    polite `role="status"` kept outside the rows (the `ToCloseList` pattern).
- **Booking, type only:** `CloseOutControl`'s `session` prop narrows from `Session` to an
  exported `CloseOutTarget = Pick<Session, "id" | "subject_name" | "may_complete">`, which is
  all it reads. Every current caller still type-checks. No behaviour change.
- **Home:** `sections.ts` sets the teacher `Panel` to `TeacherDashboardPanel`.
  `features/home/TeacherToClose.tsx` is deleted. `ToCloseList` stays on `/schedule`.
- **Copy:** the UI says **session**, never "lesson", per `dec-cur-terminology` (the terminology
  gate fails on it); this spec's prose says lesson for the thing itself. A new lazy catalogue `teacherDashboard` (`locales/{en,ar}/teacherDashboard.json`,
  in `FEATURE_CATALOGUES`). The Home loader awaits it only when `me.profiles` includes
  `teacher`; it keeps loading `closeout` as today. Arabic goes to `hg-arabic-review`.
- **Styles:** existing primitives and tokens only, logical properties, RTL-safe. Headings
  nest h2 (section) → h3 (parts).
- **Bundle:** all new code is in the lazy `/` route chunk; the initial-JS delta is about zero
  and `check-bundle-budget.mjs` stays green unchanged.

## Module boundaries

Analytics owns the read and the endpoint. It calls `scheduling.services` (`sessions_between`,
`sessions_to_close`, `may_close`) and `identity.services` (`get_teacher_profile`,
`validate_timezone`) only, all inside the existing contract (ADR-0070). The write guard
covers the whole call. No new edge, no event, no import-linter change. On the dashboard,
analytics imports `CloseOutControl` and `sessionsQueryKey` from `@/features/booking`.

## Out of scope

- A Join button, cancel or reschedule on the agenda (they stay on `/schedule`).
- The To close rows themselves on Home: earlier days' lessons are reached through the count's
  link to `/schedule`.
- Linking a strip day to a filtered schedule; any earnings figure (`pay-earnings-dashboard`);
  report status per lesson (`asm-teacher-report-ui`).
- A stored per-user zone. The browser's zone is used, as every other screen does.
- The student and parent dashboards (their own units).

## Test plan

**Backend (pytest)**, `kaleem/analytics/tests/test_teacher_dashboard.py` and
`test_teacher_dashboard_api.py`:
- Seven consecutive days, today first. At one `now`, `Pacific/Kiritimati` and
  `Pacific/Pago_Pago` give different first dates (25 hours apart).
- Bucketing: a lesson across local midnight counts on both days; cancelled is not counted;
  completed is. Clock changes: `Europe/London` 2026-03-29 (23 h) and 2026-10-25 (25 h),
  `America/Santiago` 2026-09-06 (midnight skipped), `Africa/Cairo` 2026-04-24, each with a
  lesson just inside and just outside a boundary.
- `today`: every status, oldest first; a lesson that began yesterday and is still running is
  in; tomorrow's is out; another teacher's is out; a teacher-and-parent's child's lesson is out.
- `may_complete` per row: started and scheduled → true; not started, completed, cancelled → false.
- `to_close` equals `sessions_to_close`: a 3-day-old unclosed lesson counts, an 8-day-old one
  does not.
- A naive `now` is refused. The query count is the same for 1 and 20 lessons.
- API: exact keys and values; 403 for student, parent and staff-only, and signed out; 400 for a
  missing and an unknown `timezone`; 405 on POST; the URL is under `/api/v1/analytics/`.
- `get_teacher_dashboard` is in `__all__` and marked (the existing contract test). The catalogue
  checks pass for the new analytics `.po`.

**Dashboard (vitest):** schema (seven days required, outcome values, missing field rejected);
the key is under `["sessions"]` and invalidating `["sessions"]` refetches it; the panel's
loading, error + Try again, to-close link vs "Nothing to close"; the strip's order,
`aria-current`, plural counts in en and ar, and a date that does not shift in a negative-offset
zone; the agenda's states per row, empty state, the control only on `may_complete`, the
status after a close; the midnight refetch; the Home panel requested only for a teacher
profile (teacher-and-parent included); `CloseOutControl` still works with a `CloseOutTarget`;
catalogue parity and no static import. Mutation-check each guard.

**e2e (D3).** Budget +20 s.
1. New `e2e/teacher-dashboard.spec.ts`: the close-out teacher opens `/` in two contexts,
   `timezoneId` `Pacific/Kiritimati` and `Pacific/Pago_Pago`. Each request carries its zone;
   each response's first day equals that browser's local date (computed in-page with an
   explicit `timeZone`); the two differ; the strip renders the response's seven days in order
   with today marked; the seeded `future` lesson is counted on the day each zone puts it.
   Read-only, so it is safe beside `close-out.spec.ts`.
2. `e2e/close-out.spec.ts`, flow 3 rewritten: the teacher closes `absent` as **Student absent**
   from Home's Today agenda. After a reload, the agenda row shows the chip with no control, and
   `/schedule` still shows it in the past disclosure. `absent` is running at test time, so it
   overlaps local today in any zone.
3. `/` as teacher is already in `AUTHED_ROUTES`, so the Arabic sweep and the 320/360/430 px
   reflow sweep cover the panel.

D3 table: a new `analytics` — teacher dashboard row.

## Open questions

None. The owner approved all three readings on 2026-12-14:
1. **The strip is the next seven days from today**, not the Saturday-to-Friday week, so it
   never shows six past days late in the week.
2. **Home no longer lists earlier days' lessons to close**; it shows their count and links
   to `/schedule`, which keeps the list.
3. **A lesson counts on every local day it overlaps.** That keeps a running lesson in today's
   agenda in every zone, including one that began before midnight.
