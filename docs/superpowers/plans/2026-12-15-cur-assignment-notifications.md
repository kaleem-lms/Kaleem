---
spec: docs/superpowers/specs/2026-12-15-cur-assignment-notifications-design.md
status: approved
---

# Plan: cur-assignment-notifications

Starts once the owner approves the spec (`dec-spec-approval`: new user-facing behaviour,
children's data) and with it `dec-cur-notify-recipients`.

Branch `feat/cur-assignment-notifications` in `backend-cur-assignment-notifications` and
`dashboard-cur-assignment-notifications` (runbook section 1, from `origin/main`), plus this
meta worktree. Backend base 48687e5 or later (has `assign_resource` and `assign_lessons`).

No migration, no dependency change, no import-linter change, no env var, no beat slot, no
floor edit (dec-floor-ownership). Shared files: `kaleem/curriculum/services.py` and
`kaleem/content/services.py`, where only the bodies of `assign_lessons` and
`assign_resource` change. Tests run only through `_tools/*-gate.sh`.

## Steps

### Backend: lessons

1. [ ] **Red: kinds.** New `kaleem/curriculum/tests/test_assignment_notices.py`:
   `test_kinds_are_registered` (both keys; student `{"in_app","email"}`, parent
   `{"email"}`; `mandatory=False`; params `{}`; titles as in the spec).
2. [ ] **Green.** New `kaleem/curriculum/notices.py` (keys, `LINK = "/curriculum"`,
   `register_kinds()`), called from `CurriculumConfig.ready()` after `personal_data`.
3. [ ] **Red: who is told.** In the same file, with the `links` fake teaching-port fixture
   from `kaleem/curriculum/tests/conftest.py`, `django_capture_on_commit_callbacks` and the
   real email adapter (the `real_email` fixture of `kaleem/messaging/tests/test_notices.py`).
   Assert through `notifications.services.list_feed` and `mail.outbox`, never
   `notifications.models` (its mirror contract):
   - `test_one_notice_per_student_per_call` (3 lessons x 2 students: one feed row and one
     email each, link `/curriculum`).
   - `test_each_parent_gets_one_email_and_no_feed_row` and
     `test_parent_of_two_students_is_told_once`.
   - `test_repeat_call_notifies_nobody`; `test_only_students_with_a_new_lesson_are_told`.
   - `test_withdraw_then_reassign_notifies_again`; `test_withdraw_notifies_nobody`.
   - `test_refused_call_writes_no_notice` (untaught student; lesson outside the course).
   - `test_teacher_is_never_told` (teacher linked as the student's parent).
   - `test_rollback_leaves_no_notice_and_sends_nothing` (assign inside an outer
     `transaction.atomic()` that raises).
4. [ ] **Green.** In `assign_lessons`, under the course lock: read the ids of existing
   target pairs, `bulk_create` as now, read the target rows not in that set, and pass
   their `(id, student_id)` to `notices.notify_lessons_assigned(teacher_id, rows)`. The
   helper returns early on no rows, builds the two recipient lists (minus the teacher) and
   makes one `notify()` per kind with key `lesson-assignment:<min id>`.
5. [ ] **Mutation-check** step 3: drop the `notify` call (red), and notify every target
   student instead of the new ones (`test_repeat_call_notifies_nobody` and
   `test_only_students_with_a_new_lesson_are_told` red). Restore, green.

### Backend: resources

6. [ ] **Red.** New `kaleem/content/tests/test_resource_assignment_notices.py`: the same
   cases for `assign_resource` (no lesson-outside-course case; the untaught student and
   another teacher's resource instead), link `/resources`, key `resource-assignment:<id>`.
   The `links` fixture is in `kaleem/content/tests/conftest.py` already.
7. [ ] **Green.** New `kaleem/content/notices.py`, registered from `ContentConfig.ready()`,
   called from `assign_resource` the same way.
8. [ ] **Mutation-check** step 6 as in step 5.

### Backend: copy and rendering

9. [ ] **Red then green.** `test_email_names_nobody` in both notice test files: send through
   the real adapter (`real_email`) with the recipient's language `en` and then `ar`; the subject is the
   title, the link is `FRONTEND_URL` + the kind's link, and no student, parent or teacher
   name or lesson/resource title appears. Add the four msgids, Arabic drafts, to
   `kaleem/curriculum/locale/ar/LC_MESSAGES/django.po` and
   `kaleem/content/locale/ar/LC_MESSAGES/django.po` (`msgctxt "notification"`), and mark
   them for `hg-arabic-review`.

### e2e fixture (backend)

10. [ ] **Red.** New `kaleem/scheduling/tests/test_seed_e2e_assignment_notices.py`
    (precedent `test_seed_e2e_booking_notices.py`): refuses with `DEBUG=False`; after two
    runs the teacher teaches the student (`teaching.student_ids_taught_by`), the parent is
    linked, the teacher owns exactly one course "E2E Notice Course" with one lesson, and
    the student holds no lesson.
11. [ ] **Green.** `seed_e2e` gains `e2e.assign.teacher@kaleem.test` (E2E Assign Teacher),
    `e2e.assign.student@kaleem.test` (E2E Assign Student) and
    `e2e.assign.parent@kaleem.test` (E2E Assign Parent, linked with `_link_guardian`).
    New `kaleem/scheduling/management/commands/seed_e2e_assignment_notices.py`, modelled on
    `seed_e2e_booking_notices` up to the accepted match (pool, subject, availability, dev
    subscription, `sync_match_requests`, accept) with no weekly time; deletes and recreates
    the course through `curriculum.services`. Append `seed_e2e_assignment_notices` to
    `config/e2e_seeds.txt`. The resource is not seeded (scheduling may not import content):
    the flow creates a link resource itself.

### e2e flow (dashboard)

12. [ ] New `e2e/accounts/assignment-notices.ts` (`ASSIGNMENT_NOTICE_ACCOUNTS`), spread into
    `ACCOUNTS` in `e2e/fixtures.ts`.
13. [ ] New `e2e/assignment-notices.spec.ts`, serial, `retries: 0`, timeout 60 s, one flow:
    `clearInbox` for the parent; sign in as the student and count bell rows per student
    title (via `GET notifications/` with `page.request`); sign in as the teacher, and with
    the `X-CSRFToken` cookie lookup of `call-diagnostics.spec.ts`, `POST` a link resource,
    assign it, and assign the seeded lesson; sign in as the student, reload, open the bell:
    each title's row count is one higher, the links are `/curriculum` and `/resources`, and
    clicking the lessons row shows the "Your lessons" heading; `waitForMail` the parent's
    "New lessons were shared with your child", `linkIn(mail, "/curriculum", baseURL)`, and
    no account's name in `mail.text`; sign in as the parent: the bell has no row with
    either parent title.
14. [ ] **Mutation-check** the flow in a local e2e slot if one is free (runbook section 2,
    optional): with the `notify` call removed from `assign_lessons` it goes red at the
    count. If no slot runs it, say so in the hand-back; CI is the authority.

### Gates, docs, hand-back

15. [ ] Full `backend-gate.sh` and `dashboard-gate.sh` (the dashboard gate proves the e2e
    file type-checks and lints).
16. [ ] Meta: `docs/architecture/notifications.md` Producers gains a curriculum and content
    table (kind, sent by, channels, link, dedupe key); one line each in `curriculum.md` and
    `content.md`; the CLAUDE.md D3 row for the flow, saying exactly what it does not cover.
17. [ ] Merge `origin/main` (never rebase), re-run the gates, hand back per runbook
    section 3.

## Risks

- **Shared files.** `curriculum/services.py` and `content/services.py` are touched by other
  curriculum units. Only two function bodies change, so a conflict is local; merge, not
  rebase.
- **Notifying too much.** Telling every target instead of the new rows would re-send on
  every dialog save. Steps 3 and 5 pin it, mutation-checked.
- **Blue-green window.** An email the previous colour's worker picks up ends
  `unknown_kind`; the bell row survives. Accepted, as for every producer.
- **e2e on a reused database.** Earlier runs leave bell rows; the flow counts before and
  after rather than looking for a row by title. The parent mail is guarded by
  `clearInbox` first.
- **Seed drift.** The account emails live in `seed_e2e` and the accounts file; step 10's
  test and the sign-ins in the flow catch a mismatch.

## Verification

Each step's tests through `backend-gate.sh <file>`; the mutation checks in steps 5, 8 and
14; full gates in step 15; CI's e2e job is the authority for the flow. After deploy, the
staging check (D9, agent Playwright substitute): assign a lesson to a pool student and see
the bell item. The staging email stays "not configured" until the SMTP credentials step.
