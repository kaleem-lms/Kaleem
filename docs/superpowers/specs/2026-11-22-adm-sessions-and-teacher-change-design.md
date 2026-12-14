---
name: adm-sessions-and-teacher-change
phase: v1 (wave 4, admin stream)
modules: [scheduling, curriculum, platform, dashboard features/admin]
status: approved
approved: 2026-11-22
created: 2026-11-22
closed: null
---

## Goal

Product spec Flow 7 and BR-08: a family asks support for a different teacher, and staff
make the change. Nothing in kaleem can do that today. Nothing writes
`TeacherAssignment.Status.ENDED` except erasure, and Django admin lets staff set it by
hand. Doing that leaves the assignment's weekly slot `ACTIVE`, so the teacher's time stays
blocked by `unique_active_teacher_slot` for good. Its future lessons also stay booked
(ISSUES.md, "A future `end_assignment` will strand an ACTIVE slot").

This unit adds:

- `end_assignment`, which ends an assignment together with its slot and its future
  lessons;
- `change_teacher`, which ends the assignment and starts one with a teacher staff pick;
- notices to both teachers and to the family;
- one staff page, **Staff → Lessons**, with a lesson list and a teacher-change tool;
- read-only status fields in Django admin, so the hand edit is no longer possible.

## User flow

**Lessons tab** (`/staff/lessons`, the default view):

1. Staff see every lesson in one week of their own time zone, oldest first. Each row
   shows the time, subject, student, teacher, status, outcome, whether it used a unit,
   and who cancelled it (student, parent, teacher or staff). Previous and next buttons
   change the week. A status filter narrows the list. Week and filter are kept in the
   URL.
2. `?student=<id>` or `?teacher=<id>` narrows the list to one person. The Teachers tab
   links here.
3. States: loading, "No lessons this week", the shared error state with a retry, and a
   line when the list was cut at 200 rows.

**Teachers tab** (`/staff/lessons?view=assignments`):

1. Staff search by the name or email of a student or a teacher (3 to 100 characters).
   Results are the matching active assignments: student, teacher, subject, since when,
   the weekly time (or "No weekly time"), and the number of upcoming lessons. At most 20
   are shown. When there are more, one line asks staff to narrow the search.
2. **Change teacher** opens a dialog that lists the eligible teachers, best availability
   overlap first. Eligible means matching's own rule (`is_eligible`): the teacher
   teaches the subject, fits the student's teacher-gender preference, and shares
   available time with the student. The current teacher is not listed. When no teacher
   is eligible, the dialog says so and offers nothing to confirm.
3. Staff pick a teacher. The confirmation says what will happen: "N upcoming lessons
   will be cancelled and their units returned. The family will choose a new weekly
   time." After confirming, the row shows the new teacher (refetch) and a status message
   is announced.
4. **End** (Q4) opens a confirmation with the same lesson count and "The student goes
   back to matching." After confirming, the row disappears.
5. Refusals show inline in the dialog:
   - the assignment has already ended (409), for example when another staff member
     acted first;
   - the teacher is no longer eligible (400);
   - a network error, with a retry.

**What the change does** (one transaction, `change_teacher` = `end_assignment` + create):

- The old assignment becomes `ended`, with `ended_at` and `ended_by` (the staff user).
- Its active weekly slot becomes `ended`, so the old teacher's time is free again.
- Each of its lessons that is still `scheduled` and has not started is cancelled, with
  `cancelled_by` set to the staff user. The unit is always returned
  (`consumes_quota=False`), whatever the notice, and no earning line is written (Q1).
  Each lesson's rooms are ended and `scheduling.session_cancelled` is published, as on
  any cancellation.
- A lesson that has already started is not touched. The old teacher closes it out as
  usual, inside the window, and is paid for it. `_close_out` does not check the
  assignment's status.
- `change_teacher` then creates a new `active` assignment for the same student, subject
  and `source_request`, with the new teacher. It has no weekly time. The family claims
  one through the existing `/schedule` flow (Q2). The returned units are back in the
  quota, so `generate_sessions` fills the cycle as soon as they claim.
- `end_assignment` alone creates nothing. `sync_match_requests` opens a new request
  for an entitled student who still has the interest, so the student goes back into
  matching.
- Notices are sent on commit (`notify`), in each recipient's language, with no names in
  them: the old teacher, the new teacher, and the student and every linked parent (Q3).

**What the people involved see after a reload:**

- **Student and parent:** the new teacher on `/account` (`MyTeacherCard`,
  `ChildrensTeachersCard`). The cancelled lessons are in the past-lessons disclosure on
  `/schedule`, together with the claim-a-weekly-time card.
- **Old teacher:** that student is gone from their upcoming lessons. Past lessons stay in
  their history.
- **New teacher:** the student among their assignments.

Non-staff never reach any of this. The `/staff` guard sends them to `/`, and every
endpoint refuses them with 403 on its own (`IsStaff`, ADR-0057).

## Data model delta

Additive only (expand). The previous release neither reads nor writes the new column.

```
scheduling.TeacherAssignment
  + ended_by  FK User, null, SET_NULL, related_name="+"   -- the staff user who ended it
```

The migration is `scheduling/0015_teacherassignment_ended_by`. The conductor confirms the
number: `sched-teacher-no-show` may take 0015 first. No other model changes. Kinds are
registered in Python (ntf-core), so `notifications` gets no migration.

**Personal data (ADR-0023):**

- **What staff see:**
  - names and emails of students (often children) and teachers, in the assignment
    search only;
  - names only on the lesson list and the candidate list;
  - lesson times, status, outcome and quota use.
- **Withheld:** birthdates, profile notes, the student's preferences, time zones, and room
  and diagnostic data.
- **Why:** to answer a family's request and to carry out the change.
- **Who:** `is_staff` users only.
- **Audit:** every staff GET that returns a person writes one `platform.StaffRead` row,
  through `staff_reads.record`, in the request's transaction (ADR-0069). The actions
  are:
  - `scheduling.staff_sessions_listed`;
  - `scheduling.staff_assignment_search`;
  - `scheduling.staff_teacher_candidates_listed`.
  The subjects are every student and teacher the response names. A response that names
  nobody writes no row.
- **Writes:** `ended_by` and `Session.cancelled_by` record which staff user acted. They
  are kept as long as the rows they sit on.
- **Export:** `ended_by` is left out of the person's export, as ADR-0069 does not name the
  staff member.
- **Erase:** erasing the staff user nulls the field (`SET_NULL`).

## API delta

All routes are under `/api/v1/scheduling/staff/`, with `permission_classes = [IsStaff]`.
A signed-out caller gets 403 `not_authenticated`, and a non-staff caller gets 403
`permission_denied`. Errors carry `error_code` (ADR-0058), and every message is gettext
with an Arabic entry.

| Route | Body / query | Success | Refusals |
| --- | --- | --- | --- |
| `GET sessions/` | `start`, `end` (aware ISO, at most 31 days); optional `status`, `student`, `teacher` | 200 `{"results": [...], "truncated": bool}`, at most 200 rows, ascending | 400 `validation_error` (window, unknown status) |
| `GET assignments/?q=` | `q` trimmed, 3 to 100 characters | 200 `{"results": [...], "truncated": bool}`, at most 20 rows | 400 `validation_error` |
| `GET assignments/<id>/candidates/` | | 200 `[{"user_id", "full_name", "overlap_minutes"}]` | 404, 409 when the assignment has ended |
| `POST assignments/<id>/change-teacher/` | `{"teacher_id": int}` | 201 `{"assignment_id": int}` | 400 `validation_error` (same teacher, not eligible), 404, 409 |
| `POST assignments/<id>/end/` | `{}` | 204 | 404, 409 |

The response shapes are:

- **Session row:**
  - `id`, `starts_at`, `ends_at`, `status`, `outcome`, `consumes_quota`;
  - `cancelled_by_role`: `student`, `parent`, `teacher`, `staff` or null;
  - `subject_name`, `rescheduled_from_id`, `assignment_id`;
  - `student` and `teacher`, each `{"user_id", "full_name"}`.
- **Assignment row:** `id`, `subject_name`, `since`, `upcoming_count`,
  `weekly_slot: {"weekday", "start_time"}|null` (UTC, as the slot stores it), and
  `student` and `teacher`, each `{"user_id", "full_name", "email"}`.
- **Search:** matches `icontains` on the student's or the teacher's `full_name` or
  `email`, and returns active assignments only. The query string is never logged
  (ADR-0053).

The two POSTs return no personal data, so they write no `StaffRead`. The dashboard
refetches the list, and that read is the one recorded.

## Frontend

- **Route:** `src/routes/_authed/staff/lessons.tsx`. It nests under the `staff.tsx` guard.
  - `validateSearch` is a plain function. The search params are `view`
    (`sessions` | `assignments`), `week`, `status`, `student`, `teacher` and `q`.
  - The loader awaits `loadNamespace("staffLessons")`, a new lazy catalogue with `en` and
    `ar` twins.
  - The two tabs share one route because each route file costs initial JS
    (adm-families measured this).
- **Code:** `src/features/admin/lessons/` holds `api.ts`, `queries.ts`, zod `schemas.ts`
  and `components/`: `StaffSessionsTable`, `AssignmentSearch`, `ChangeTeacherDialog` and
  `EndAssignmentDialog`. The page is in `src/routes/_authed/-pages/StaffLessonsPage.tsx`.
  `features/admin/index.ts` must not re-export any of it.
- **Staff home:** `StaffHomePage` gains a "Lessons" link, with its label in the global
  catalogue. It is a shared file, so both sides are kept on merge.
- **Mutations:** both POSTs invalidate the staff assignment and lesson queries. Errors
  are mapped by `error_code`.
- **Display:**
  - Times and the weekly slot are shown in the viewer's locale and zone, with Intl
    weekday names.
  - Emails sit in `<bdi dir="ltr">`.
  - Tables collapse to cards below `sm`.
- **Constraints:** `@/ui` primitives and tokens only, WCAG 2.2 AA, RTL through logical
  properties, and no sideways scroll at 320px.
- **Bundle:** at most +3,000 bytes of initial JS against `check-bundle-budget.mjs`. The
  hand-back reports the before and after figures.

## Module boundaries

- **scheduling** owns all of it:
  - in `matching.py` (a shared file): `end_assignment`, `change_teacher` and
    `teacher_candidates`, beside `accept_offer`;
  - in `services.py`: `staff_sessions` (the `_sessions()` queryset, `MAX_WINDOW`) and
    `staff_search_assignments`;
  - in `api/staff_views.py`: the views;
  - in `apps.py`: the notification kinds.
- **booking.py** (a shared file) gains one in-module helper,
  `cancel_with_unit_returned(session, *, actor, now)`. It cancels through the existing
  `_apply_cancellation` path with the unit always returned. No other booking behaviour
  changes. The close-out matrix is not touched, because no close-out step changes.
- **curriculum** gains `services.teacher_ids_for_subject(subject_id) -> list[int]`, so
  that candidates can be found without importing curriculum's models.
- **identity:** `get_parent_user_ids` and `get_users`, both existing.
- **notifications:** `notify` and `register_kind` (ADR-0059).
- **platform:** `IsStaff` and `staff_reads.record`.
- **No import-linter contract changes. No new events:** the existing
  `session_cancelled` is published per lesson.
- **No ADR:** this applies ADR-0057, ADR-0059 and ADR-0069 as written.
- **Order:** this unit depends on `adm-families-and-subscriptions` landing first, because
  that unit brings `platform.StaffRead`.

**Notification kinds** (registered in `SchedulingConfig.ready()`; default channels; one
param, `subject: str`; `dedupe_key` `scheduling.teacher_change:<old assignment id>`):

| Kind | To | Link |
| --- | --- | --- |
| `scheduling.teaching_ended` | old teacher | `/schedule` |
| `scheduling.teaching_started` | new teacher | `/schedule` |
| `scheduling.family_teacher_changed` | student and linked parents | `/schedule` |
| `scheduling.family_lessons_ended` | student and linked parents (End only) | `/schedule` |

**Django admin:**

- `TeacherAssignmentAdmin`: on an existing row, `student`, `teacher`, `subject`,
  `source_request`, `status`, `ended_at` and `ended_by` are read-only (`get_readonly_fields`).
  The add form stays editable, because it is staff's only manual-match path until
  `adm-manual-match` lands.
- `RecurringSlotAdmin`: `assignment`, `teacher`, `status` and `ended_at` are read-only on
  an existing row, for the same reason (ending a slot by hand skips its lessons).

## Out of scope

- Staff choosing the new weekly time, or carrying the old time over (Q2).
- A support form for families. Flow 7 step 1 stays outside the platform in v1.
- Manual matching of an open request (`adm-manual-match`).
- Staff cancelling or moving one lesson for a family, and any credit or pay adjustment
  beyond the returned units (`sched-teacher-no-show` owns pay reversal).
- Group lessons, and reading ended assignments as history in the staff UI.
- Moving `personal_data`'s erasure onto `end_assignment`. That goes to ISSUES.md, per D10.

## Test plan

**Backend (pytest, written first; every regression test mutation-checked):**

- **`end_assignment`:**
  - The assignment is `ended`, with `ended_at` and `ended_by`.
  - The slot is `ended`, and the same teacher can claim the same weekday and time for
    another student. This is the ISSUES regression: it must go red with the slot step
    removed.
  - A lesson 2 hours ahead and one 3 days ahead are both cancelled with
    `consumes_quota=False`, `cancelled_by` set to staff, no earning line, rooms ended and
    one `session_cancelled` each. Quota `remaining` rises by two.
  - A started, unclosed lesson stays `scheduled`, and its teacher can still
    `complete_session` it.
  - `generate_sessions` afterwards creates nothing on the old slot.
  - An already-ended assignment gives 409 and an unknown id 404, and neither changes
    anything.
  - `sync_match_requests` reopens a request for an entitled student who has the
    interest.
  - Notices go to the old teacher and the family, on commit only. A rollback sends none.
- **`change_teacher`:**
  - It creates the new active assignment with the same subject and `source_request`, and
    ends the old one as above.
  - `list_assignments_for` shows the new teacher.
  - The family can then `claim_slot` on the new assignment, and sessions are generated
    up to the returned units.
  - These are refused with 400 and nothing changed: the same teacher; a teacher who does
    not teach the subject; a teacher who does not fit the gender preference; a teacher
    with no overlapping availability.
  - Notices go to the old teacher, the new teacher and the family.
- **`teacher_candidates`:** only eligible teachers, never the current one, best overlap
  first. Also `curriculum.teacher_ids_for_subject`.
- **`staff_sessions`:**
  - the window rules (end before start, more than 31 days, naive datetimes);
  - each filter;
  - 201 rows give 200 rows and `truncated`;
  - `cancelled_by_role` for each of the four actors.
- **API:**
  - The permission matrix on all five routes: anonymous, student, teacher, parent and
    staff.
  - One `StaffRead` with the right action and subjects per GET that names people, and
    none for an empty result.
  - A failing `record` fails the request, and no body is returned (ADR-0069).
  - `q` bounds; the 201 and 204 bodies; the 409 when two staff act on one assignment in
    turn.
- **Admin:** the fields are read-only on change and editable on add, for both admins.
- **i18n:** each new message has an Arabic entry, and the kinds' titles are gettext.

**Dashboard (Vitest + jsdom axe):**

- the schemas;
- each state of both tabs;
- the URL round-trip of every search param;
- the dialogs: lesson count shown, focus trapped and restored, 409 and 400 shown inline,
  no confirm when there are no candidates;
- query invalidation after a mutation;
- RTL rendering;
- `i18n-namespaces` registration.

**e2e (D3; budget about 25 s).** The new spec `e2e/staff-teacher-change.spec.ts` uses its
own seeded accounts:

- a student with an own subscription, an active Quran assignment to `old teacher` and a
  claimed weekly time with four lessons;
- an eligible `new teacher`.

The flows are:

1. Staff search for the student, change the teacher to the new teacher, and reload. The
   row shows the new teacher.
   - The student, after a reload, sees the new teacher on `/account`.
   - The student's `/schedule` offers the claim-a-weekly-time card, because the old
     slot has ended.
   - The Lessons tab, filtered to the student, shows the four lessons cancelled by staff
     with no unit used.
2. The Lessons tab lists the seeded lessons for a week, and the status filter survives a
   reload.
3. A non-staff user opening `/staff/lessons` is sent to `/`. The route also joins
   `e2e/routes/admin.ts`, so the reflow, RTL and Arabic sweeps cover it.

## Open questions (owner, at spec approval) -- answered

These touch a child's teacher, lesson units and pay, so the owner decides
(dec-spec-approval). The recommendation is stated first in each.

1. **Units and pay on a change.** *Recommended:* every lesson of the old assignment that
   is still scheduled and has not started is cancelled, with the unit returned and no
   pay to the old teacher, even inside 24 hours. A teacher change is not the family's
   late cancellation. Erasure already treats ending an assignment this way, and so does
   a teacher-initiated cancellation. *Alternative:* apply the 24-hour rule as if the
   family had cancelled.
2. **The new weekly time.** *Recommended:* the family picks it through the existing
   `/schedule` claim, from the new teacher's real free times. *Alternatives:* staff pick
   it in the dialog; or kaleem keeps the old time when the new teacher is free then.
   Both are more code, and the first puts staff in charge of a family's week.
3. **Telling the family.** Flow 7 names only the two teachers. *Recommended:* also
   notify the student and every linked parent, because they have to pick a new weekly
   time.
4. **End without a replacement in v1** (for example, the family stops the subject, or a
   teacher leaves). *Recommended:* yes. The student goes back to matching automatically.
5. **Eligibility.** *Recommended:* the new teacher must pass matching's own rule,
   including the gender preference, with no staff override.
6. **Who may do it.** *Recommended:* any `is_staff` user, with no second approval and no
   free-text reason stored. Who acted is recorded in `ended_by` and `cancelled_by`.

## Owner's answers (2026-11-22)

The owner approved the spec (fbd6279) with every recommendation:

1. **Units and pay:** on a teacher change every future lesson's credit goes back to the
   family and the old teacher is not paid for those lessons, even inside 24 hours. The
   earnings ledger is append-only (ADR-0066): a lesson that is cancelled never gets an
   earning line, and any line already written is reversed with a new line, never edited.
2. **The new weekly time:** the family picks it through the existing claim.
3. **Telling people:** the family and both teachers are told, through
   `notifications.services` (`ntf-core`). The email channel arrives with
   `ntf-email-foundation`.
4. **End without a replacement:** yes. It sends the student back to matching.
5. **Eligibility:** the new teacher passes the normal matching rules, with no override.
6. **Who may do it:** any staff user. Every change is logged with who did it
   (`ended_by`, `cancelled_by`).

## Implementation notes (recorded at build time)

- **Notification parameter.** The spec said each kind has one `subject: str` parameter.
  `notifications` allows only `int` and `datetime` parameters (a name or text cannot be
  stored), so the kinds carry `subject_id: int`, the curriculum subject id. Rendering the
  subject's name in the recipient's language is the renderer's job.
- **Migration number.** `scheduling/0015_teacherassignment_ended_by` is renumbered by the
  conductor at freshness if `sched-teacher-no-show` or `adm-manual-match` land first.
- **"Sessions", not "Lessons", in the UI.** The dashboard's terminology guard
  (`dec-cur-terminology`, `src/locales/terminology.test.ts`) keeps "lesson" for the
  curriculum, so every visible string in the `staffLessons` catalogue and the staff home
  link says "Sessions" (Arabic: الجلسات). The route stays `/staff/lessons`, as this spec
  names it, and so do the feature folder and namespace.
- **Route search params list every key.** The router layers `validateSearch`'s result over
  the raw URL params, so a key it leaves out lets an invalid raw value through. The route's
  validator returns all keys, `undefined` when invalid.
- **Dialogs are controlled by the list, not triggered from a row.** A change refetches the
  list and the old row disappears; a trigger-owned dialog would vanish with it and a 409
  could not be shown. The list restores focus to the opening button, or to the status line
  when the row is gone.
- **Bundle.** Initial JS 552,477 B before, 554,241 B after (+1,764 B, allowance +3,000). The
  route's validator must not import the zod schemas: the first build did, and pulled the
  zod chunk (about 64 KB) into the entry graph.
- **Coverage and floors were not touched.** Local: backend 99.31 percent; dashboard
  97.88 / 95.57 / 93.99. The conductor sets floors from CI.
- **Mutation checks** (revert, see red, restore). Backend: slot not ended, started lesson
  cancelled too, unit not forced back, `ended_by` unset, 409 removed, eligibility skipped,
  non-staff allowed, family not told, admin editable, sessions read not audited, rooms not
  ended. Dashboard: `validateSearch` leaving keys out, refetch on focus, invalidation only on
  success, short query sent, dialog closing on a refusal, `error_code` ignored, confirm with
  no candidates, confirm with no pick, focus not restored, week not shifted. Not run
  locally: the e2e flow against a build with the slot step removed (CI is the authority;
  the backend slot mutation covers the same defect).
