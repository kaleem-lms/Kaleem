---
spec: docs/superpowers/specs/2026-12-24-cur-ended-teacher-freeze-design.md
status: draft
---

Size M. Repos: backend, dashboard, meta. Worktrees `<repo>-cur-ended-teacher-freeze`, branch
`feat/cur-ended-teacher-freeze`. Grounded on backend `649985f`, dashboard `652363f`.

Each step: write the test, see it red, write the code, see it green, commit. Focused runs:
`_tools/backend-gate.sh <wt> <test path>`, `_tools/dashboard-gate.sh <wt> <test path>`.
Steps 2 to 4 come before step 5, so nothing is announced until every handler exists.

## Steps

### Backend

1. [ ] **Port.** `kaleem/platform/teaching.py`: `register_link_ended`, `link_ended`.
   Tests, `platform/tests/test_teaching.py`: handlers run in `order`; the same registration twice
   is a no-op, a different function under one name raises; `link_ended` outside `atomic()` raises;
   a handler's exception reaches the caller.
2. [ ] **Content.** Migration `0008_keptresource`. Files: `models.py`, `reports.py`, `services.py`,
   `moderation.py`, `apps.py`, `personal_data.py`, `api/serializers.py`.
   New `tests/test_kept_resources.py`:
   - `test_the_end_turns_every_held_resource_into_a_copy` (and leaves other students' rows alone)
   - `test_a_later_edit_does_not_reach_the_copy`: title, description, category, address
   - `test_a_deleted_resource_still_downloads_for_its_holder`, and it is gone from the library and
     from students who are taught now
   - `test_the_last_copy_takes_the_deleted_resource_and_its_file`, with the open-report orders:
     copy dropped first, report resolved first
   - `test_a_takedown_hides_the_copy_and_a_restore_returns_it`: live resource, deleted resource,
     and a resource already removed when the teaching ended
   - `test_staff_can_remove_a_deleted_resource_only_while_a_copy_exists`, with no teacher notice
   - `test_a_holder_reports_the_copy`: the report has the copy's title and address
   - `test_giving_it_again_replaces_the_copy`; `test_the_roster_does_not_list_a_copy`
   - `test_running_twice_changes_nothing`
   - `test_an_assign_racing_the_end_is_copied_or_refused` (`transaction=True`, two connections)

   Code: the handler locks the teacher's resources by id, then reads the held rows. The keep-or-
   destroy rule is one helper beside `destroy_resource_row`. `reports._file` takes the title and
   address to store from its caller, so a copy and a live resource share it.
   Personal data: `content.kept_resources`, erase order 700 (a student's copies, a teacher's
   copies), before `content.resources` (800). Extend `tests/test_personal_data.py`.
3. [ ] **Curriculum.** Migration `0009_keptlesson_keptlessonresource`. Files: `models.py`,
   `services.py`, `apps.py`, `personal_data.py`. New `tests/test_kept_lessons.py`:
   - `test_a_later_change_does_not_reach_the_copy`, parametrized: rename course, unit, lesson; edit
     the text; reorder; delete lesson, unit, course; detach, attach, reorder resources
   - `test_the_copy_keeps_order_subject_dates_and_resources`
   - `test_a_kept_lesson_can_be_marked_done_and_undone`: one event for one mark
   - `test_download_and_report_go_through_the_copy`; a takedown hides it there too
   - `test_giving_a_lesson_again_replaces_the_copy_and_keeps_the_done_date`, and releases only
     copies no other kept lesson uses
   - `test_a_second_end_keeps_the_newer_version_and_leaves_older_copies`
   - `test_live_and_kept_lessons_of_one_course_share_one_heading`
   - `test_query_count_does_not_grow_with_lessons`

   Hook `curriculum.kept_lessons` (export and erase). Extend `tests/test_personal_data.py`.
4. [ ] **Messaging.** Migration `0005_chatmembership_reads_up_to_message_id` (nullable). Files:
   `models.py`, `policy.py`, `services.py`, `apps.py`, `personal_data.py`, `api/serializers.py`.
   - `test_policy.py`: rows for the two new facts; a removed member stays `NONE`.
   - New `test_ended_teaching.py`: history, polling (`unsent_ids` too), attachment and message
     report stop at the bound; posting is 403; `list_chats` gives `former`, null unread, the bounded
     `last_message_at` and the members at that time, never a later joiner; parent of a former minor
     (yes), of an adult (no), of a former and a current member (whole group); removed by the
     teacher, then the teaching ends (nothing); re-add reads all; no notice and no live update after
     leaving; a direct chat is unchanged; query count does not grow with groups.
   - `test_chat_retention.py`: a group whose seats ended this way still runs on the same clock.

   Code: one function applies the bound to a message queryset, and every read uses it. Erasing a
   former member clears the bound.
5. [ ] **Scheduling announces.** `matching._end_locked`, `personal_data.erase_lessons`, `admin.py`
   (`has_delete_permission` false for `TeacherAssignment`), and
   `management/commands/freeze_ended_teaching.py`.
   - `test_teacher_change.py`: end and change announce once, in the transaction, with the end time;
     two subjects, only the second end announces; a failing handler leaves the assignment active.
   - `test_booking_cancel.py`: ending the weekly time announces nothing.
   - `test_personal_data.py`: erasing either side announces each active pair. The registry runs
     `curriculum.*` and `messaging.*` before `scheduling.lessons` (same order, by name) and
     `content.*` after it (700, 800), so nothing copied during an erasure survives it; step 6 pins
     that from the outside.
   - `test_admin.py`: no delete. New `test_freeze_ended_teaching_command.py`: old pairs frozen,
     active pairs untouched, second run a no-op, messages bounded by the recorded end date.
6. [ ] **Whole flow.** New `backend/tests/test_ended_teaching_wiring.py`, real modules, no stubs:
   the staff end, then the teacher's edit, delete and group message; the student's and parent's
   answers over HTTP; then `erase_user` for the teacher, and for the student, leaves no kept row and
   no stored object.
7. [ ] **Access matrix**, `backend/tests/test_object_access_matrix.py`. In the world, `former` gives
   `minor` a course and a file and makes a group with a message, then the teaching ends through
   `matching.end_assignment` (not the `_end` shortcut), then `former` edits the lesson, deletes the
   file and posts nothing more. New cases, everyone else refused:

   | Route | Allowed |
   | --- | --- |
   | `curriculum/students/<id>/lessons/`, the former teacher's lesson | minor, parent: 200, the old text |
   | `…/lessons/<id>/resources/<id>/download/` and `reports/` | minor, parent |
   | `content/students/<id>/resources/<id>/download/` and `reports/` | minor, parent |
   | `curriculum/lessons/<id>/completion/` put, delete | minor |
   | `messaging/chats/<group>/messages/` get | minor, parent, former: 200 |
   | the same, post | nobody: minor, parent, former 403 |
   | withdraw from the former student (lesson, resource) | nobody: 404 |

   Existing former-teacher cases keep their answers.
8. [ ] **Seeds.** `identity` `seed_e2e`: teacher, student (a child), parent. `scheduling`
   `seed_e2e_teaching_end`: the assignment. `curriculum` `seed_e2e_teaching_end_lessons`: a course,
   a lesson with a PDF, one resource given directly. Both lines at the end of
   `config/e2e_seeds.txt`, in that order. Re-seeding converges because giving again replaces a
   copy. One test each.
9. [ ] **Full gate:** `_tools/backend-gate.sh <wt>`; import contracts unchanged.

### Dashboard

10. [ ] `messaging/schemas.ts` (`former?: boolean` on a group), `ReadOnlyNotice.tsx`, its test:
    student text, parent text, and the current texts when the field is absent.
11. [ ] Delete-dialog text in `locales/{en,ar}/{resources,curriculum}.json`; update the tests that
    quote it. `messaging.json` en and ar.
12. [ ] `admin/resources/schemas.ts` (`kept?: boolean`) and `ResourceReportReview.tsx`: Remove is
    offered for deleted and kept, not for deleted alone. Text for that state, en and ar.
13. [ ] **e2e** `e2e/teaching-end.spec.ts` with `e2e/accounts/teaching-end.ts`: the spec's two
    flows, serial, `retries: 0` (flow 1 ends the seeded teaching). The teacher makes the group in
    the test. Record the lesson text and file bytes before the end, so the comparison is real.
14. [ ] **Full gate:** `_tools/dashboard-gate.sh <wt>`.

### Meta

15. [ ] ADR (number from the conductor; 0083 when written): the freeze, the port's new call, why a
    copy in the transaction, the teacher-erasure rule; amends `dec-cur-ownership` and ADR-0072
    point 6, extends ADR-0049. Add "amended by" to 0072 and 0049.
16. [ ] `docs/architecture/{curriculum,content,messaging,scheduling,platform}.md`; `CLAUDE.md` D3 row;
    `docs/runbook/deploy.md`: the one-off command. Drafts in `docs/decisions/2026-12-16-*`: a row in
    the retention schedule, one line each in the privacy notice and terms section 9.

## Mutation checks

Revert, see red, restore: the call in `_end_locked`; the "no active one left" condition; each
handler's registration; the copy check in the destroy helper; the takedown filter in
`visible_copies`; the bound in each message read; the bounded `last_message_at` and members; the
course and resource locks (race test). For e2e, a backend whose handlers do nothing must turn
flow 1 red on the old text.

## Risks

- **The deploy window.** New tables and one nullable column, in one release. An old-colour request
  after a new-colour end does not see kept rows until it is drained; nothing is lost. An old-colour
  end is caught by the command. An old-colour delete of a kept resource fails on the foreign key and
  changes nothing.
- **Rollback** after a teaching link has ended: the old code does not read kept rows, so those
  students would not see those lessons until roll-forward. The rows stay. Prefer a forward fix.
  Run `freeze_ended_teaching` again after rolling forward from any rollback past this release.
- **A handler failure blocks a teacher change.** Intended. It surfaces as an error to staff and
  leaves everything as it was.
- **Deadlock.** Order is assignment, course, resource, chat. Never take a course lock while holding
  a resource lock.
- **Migration numbers.** One owner per app at a time; renumber at the freshness step.
- **Scope.** A label for kept items, or a clock on copies, is a new decision: stop and escalate.

## Verification

- Both full gates green, `gitleaks-range.sh` clean on each repo, no coverage floor touched.
- CI green, `teaching-end.spec.ts` in the e2e log.
- After the deploy, by the conductor: run `freeze_ended_teaching` twice (the second reports zero).
- Staging, with pool accounts, both themes, Arabic and 320px: end a pool teaching link, edit the
  lesson as the teacher, reload as the student and the parent. File download needs the bucket, so
  until the credentials step check a link resource instead.
- Owed: `hg-arabic-review` of the new texts; `hg-counsel-review` of the retention row.
