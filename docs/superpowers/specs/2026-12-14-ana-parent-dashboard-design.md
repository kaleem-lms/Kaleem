---
name: ana-parent-dashboard
phase: v1
modules: [analytics, scheduling, dashboard]
status: approved
created: 2026-12-14
closed: null
---

# Parent dashboard: each child's next lesson

Programme unit `ana-parent-dashboard` (stream ana, wave 3). Depends on `ana-foundation`
(role-sectioned Home, analytics module, ADR-0070) and `ana-scheduling-read-api` (typed
scheduling reads), both merged. Plan: `docs/superpowers/plans/2026-12-14-ana-parent-dashboard.md`.

**Decisions cited.**

- `ana-dec-dashboard-placement`: answered 2026-11-22, recommended option. The dashboard is
  the `Panel` of Home's **Family** section. There is no new route.
- `ana-dec-parent-quota` ("Show lessons left per child?"): **answered Yes, 2026-12-14**
  (BR-06, BR-11). The Family panel shows each child's lessons left, read through the
  existing scheduling quota endpoint as designed below. Everything quota-related is one
  self-contained piece: the per-child "lessons left" line.

## Goal

A parent opening Home should see, for each child, when the next lesson is, and how many
lessons that child has left this cycle. Today that means opening `/schedule` and picking
each child in turn. This unit adds one batched read to analytics: each child and that
child's next lesson, in a constant number of queries however many children there are. It
also adds a Family panel on Home that shows the result next to each child's lessons left.

Parents get **no Join control**. A parent is not a party to the call. The panel links to
`/schedule`, which keeps today's behaviour.

## User flow

1. A parent signs in and lands on Home. The Family section (ana-foundation) now opens
   with a panel: one card per linked child, in the order the Family page lists them
   (`get_children`, profile id).
2. Each card shows:
   - the child's name (h3);
   - **Next lesson**: the date and time in the viewer's locale and timezone, the subject
     and the teacher's name. A lesson already running counts as next, the same rule
     `next_session_per_child` uses. If the child has none, the card says "No lesson
     booked";
   - **Lessons left** (`ana-dec-parent-quota`): the same number the booking panel on
     `/schedule` shows for that child. It reads "N lessons left this cycle". At 0 it reads
     "No lessons left. Resets {date}". With no plan covering the child (the quota endpoint
     answers 404 `no_entitlement`) it reads "No plan covers {name}" and links to
     `/billing`;
   - a "See schedule" link to `/schedule`.
3. A parent with no linked children sees "No children linked yet" and an "Add a child"
   link to `/family`.
4. Errors. If the overview read fails, the panel shows an alert with a Retry button; the
   rest of Home still renders. If one child's quota read fails, only that card's line says
   "Couldn't load lessons left". The next-lesson half is unaffected.
5. Loading: the list is `aria-busy` with skeleton cards, and the spinner label is read to
   assistive technology only.

**Wording.** The spec's prose says "lesson" and "lessons left". The shipped copy says
"session" and "sessions left" (`dec-cur-terminology`: a booked occurrence is a session
everywhere a user meets one, and `src/locales/terminology.test.ts` fails on the English
noun in any feature catalogue but curriculum's). The quota text now reads the same as the
schedule's own quota badge.

## Data model delta

None. No table, no field, no migration, and nothing cached. Each request computes the
overview and nothing persists it.

## API delta

**New: `GET /api/v1/analytics/family/`**, mounted under the existing
`analytics/` include in `config.api_router` (ADR-0029). It needs authentication. A user
with no parent profile gets 403. The endpoint has no parameters: the caller's own
children are the only scope there is.

```json
{
  "children": [
    {
      "id": 41,
      "name": "Child full name",
      "next_lesson": {
        "session_id": 9012,
        "starts_at": "2026-12-15T09:00:00Z",
        "ends_at": "2026-12-15T09:30:00Z",
        "subject_slug": "quran",
        "subject_name": "Quran",
        "teacher_name": "Teacher full name"
      }
    },
    { "id": 42, "name": "Second child", "next_lesson": null }
  ]
}
```

- `id` is the child's **user** id. It is the id `GET scheduling/quota/?student=` already
  takes.
- The response carries no email, no status, no cancel/join affordance and no other
  family's data.

**Unchanged and reused:** `GET /api/v1/scheduling/quota/?student=<id>` (`QuotaView`). It is
already authorized for a parent of the named child through `booking.student_for`, and it
is what `/schedule`'s `QuotaBadge` calls.

**Why lessons left is not in the analytics payload.** `scheduling.get_quota` reaches
`billing.get_session_allowance`. That call applies any due `SessionCredit` to the current
cycle with an insert (`_credits_for_cycle`), so it is a read that can write, once per
credit. Every analytics service runs under `read_only` (ADR-0070), which refuses any
statement that is not a plain read. Called from analytics, `get_quota` would therefore
fail with `AnalyticsWriteRefused` for exactly the child who was just credited for a
teacher no-show. Making the billing read side-effect free would change billing semantics,
which is outside this unit. So the panel reads each child's quota through the existing
endpoint. React Query keys it with `quotaKeyFor(childId)`, so Home and `/schedule` share
one cached value, and the two pages cannot show different numbers. A family has a handful
of children, so the cost is one small request per child.

## Frontend

- **Route:** none new. `/` (`_authed/index.tsx`): its loader also loads the new
  `familyHome` catalogue when `me.profiles` includes `"parent"`, the way it already does
  `staffOverview` for staff.
- **Registry:** `HOME_SECTIONS`' `parent` entry gains `Panel: FamilyChildren`. This is the
  one-entry edit ana-foundation designed the registry for. The Family lead card and the
  parent's tiles stay as they are.
- **Components:**
  - `src/features/analytics/family/` holds `api.ts` (zod schema plus
    `GET analytics/family/` through `src/lib/api.ts`), `queries.ts` (`useFamilyOverview`)
    and `ChildCard.tsx`.
  - `src/features/home/FamilyChildren.tsx` is the panel.
  - Lessons left uses `useQuota(childId)` and `isNoEntitlementError` from
    `@/features/booking`, reused rather than rebuilt.
- **States:** loading (skeletons, `aria-busy`), error (alert plus Retry), empty (no
  children), success. Per card there is no next lesson and the four quota states: count,
  zero, no plan, and error.
- **Text:** new `familyHome` catalogue, `en` and `ar` twins, registered in
  `FEATURE_CATALOGUES`. Counts use i18next plurals, and dates and numbers use `Intl` with
  `i18n.language`. Layout uses logical properties only and is RTL-correct. Styles come from
  semantic token utilities only. Every link is a real 24px-or-larger target.
- **No Join control.** No button or link in the panel posts to `sessions/<id>/join/`.
- "Done" means built, on staging, and clicked through in both themes, Arabic RTL and 320px
  (dec-d9-substitute).

## Personal data (ADR-0023)

- **What:** each linked child's name, and that child's next lesson's time, subject and
  teacher name. Lessons left is a count.
- **Why:** to let a parent see their children's next lessons at a glance (BR-06).
- **How long:** not stored. It is computed per request and held only in the viewer's
  React Query cache for the session.
- **Who sees it:** only a parent linked to the child (`ParentStudent`). Each co-parent sees
  their own linked children. The same facts are already shown to the same parent on
  `/schedule`, so nothing new is disclosed. The read needs no export or erasure hook,
  because it stores nothing.

## Module boundaries

- **Owner:** `analytics`. A new `get_family_overview(user, *, now=None)` is added to
  `services.__all__` and wrapped in `read_only` (the contract test enforces this). It
  returns frozen dataclasses: `ChildOverview` and `NextLesson`.
- **Calls:**
  - `identity.services.get_children` and `get_users`, for ids and names in two queries;
  - `scheduling.services.next_session_per_child`, one session query. Its role rule also
    reads the children once more.
  - Both are existing ADR-0070 edges. There is no new import-linter edge, and no
    `get_quota` call from analytics (see API delta).
- **Events:** none. **ADR:** none needed.

## Out of scope

- A Join control for parents. Rescheduling or cancelling from Home stays on `/schedule`.
- Attendance, history and reports per child (`ana-report-panels`, `asm-report-views`).
- Changing how a family plan's allowance is split across children (BR-11). The panel shows
  what `get_quota` returns today.
- A side-effect-free quota read in billing (ISSUES.md entry, see plan).
- The student and teacher sections (`ana-student-dashboard`, `ana-teacher-dashboard`).

## Test plan

Backend (`kaleem/analytics/tests/test_family_overview.py`, `test_family_overview_api.py`):

1. A two-child parent gets both children in `get_children` order. One child has their next
   SCHEDULED lesson, the other has `next_lesson=None`.
2. **Cross-family.** Two families share one teacher, and family B's child has the earlier
   lesson. Parent A's overview never contains B's child or B's lesson, through the service
   or the endpoint.
3. Co-parents: both linked parents get the child.
4. A teacher who is also a parent gets only their children's lessons, never their own
   teaching.
5. Cancelled and completed lessons are never next. A lesson that has started and not ended
   is next.
6. The query count is the same for one child and three children
   (`django_assert_num_queries`).
7. A child with a due, unapplied `SessionCredit` still gets a 200 and writes no
   application row. This is the guard against a later `get_quota` call inside analytics.
8. Endpoint: a student-only user gets 403, a parent with no children gets
   `{"children": []}`, and an anonymous caller gets 403. No `@` appears in any string field
   of the response.

Dashboard (vitest): the panel's four panel states, the four quota states on a card,
"No lesson booked", no element named Join, Arabic plus RTL rendering, the registry entry,
and the loader loading `familyHome` only for a parent.

e2e (`e2e/home-family.spec.ts`, budget about 25 s):

- A two-child parent sees both cards. One shows a next lesson with its subject, teacher and
  "0 left / resets"; the other shows "No lesson booked" and the plan's count. After a
  reload the same data shows, there is no Join control, the page passes axe in both themes,
  and there is no sideways scroll at 430 px.
- A parent with no children sees the empty state, and its link reaches `/family`.

## Owed (not blocking the build)

- `hg-arabic-review`: the `familyHome` Arabic copy. Deferred to the final pass.
- The D9 staging click-through (dec-d9-substitute), after deploy.

## Open questions

- None. `ana-dec-parent-quota` was answered Yes on 2026-12-14, and the owner approved this
  spec as written the same day.
