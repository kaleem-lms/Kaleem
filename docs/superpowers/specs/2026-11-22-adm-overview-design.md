---
name: adm-overview
phase: v1 (wave 4, admin stream)
modules: [analytics, scheduling, assessment, billing, dashboard admin]
status: implemented
created: 2026-11-22
closed: 2026-11-22
---

## Goal

Roadmap 2.1 gives analytics `get_admin_overview()`, and the roadmap promises a dashboard
for every role. Staff have no dashboard yet. Each staff queue lives on its own page, and
some live only in Django admin, which ADR-0057 limits to break-glass use. Staff have no
single place that shows how much work is waiting.

This unit adds a **Staff** section to Home. It shows five counts, and each count links to
the staff page that handles it, where one exists. It shows counts only, and no personal
data.

Owner answer (2026-11-22): the overview is a staff section on Home, built on
`ana-foundation`'s section registry and ADR-0070's analytics read edges. It shows
unmatched match requests, unclosed lessons, unreported lessons and open billing
incidents. Each is a count that links to the staff page handling it, where one exists:
staff families, staff matching (`adm-manual-match`), absence reports
(`sched-teacher-no-show`). Approval follows `dec-spec-approval`.

Depends on these, landing as local branches until they reach `main`:

- `feat/ana-foundation`: the Home registry, `@read_only` and the read edges.
- `feat/adm-manual-match`: the waitlist and staff matching. It already contains
  `sched-teacher-no-show`'s backend, families and onboarding.
- `feat/sched-teacher-no-show`: the dashboard's `/staff/absence-reports`.
- `asm-report-api` and `adm-staff-shell`: both merged.

## The counts

Every count is a single global number, measured at the request's `now`. The window is
`scheduling.services.CLOSE_OUT_WINDOW`, 7 days from `starts_at` (dec-lesson-outcomes).

| Key | Counts | Links to |
| --- | --- | --- |
| `open_match_requests` | `MatchRequest` rows with status `open` | `/staff/matching` |
| `open_absence_reports` | `TeacherAbsenceReport` rows with status `open` | `/staff/absence-reports` |
| `unclosed_lessons` | sessions still `scheduled` whose window has ended (`starts_at + 7d <= now`) | none |
| `unreported_lessons` | sessions with outcome `held`, window still open, and no `SessionReport` | none |
| `open_billing_incidents` | `BillingIncident` rows with `resolved_at` null | none |

How each definition was chosen:

1. **Unclosed lessons are the ones the window closed on.** The ana-session-outcomes spec
   (rule 5) says a lesson nobody closes stays `scheduled` once its window ends, and only
   staff can deal with it. A lesson inside its window is still the teacher's job, and
   counting it would also count every lesson that ended an hour ago.
2. **Unreported lessons are the ones a teacher can still report.** This is the teacher
   dashboard's "unreported sessions" (roadmap B4, `assessment.reports_due`), counted
   across all teachers, so staff can nudge a teacher before the window closes. A held
   lesson whose window has ended can no longer get a report. Counting those would need
   a lifetime join across two modules, which is out of scope.
3. **Open absence reports is a fifth count.** The owner's link list names absence
   reports, but none of the four named counts is handled on that page. The count is staff
   only, covers existing data and is one query. Striking it at review removes one row,
   one service field and one tile.
4. **Only two counts get links.** Unmatched requests link to `/staff/matching` and absence
   reports to `/staff/absence-reports`. Billing incidents get no link: their work queue is
   `BillingIncidentAdmin` in Django admin, many incidents name no user, and
   `/staff/families` shows one family's incidents after a search, not a list of them.
   Linking there would send staff to a page that does not show what they clicked. Unclosed
   and unreported lessons have no staff page. So `/staff/families` is not a link target.
   This departs from the owner's list, and is recorded here so review can overrule it.

**The match count may run behind the list.** The staff waitlist reconciles match
requests before it lists them (`matching.sync_match_requests`, a write). Analytics may not
write (ADR-0070), so the overview counts the requests that the last reconcile opened. A
student whose subscription began since then appears on `/staff/matching` first. On the
next load of Home, the count catches up.

## User flow

1. A staff user opens Home (`/`). Below their profile sections and Shortcuts is a
   **Staff** section with five tiles. Each tile shows a label and a number, for example
   "Waiting students 3".
2. A tile with a staff page is a link. Opening it takes staff to that page.
3. Loading: five placeholder tiles with `aria-busy`. Error: "We couldn't load the staff
   counts." and a **Try again** button. A zero shows as `0`, never as a blank tile.
4. A non-staff user gets no Staff section and downloads none of its text. A direct
   request to the endpoint gets 403.

## Data model delta

None. No migration. Analytics still owns no table, so no export or erase hook is due
(ADR-0048, ADR-0070).

**Personal data (ADR-0023).**

- **What:** none. The response holds five integers.
- **Why, how long, who sees it:** staff, live, nothing stored.
- **Staff-read audit:** no `StaffRead` row is written. ADR-0069 section 2 says a read that
  returns nobody's data has no subject, so it writes no row, and `record` refuses an empty
  subject list. The pages the tiles link to keep their own audit.

## API delta

`GET /api/v1/analytics/staff/overview/` uses `IsStaff` (platform). 403 for a non-staff
or signed-out user, with the platform `error_code`.

```json
{
  "open_match_requests": 3,
  "open_absence_reports": 1,
  "unclosed_lessons": 0,
  "unreported_lessons": 7,
  "open_billing_incidents": 2
}
```

New public services (all read-only, keyword `now` where time matters):

- `scheduling.services.staff_queue_counts(*, now) -> StaffQueueCounts`: a frozen
  dataclass holding `open_match_requests`, `open_absence_reports` and
  `unclosed_lessons`. Three `COUNT` queries.
- `scheduling.services.held_session_ids_in_window(*, now) -> frozenset[int]`: held
  sessions inside the window. That is at most 7 days of lessons.
- `billing.services.count_open_incidents() -> int`.
- `analytics.services.get_admin_overview(*, now=None) -> AdminOverview`, `@read_only`
  and listed in `__all__`. It uses `assessment.services.reported_session_ids` (existing)
  for the unreported count.

Expand/contract: the change is additive. The previous dashboard never calls the
endpoint. During blue-green, the new bundle may briefly meet the old API and get a 404;
the panel then shows its error state.

## Frontend

- A `staff` entry is appended to `HOME_SECTIONS`:
  `{ id: "staff", titleKey: "home.sections.staff", shows: (me) => me.is_staff === true,
  Panel: StaffOverviewPanel }`. It is appended last, as the registry's own comment says,
  so it claims no Shortcuts tiles.
- `src/features/admin/overview/`: `api.ts` (zod schema, relative path), `queries.ts`
  (`useStaffOverview`, query key `["staff", "overview"]`, `retry: false`) and
  `StaffOverviewPanel.tsx`.
- Copy lives in a new lazy namespace, `staffOverview`, in en and ar. The Home route's
  loader awaits it only when `me.is_staff === true`. The only common key is the section
  title. Labels: "Waiting students", "Teacher no-show reports", "Sessions nobody closed",
  "Sessions waiting for a report", "Open billing incidents". Labels are nouns rather than
  pluralised sentences, so Arabic needs no plural forms. The Arabic copy waits on
  hg-arabic-review.
- Numbers use `Intl.NumberFormat(i18n.language)`. Styles use tokens only. The tiles are a
  `<ul>`, and a link's accessible name is its label and number. Targets are at least 44px.
  The panel works in RTL and at 320px.
- Bundle: within the +3,000-byte allowance. The entry chunk gains only the catalogue's
  two loaders and one common key.

## Module boundaries

`analytics` owns the service and the endpoint. It reads `scheduling`, `assessment` and
`billing` through `services` only, the edges ADR-0070 opened. It adds no contract and no
ADR, and it publishes no events. `scheduling` and `billing` each gain a count service over
their own models.

## Out of scope

- Held lessons whose window ended without a report, and any history or trend.
- A severity breakdown of billing incidents.
- Dashboard pages for unclosed lessons or billing incidents.
- Reconciling match requests from the overview.
- Caching (`MetricCache`), polling and live updates.

## Test plan

Backend, against fixtures built in the test:

- For each count: rows that count, plus each near-miss that does not.
  - Unclosed: a lesson at `+7d` counts. A lesson at `+7d - 1s`, a cancelled lesson and a
    completed lesson do not.
  - Unreported: a held, in-window lesson counts. A reported lesson, a `student_absent`
    lesson and a held lesson past its window do not.
  - Open requests, reports and incidents: matched, cancelled, decided and resolved rows
    do not count.
- `get_admin_overview` raises no `AnalyticsWriteRefused`. With at least one held lesson in
  its window it makes 6 queries (`django_assert_num_queries`). With none it makes 5,
  because Django sends no query for an empty `__in`.
- The endpoint: 200 for staff with exactly the five keys, 403 for a teacher, a parent and
  a signed-out user. No `StaffRead` row is written.

Dashboard (vitest):

- The section shows only for `is_staff === true`.
- Loading, error with retry, and success states.
- Zero renders as `0`.
- Only the two linked tiles are links, and they go to the right `to`.
- The Arabic catalogue matches the English one.
- Axe passes on the panel.

e2e (`e2e/home-staff.spec.ts`, budget about 20 s), as the staff account:

- Counts match the queues after a reload: Home's waiting-students number equals the
  rows on `/staff/matching`, reached through its tile, and so does the reports number on
  `/staff/absence-reports`. The match row count is taken after that page reconciles, and
  compared with Home after a reload.
- All five numbers equal a fresh read of the endpoint in the same session.
- Axe passes in both themes.
- A non-staff user sees no Staff heading, and the endpoint answers them 403.

## Open questions

None blocking. Review may strike the fifth count (decision 3) or the link mapping
(decision 4).
