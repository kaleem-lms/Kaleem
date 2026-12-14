---
name: ana-student-dashboard
phase: v1 (wave 3, ana stream)
modules: [analytics, scheduling (e2e seed only), identity (e2e accounts only)]
status: approved
created: 2026-12-14
approved: 2026-12-14 (owner; a student sees their own 12-week attendance totals; per-lesson chips stay Completed)
closed: null
---

> **Wording amendment (build time, 2026-12-14).** The user-facing noun for a booked occurrence
> is *session* (`dec-cur-terminology`, enforced by `src/locales/terminology.test.ts` on every
> feature catalogue), so the copy below reads "Next sessions", "Attended 5 of 7 sessions in the
> last 12 weeks", "1 more session not yet recorded", "No upcoming sessions" and "No sessions
> recorded in the last 12 weeks." The behaviour is unchanged. Prose in this spec keeps
> "lesson", as the backend's own names (`next_lesson_ids`) do.

## Goal

Give a student's **Learning** section on Home its content: their next lessons, with the
Join control they already know from `/schedule`, and their attendance over the last 12
weeks. Today the section holds only the Family lead and the student's tiles
(`src/features/home/sections.ts`, dashboard `origin/main` 62f1dff, no `Panel`), and the
only analytics read is the staff overview (`get_admin_overview`, backend `origin/main`
7790060).

Decisions applied:

- **dec-lesson-outcomes** (resolved): attendance is measured over 12 weeks; a lesson
  nobody closed is listed and excluded; teacher absence is never the student's.
- **ana-dec-dashboard-placement** (answered 2026-11-22, ana-foundation): Home, one
  section per profile; this unit sets the student section's `Panel`.

The last-report card (`asm-*`) and the streak card (`eng-dashboard-ui`) are **reserved**:
this unit renders neither, and its panel is built so each of those units adds one child.

## User flow

1. A signed-in person holding a student profile opens `/`. Inside **Learning**, before
   the lead card and tiles, they see two blocks:
   - **Next lessons**: their own next scheduled lessons as a student, at most 3, soonest
     first, as the same `SessionCard` `/schedule` shows (time, subject, teacher, Join
     with its "opens in" countdown, cancel with its refund line). A lesson in progress
     counts. Lessons they teach, or their children's, never appear here.
   - **Attendance**: "Attended 5 of 7 lessons in the last 12 weeks", and, when some
     lessons are not yet recorded, a quiet line "1 more lesson not yet recorded".
2. Cancelling a lesson from a card here behaves exactly as on `/schedule`, and the list
   then drops it.
3. **Empty states.** No upcoming lesson: "No upcoming lessons" with a link to
   `/schedule`. Nothing recorded in the window: "No lessons recorded in the last 12
   weeks." Both can show at once (a new student).
4. **Errors.** Either read failing shows one alert with "Try again", which refetches
   both. Loading shows skeletons with `aria-busy`.
5. A person without a student profile never sees the section (ana-foundation), and the
   endpoint refuses them with 403.

**Attendance, exactly.** The window holds every lesson of the viewer's **as a student**
that *ended* in `[window_start, now)`. `window_start` is 00:00 in the student's own time
zone (`User.timezone`, UTC when the stored name is unusable) on the date 83 days before
their local today: 84 local calendar days, today included. It is computed through
`zoneinfo`, never by subtracting hours, so a DST change inside the window moves the UTC
instant and nothing else. Each lesson counts once:

| Lesson | Counts as |
| --- | --- |
| `outcome = held` | attended |
| `outcome = student_absent` | missed |
| `outcome = teacher_absent` | nothing (never the student's absence) |
| `status = cancelled` | nothing |
| ended, no outcome (unclosed, or closed by the previous release in a deploy) | not yet recorded |

"Attended X of Y" uses `Y = attended + missed`. No percentage, so no rounding rule.

## Data model delta

None. No model, no migration. Everything is computed at read time from scheduling's
`Session` rows through `scheduling.services`.

**Personal data (ADR-0023).**

- **What:** counts of one student's own attended, missed and unrecorded lessons over 84
  days, and the ids of their next three lessons. Students may be minors, so this is
  derived children's attendance data.
- **Why:** the student's Home (dec-lesson-outcomes: attendance over 12 weeks).
- **For how long:** not stored. Computed per request; the browser holds it in React
  Query's in-memory cache only.
- **Who sees it:** the student, about themself, and nobody else. The endpoint answers
  only for the signed-in user. Parents (`ana-parent-dashboard`), teachers and staff get
  no new view. No DSAR hook is needed: analytics stores nothing (ADR-0048).

**For the owner's approval.** `pay-lesson-completion` left "families see attendance" to
the owner, and students' per-lesson chips still say **Completed**. This unit reads the
programme's own scope (its title, "attendance", and dec-lesson-outcomes' "attendance over
12 weeks") as showing a student **their own aggregate** attended/missed counts. Per-lesson
outcomes stay hidden from families; that chip is unchanged.

**Expand/contract:** additive only. A new read-only endpoint the previous bundle never
calls; the new bundle meets the new backend, because frontends switch after the backend
(ship.sh step 10). No schema change.

## API delta

**New:** `GET /api/v1/analytics/student/dashboard/` (under `config.api_router`'s existing
`analytics/` mount, ADR-0029). Authenticated and holding a student profile, else 403
(`permission_denied` / `not_authenticated`, as the staff overview). `POST` is 405.

```json
{
  "next_lesson_ids": [412, 413],
  "attendance": { "attended": 5, "missed": 2, "unrecorded": 1, "window_weeks": 12 }
}
```

`next_lesson_ids` is ordered soonest first. A serializer, not `asdict`, so a field
reaches the wire only on purpose (the staff overview's rule).

**Why ids, not lessons.** The Join and cancel rules (`can_join_at`, `may_join`,
`may_cancel`, `cancellation_refunds`) are computed in scheduling's API layer
(`_session_payload`, `rooms`, `booking`), which analytics may not import. So the panel
renders the cards from the `GET scheduling/sessions/` list it shares with `/schedule`,
and this endpoint says which of those rows are the viewer's own next lessons as a
student. That list's payload carries names, not ids, by design, so the client cannot
pick them out itself. An id missing from the list (a race with a cancel) is skipped.

**Python** (`kaleem/analytics/services.py`, all `read_only`):

```python
@dataclass(frozen=True, slots=True)
class Attendance:
    attended: int; missed: int; unrecorded: int; window_weeks: int

@dataclass(frozen=True, slots=True)
class StudentDashboard:
    next_lesson_ids: tuple[int, ...]; attendance: Attendance

@read_only
def get_student_dashboard(user, *, now: dt.datetime | None = None) -> StudentDashboard
```

It reads `scheduling_services.next_sessions(user, role="student", now=now, limit=3)` and
pages `scheduling_services.session_history(user, role="student", before=now, limit=100)`
by its keyset cursor until a page's oldest row ended before `window_start`. The window
maths and the counting live in a new private `kaleem/analytics/student.py`, so the shared
`services.py` gains one wrapper and one `__all__` entry.

## Frontend

- **Route:** `/` (unchanged). The Home loader also loads `booking`, `reschedule` and a new
  `learning` catalogue when `me.profiles` includes `student`; `SessionCard` needs the
  first two, and nobody else downloads any of them.
- **Panel:** `src/features/analytics/student/StudentDashboardPanel.tsx`, set as the
  `student` entry's `Panel` in `sections.ts`. Two `h3` blocks under the section's `h2`:
  Next lessons (a `ul` of `SessionCard viewerRole="student"`) and Attendance (a card).
  The reserved report and streak cards go after them, added by their own units.
- **Data:** `useSessions()` from `@/features/booking` (shared cache with `/schedule`) and
  a new `useStudentDashboard()` (`analytics/student/dashboard/`, a relative path,
  `retry: false`). A card's `onCancelled` also invalidates the dashboard key.
- **Copy:** `locales/{en,ar}/learning.json`: the two headings, the attendance sentence and
  the unrecorded line with full i18next plural forms (Arabic needs six), the two empty
  states, error and retry. Numbers through `Intl.NumberFormat(i18n.language)`. The Arabic
  is owed to **hg-arabic-review** (deferred to the final pass by the owner; it holds this
  spec's closure, not its merge).
- **Styles:** existing primitives (`Card`, `Skeleton`, `Alert`, `Button`) and token
  utilities only; RTL from their logical properties.
- **Bundle:** all new code is in the lazy `/` chunk; the initial-JS delta is about zero
  and `check-bundle-budget.mjs` stays green unchanged.

## Module boundaries

`analytics` owns the read and the endpoint. It calls `scheduling.services` and
`identity.services` (the profile check), both open to it under ADR-0070; the grimp
services-only test and the write guard cover the new code unchanged. No import-linter
change, no ADR, no event.

The e2e fixture lives where its rows do: accounts in `identity`'s `seed_e2e`, lessons in
a new `scheduling` command `seed_e2e_learning` (one line in `config/e2e_seeds.txt`).

## Out of scope

- The last-report card (`asm-*`) and the streak card (`eng-dashboard-ui`).
- Showing per-lesson outcomes to students or parents (the chip stays **Completed**).
- Any parent or teacher view (`ana-parent-dashboard`, `ana-teacher-dashboard`).
- A percentage, a trend, or any window other than 12 weeks.
- Sharing `engagement.streaks.zone_for`: analytics keeps its own six-line copy, because
  analytics may not import engagement internals and the refactor is D10's (one
  `ISSUES.md` line).

## Test plan

**Backend (pytest, written first, each regression test mutation-checked):**

- Counting: held, student absent, teacher absent, cancelled, unclosed, and completed with
  no outcome each land in the row the table says.
- Window edges: a lesson ending exactly at `window_start` is in; one ending a second
  before is out; one still in progress is not counted.
- **DST**, each red against a "use now's offset" implementation:
  - `Europe/London`, now in April (BST), window start in January (GMT): a lesson ending
    23:30 UTC the evening before the start date is out.
  - `Europe/London`, now in December (GMT), window start in September (BST): a lesson
    ending 23:30 UTC the evening before the start date is in (00:30 local).
  - `America/Santiago`, a start date whose midnight does not exist: the window starts at
    that date's first instant.
  - an unusable stored zone falls back to UTC with a warning, never a 500.
- Role: lessons the user teaches and their children's lessons are in neither block.
- Next lessons: at most 3, scheduled only, soonest first, in-progress included.
- Paging: 130 lessons in the window are all counted (two pages).
- Query count is the same for 2 and 30 lessons in the window.
- Endpoint: exact keys and values; 403 for teacher, parent and staff accounts with no
  student profile; 403 signed out; 405 on `POST`; the URL is under `/api/v1/analytics/`.
- The services contract test (every `__all__` name is `read_only`) stays green.
- `seed_e2e_learning`: refuses with `DEBUG=False`, builds the fixture, converges on a
  re-run.

**Dashboard (vitest):** schema accepts the payload and refuses a missing or negative
count; the panel renders the cards for the listed ids only, in that order, and skips an
unknown id; the attendance sentence and unrecorded line (and its absence at 0); both
empty states; one error alert whose retry refetches both; loading skeletons; heading
levels h2 → h3; `sections.ts` mounts the panel on `student` only; the Home loader loads
`learning`, `booking` and `reschedule` for a student and none of them for a teacher-only
account.

**e2e (D3)**, new `e2e/home-learning.spec.ts`, accounts `e2e/accounts/learning.ts`:

1. `learningStudent` sees their next lesson (subject, teacher, a Join control not yet
   open) and "Attended 5 of 7 lessons in the last 12 weeks" plus "1 more lesson not yet
   recorded"; after a reload the same figures; axe in light and dark asserting
   `color-contrast` ran.
2. `learningEmpty` sees both empty states.

Seeded history for `learningStudent` (relative to the seed's clock, zone UTC): 5 held, 2
student absent, 1 teacher absent, 1 cancelled, 1 unclosed, 1 held 13 weeks ago (outside),
and 1 lesson 2 days ahead. Arabic and 320px reflow come from the existing `/`-as-student
sweeps. Not covered: a multi-profile person (no seeded account holds two; unit tests cover
the role filter) and DST (backend tests own it; the e2e clock is UTC). Time budget: +25 s.

## Open questions

None block the build. Owed and deferred by the owner's standing decision, not escalated:
**hg-arabic-review** (the `learning` copy) and the phone pass. The one point for the
owner's approval is stated under Personal data: a student sees their own aggregate
attendance.
