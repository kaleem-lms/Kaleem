---
name: adm-manual-match
phase: v1 (wave 2, admin stream)
modules: [scheduling, curriculum, identity, platform, dashboard admin]
status: approved (owner, 2026-11-22)
created: 2026-11-22
closed: null
---

## Goal

Product spec Flow 6 steps 5-6 and BR-09: a student nobody has matched waits on a
waitlist, and staff can step in and assign a teacher by hand. Today an OPEN
`MatchRequest` waits with no deadline (C1, by design). Staff can see it only in Django
admin (`MatchRequestAdmin`, oldest first), and ADR-0057 (`dec-admin-surface`) makes
Django admin break-glass only. Nothing tells staff why a request is still waiting: either
nobody can take the student, or teachers who could have not acted.

This unit gives staff a dashboard waitlist under `/staff` that shows both cases, and an
assign action that applies the same eligibility rule as a teacher's accept.

Depends on `adm-staff-shell` (merged: `IsStaff`, `/staff`, `requireStaff`) and
`ana-scheduling-read-api` (merged). Staff reads write `platform.StaffRead` (ADR-0069),
which `adm-families-and-subscriptions` is landing. See Plan, risk R1.

## User flow

1. A staff user opens **Staff → Waiting students** (`/staff/matching`). They see every
   OPEN request, oldest first. Each row shows:
   - the student's name and the subject;
   - the student's teacher-gender preference;
   - how long the student has waited;
   - how many teachers could take them now ("No teacher can take this student" when
     the count is 0);
   - how many teachers declined.
   An empty list says no student is waiting.
2. They open a row (`/staff/matching/<requestId>`). They see every teacher who teaches
   that subject. Each teacher row shows:
   - their name;
   - their weekly overlap with the student;
   - how many students they teach now;
   - whether they declined this student.
   An eligible teacher has an **Assign** button. An ineligible teacher shows why instead:
   the gender preference does not allow them, their gender is undeclared, or they have no
   overlapping hours.
3. **Assign** opens a confirmation: `Assign {teacher} to teach {student} {subject}?`.
   Cancel changes nothing. Confirm assigns the teacher and returns to the list with a
   status message. The row is gone.
4. On the next load, the student (and a linked parent) sees the teacher on `/account`.
   This is the same `MyTeacherCard` / `ChildrensTeachersCard` an accept produces. The
   teacher sees the student in their assignments and can be booked as usual.

Errors:

- **Request already matched or cancelled** (someone accepted it meanwhile): 409. The page
  says "This student already has a teacher" and links back to the list.
- **Teacher no longer eligible** (availability or gender changed since the page loaded):
  400 `validation_error` on `teacher_id`, with the reason. Nothing is written.
- **Unknown request or teacher**: 404.
- **Non-staff**: the route guard sends them home. Every endpoint answers 403.

## Data model delta

One additive column, so expand/contract is safe. The previous release ignores it.

```text
TeacherAssignment
  + assigned_by  FK User, null=True, on_delete=SET_NULL, related_name="+"
                 null = the teacher accepted; set = the staff member who assigned
```

Migration `scheduling/0015_teacherassignment_assigned_by`. The conductor allocates the
number at merge time.

**Personal data (ADR-0023).**

- **What staff see:** the student's full name, subject, gender preference and waiting
  time, and each teacher's full name, overlap minutes, active-student count and decline.
  The student may be a child. They never see an email address.
- **Why:** to place a waiting student with a teacher.
- **Who sees it:** `is_staff` only, enforced by `IsStaff`.
- **How long:** nothing new is stored except
  - `assigned_by`, which lives as long as the assignment (`lb-dec-retention`), and
  - `StaffRead` rows, kept for 12 months (ADR-0069).
- **Registry (ADR-0048):** a person's export shows `assigned_by_staff: true|false` on
  each assignment and does not name the staff member, following the ADR-0069 precedent.
  Erasing a staff user sets `assigned_by` to null on the assignments they made. The
  child's assignment stays.

## API delta

All routes are under `/api/v1/scheduling/`, with `IsStaff`, session auth and real CSRF.

| Method | Path | Response |
| --- | --- | --- |
| GET | `staff/match-requests/` | `[{request_id, student_id, student_name, subject_slug, subject_name, gender_preference, waiting_since, eligible_teacher_count, declined_count}]` |
| GET | `staff/match-requests/<id>/candidates/` | `{request: <row above>, teachers: [{teacher_id, teacher_name, eligible, ineligible_reason, overlap_minutes, active_students, declined}]}` |
| POST | `staff/match-requests/<id>/assign/` | body `{teacher_id}`. Answers 201 with the existing `AssignmentSerializer` shape |

- `gender_preference` is `male`, `female`, `no_preference` or `null`. `null` means the
  student has no profile, and C0's rule never reads that as no preference.
- `ineligible_reason` is `null`, `gender`, `gender_undeclared` or `no_overlap`.
- The list runs `sync_match_requests()` first, as the teacher inbox does.
- Each GET writes one `StaffRead` before it answers, in the request's transaction. A
  failed write fails the request.
  - The list writes `scheduling.staff_waitlist_viewed`, naming the student ids shown. An
    empty list writes no row.
  - Candidates writes `scheduling.staff_match_candidates_viewed`, naming the student id
    plus the teacher ids shown.

**Services.**

- `matching.list_waitlist(reference_date)`.
- `matching.list_candidates(request_id, reference_date)`.
- `matching.assign_by_staff(staff_user, request_id, teacher_id, reference_date)`:
  - locks the request with `select_for_update`;
  - re-checks `is_eligible` inside the transaction;
  - shares one private `_match()` with `accept_offer`, so the status write and the
    `unique_active_assignment` → 409 mapping exist once.
- Eligibility in all three goes through `_passes_hard_filters`, the rule `accept_offer`
  uses, so pool gating (`adm-teacher-onboarding`) reaches staff too: a teacher outside
  the matching pool is not assignable, is listed with the reason `not_in_pool`, and the
  refusal says so. Staff cannot place a student with someone a teacher's own accept
  would refuse.

New public reads:

- `curriculum.services.teacher_ids_by_subject(subject_ids)`. A subject nobody teaches is
  absent from the mapping, not an empty list.
- `identity.services.get_teacher_standings(user_ids)`: `(gender, is_in_pool)` per
  teacher, in one read. Sparse: absent means no teacher profile.

New strings use `gettext` and get Arabic entries.

## Frontend

- **Routes.** `/staff/matching` and `/staff/matching/$requestId`, under the existing
  `/_authed/staff` layout and its `requireStaff` guard. Each loader runs
  `loadNamespace("staffMatching")`, and `autoCodeSplitting` splits the components.
- **Staff home** gets a **Waiting students** link next to Families. `StaffHomePage.tsx` is a
  shared file: keep both sides on merge.
- **Feature code.** `src/features/admin/matching/` holds `api.ts` (relative paths),
  `schemas.ts`, `queries.ts` and the components. On a successful assign it invalidates the
  waitlist and candidate queries.
- **Waitlist states:** loading, error with retry, empty, rows. Below `sm` the rows are
  cards (1.4.10 reflow, no sideways scroll at 320px). Waiting time uses `Intl`
  relative-time in the active locale.
- **Candidate states:** loading, error, 409 (already matched), and the teacher list. The
  confirm dialog uses the existing `AlertDialog` primitive (focus is trapped and returned).
  Assign is disabled while the request is in flight, so one click makes one POST. The
  result is announced in a polite live region.
- **Text, styles and layout.** Copy lives in a new lazy namespace `staffMatching`, en and
  ar, with Arabic held for `hg-arabic-review`. Styles come from tokens only. Layout uses
  logical properties for RTL, and every target is at least 24px.
- **Bundle.** Allowance +3,000 bytes of initial JS. Report before and after from the build
  budget line.

## Build notes (conductor, 2026-11-22)

- **Base.** `platform.staff_reads` is not on `main`, so the backend branch is built on the
  local `feat/adm-families-and-subscriptions` (ADR-0069). The unit lands after it
  (`merge_after`).
- **Shared `matching.py`.** `adm-teacher-onboarding` makes matching honour
  `TeacherProfile.is_in_pool`. Whichever lands second merges `matching.py` and keeps both
  rules. Because staff eligibility goes through `_passes_hard_filters`, a pool rule added
  there reaches staff too.
- **Migration number.** `scheduling/0015` is provisional: `sched-teacher-no-show` also adds
  `0015`, and whichever lands second renumbers and re-points `dependencies`.
- **Dashboard bundle.** Allowance +3,000 bytes of initial JS; the gate forces Node 22.

## Module boundaries

`scheduling` owns the feature. It calls `curriculum.services`, `identity.services` and
`platform.staff_reads`, all permitted by today's import-linter contracts. No contract
widens. There are no new events: matching notices belong to `ntf-matching-notifications`.

## Out of scope

- **Overriding eligibility.** Staff cannot assign a teacher the rule refuses (Q1).
- **Editing a student's preferences or availability for them** (Flow 6 step 6 "adjust
  preferences").
- **Ending or replacing an existing assignment** (Flow 7). That is
  `adm-sessions-and-teacher-change`, which can reuse `assigned_by` and `_match()`.
- **Notifications to the teacher, the family or staff** about stale requests. That is
  `ntf-matching-notifications`.
- **Booking a slot for the student.** The family books as usual.
- **Cancelling a request.** ISSUES: "Withdrawing a subject interest never closes the open
  match request".
- **A screen that reads the StaffRead log** (ADR-0069 §6).

## Test plan

- **Backend (TDD; the full list is in the plan):**
  - list order and filtering;
  - eligible counts agree with `is_eligible` (set-equality);
  - candidate reasons;
  - assign writes MATCHED + ACTIVE + `assigned_by`;
  - every refusal writes nothing;
  - staff-assign versus teacher-accept race yields exactly one assignment
    (mutation-checked);
  - 403 for every non-staff role;
  - StaffRead rows and failed-write behaviour;
  - CSRF on POST;
  - query count constant in list size;
  - registry export and erase;
  - Arabic server strings.
- **Dashboard:** unit tests for the schemas, the API, the queries, and every
  component state listed above.
- **e2e** (`staff-matching.spec.ts`, which D3 requires for a shipped user-facing area):
  - A staff user assigns the dedicated waiting student, reloads, and the row is gone.
  - The student logs in, reloads `/account` and sees the teacher.
  - A teacher is sent home from `/staff/matching`, and the endpoint answers them 403.
  - `/staff/matching` joins the Arabic, axe and reflow sweep. The detail route is listed
    in `NOT_SWEPT`, and the flow scans it in both themes.
  - Budget: 25s or less.
- **D9:** an agent Playwright click-through on staging (`dec-d9-substitute`).

## Decisions (owner approval: changes who teaches a child)

The owner approved the spec and answered Q1-Q3 as recommended on 2026-11-22.

- **Q1. May staff assign a teacher the matching rule refuses?** Answered: **No**, as recommended. For example, a teacher of
  the other gender, or one with no overlapping hours.
  - *Recommended:* **No.** Staff assign only teachers who pass the same rule as a teacher's
    accept. The gender preference is the family's stated wish, and with no overlap no
    lesson can be booked. A student nobody can take stays waiting, marked "No teacher can
    take this student", so staff know to recruit or talk to the family.
- **Q2. May staff assign a teacher who declined this student, and does the teacher have to
  agree in the app?** Answered: **Yes, and no in-app consent**, as recommended.
  - *Recommended:* **Yes, and no in-app consent.** The decline is shown, and staff agree
    it with the teacher outside the platform first. A decline already means "not now"
    rather than a ban (ISSUES, C1: closed as intended).
- **Q3. Is it acceptable that nobody is notified until `ntf-matching-notifications`
  ships?** Answered: **Yes**, as recommended. The family sees the teacher on `/account`, and the teacher sees the student in
  their assignments.
  - *Recommended:* **Yes.** Staff tell the teacher directly.
