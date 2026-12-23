---
spec: docs/superpowers/specs/2026-12-23-cur-content-moderation-design.md
status: approved
---

Size M. Repos: backend, dashboard, meta (docs). Worktrees per runbook section 1:
`backend-cur-content-moderation`, `dashboard-cur-content-moderation`, branch
`feat/cur-content-moderation`.

**Base.** Build on `msg-unsent-file-hold` (content migration `0006`, `hold_upload`) and
`plat-staff-read-coverage` (the staff-`GET` audit check). If either is not on `origin/main` at the
start, merge its branch and tell the conductor: this unit then lands after it. If another content
migration lands first, renumber ours; no merge migration.

Each step: write the test, see it red, write the code, see it green. Focused runs:
`_tools/backend-gate.sh <wt> <test path>` and `_tools/dashboard-gate.sh <wt> <test path>`.

## Steps

### Backend (`kaleem/content` unless said)

1. [ ] **Models and migration `0007`.** `tests/test_moderation_models.py`: one open report per
   reporter and resource, a second allowed once closed; one unrestored takedown per resource;
   deleting a resource nulls both links and keeps the rows. Then `models.py` and the migration.
   Extend `test_resource_admin.py`: neither table is registered.
2. [ ] **Rights version.** `test_resource_services.py`, `test_resource_api.py`: a known version is
   stored, an unknown one is a 400 on `rights_version` with nothing stored, a missing one stores
   `""`. `RIGHTS_VERSIONS` (a frozenset) in `policy.py`; the field in `FileCreateSerializer`.
3. [ ] **Reports.** New `reports.py` (reporting, the visibility queryset, the open-report check)
   imports only models and platform, so `services.py` can use it and re-export the public calls and
   the throttle without an import cycle. `tests/test_resource_reports.py`: `report_resource` snapshots
   title, kind and link; a repeat returns the open one; bad reason, note of 1,001, non-string
   note; a removed or deleted resource is `NotFoundError`; `my_resource_reports` gives the newest
   per resource. `tests/test_resource_reports_api.py`: student and parent 201 then 200; unrelated
   user, unheld and unknown give equal 404 bodies, also with an invalid body; CSRF; 429 at the
   real rate with `override_settings`. Add `resource-report` to `base.py`, `local.py`, `test.py`.
4. [ ] **Curriculum route.** `curriculum/tests/test_lesson_resource_reports_api.py`: works for a
   held lesson, for the student and the parent; a withdrawn lesson, a detached resource and a
   stranger get the same 404; it shares the throttle budget with step 3's route. Factor the holder
   check out of `lesson_resource_download_url` and use it in both.
5. [ ] **Removed and deleted are invisible.** `tests/test_resource_visibility.py`, parametrized
   over every function in the spec's "One rule" list: visible, removed, restored, deleted. In
   curriculum, `test_lesson_resource_services.py`: a removed resource leaves the student's lesson
   and the teacher's tree, cannot be attached, returns on restore, and stays off a lesson whose
   resources were changed meanwhile. The one queryset in `reports.py` carries the rule. Pin query counts.
6. [ ] **Delete while reported.** Delete keeps the row, holds the upload, removes assignments and
   answers 204 with the same body as any delete; resolving the last open report deletes the row
   now and the object on commit; an earlier resolve does not. A `transaction=True` two-thread test
   races report against delete: either the report exists and the file is held, or the reporter
   gets the 404. Update `seed_e2e_resource_assignment` and `seed_e2e_resources` to clear their own
   teacher's reports first, or their upload sweep hits `PROTECT`.
7. [ ] **Staff services and routes.** `tests/test_staff_resource_reports.py`: queue order, both
   tabs, 90 days plus still-removed; review 404 once dismissed; dismiss closes one, remove closes
   all; message required for `other`; `removed` on a deleted resource and a second resolve are
   409; restore needs a note, 409 when already restored or the resource is gone. The file opens
   while open or removed only. For every `GET`: 403 for each non-staff role, the `StaffRead` row's
   action and subjects, no row for an empty queue, and a failing `record` returns no data.
   Logic in `moderation.py`, which imports `services`; routes in `api/staff_views.py`; `record` is called inside each `get` so the coverage check sees it.
8. [ ] **Notices.** `tests/test_moderation_notices.py`: removed and restored tell the teacher once
   per takedown; no title, reason or name in the feed row or either email part; `resource_removed`
   ignores an opt-out; a rolled-back removal sends nothing. `notices.py`, `apps.py`.
9. [ ] **Personal data and retention.** `content.moderation` hooks with
   `assert_hooks_honour_contract`; erase refused with `erasure_on_hold` and nothing changed;
   blanking; staff notes absent from the export. `purge_moderation_records` at the day before,
   the day and the day after 12 months for each clock; a standing takedown and an open report are
   kept; twice is the same as once. New `tasks.py`; no beat entry in this release.
10. [ ] **Arabic catalogues** (`content/locale/ar`, and curriculum's if a string is added), then
    the full backend gate.

10a. [ ] **Staff alerts** (owner's addition). `tests/test_moderation_notices.py` and
    `messaging/tests/test_report_alerts.py`: one alert per new report to every active staff user,
    in app and email, none for a repeat or a refused report, nothing but the fixed title and the
    link in the row and the email, nothing on rollback, and a raising email dispatch still answers
    201. `content/notices.py`, `messaging/notices.py`; the call sits in the report's transaction.
10b. [ ] **Open-report counts.** `platform/tests/test_staff_queues.py`,
    `analytics/tests/test_admin_overview.py` and `test_staff_overview_api.py`:
    `open_resource_reports` and `open_message_reports` count open reports only; staff only; no
    `StaffRead` row. `platform/staff_queues.py`, registered from the two `AppConfig.ready()`.

### Dashboard

10c. [ ] **Home tiles.** `StaffOverviewPanel.test.tsx`, `api.test.ts`: the two numbers and their
    links, en and ar. `home-staff.spec.ts` gains the two keys.

11. [ ] **Rights box.** `RightsConfirm.test.tsx`, `ResourceUpload.test.tsx`: the picker is
    disabled until ticked, the upload body carries `rights_version`, unticking disables again. A
    test pins the English wording to the version, so changing one without the other fails.
12. [ ] **Report.** Schemas, api and queries for the two report routes and `mine`.
    `ReportResource.test.tsx`: reasons, note counter, each `error_code`, reported and closed
    states, focus return. Mount it in `AssignedResourceRow` and `LessonResourceItem`;
    `/curriculum`'s loader also loads `resources`. A teacher's rows have no Report button.
13. [ ] **Removed row.** `ResourceRow.test.tsx`: date, reason, message, and only Delete left.
    `LessonResourcesDialog.test.tsx`: a removed resource is not offered.
14. [ ] **Staff pages.** `features/admin/resources` and the route, modelled on
    `features/admin/messaging`; tests as the spec lists, including no refetch on focus with stale
    data. Card on `StaffHomePage`, `staffResources` in `i18n-namespaces.ts` and the `/staff`
    loaders, regenerate `routeTree.gen.ts` with `pnpm exec vite build`.
15. [ ] **e2e.** `e2e/support/resource-rights.ts` (tick the box) used in `resources`,
    `resource-assignment`, `curriculum-resources` and `phase-exit-curriculum`; then
    `resource-moderation.spec.ts` with the spec's five flows, unique titles per run. Add
    `/staff/resource-reports` to `e2e/routes/admin.ts` and the review route to `NOT_SWEPT`. Then
    the full dashboard gate, including the bundle budget.

### Meta

16. [ ] **Docs.** The legal-draft edits the spec lists, each fact tagged to its source file;
    `docs/architecture/content.md`, `curriculum.md`, `notifications.md`; the D3 row text, sent to
    the conductor.
17. [ ] **Follow-up PR, one release later** (conductor schedules it): the beat entry in a free
    slot, with its line in `tests/test_beat_schedule_followups.py`; and `rights_version` required
    (400 when missing).

**Mutation checks** (revert, see red, restore): the two staff-alert calls; the open-only filter of
each count; the holder check on both report routes; the
removed filter in `get_resources` and in `student_resource_download_url` (e2e flow 4 must go red
with the list filter off); the row lock in delete; each `staff_reads.record` call; the erase
refusal; the picker's `disabled`.

## Migrations

`content/0007_resource_moderation`: two columns on `Resource`, two tables. Both columns need a
database default or null (`rights_version` with `db_default=""`, `deleted_at` null), because the
previous release still inserts resources during the switch.

## Risks

- **A read path that skips the rule** would still show a removed resource. Step 5's list is
  parametrized and curriculum has only two entry points; the reviewer greps `Resource.objects`.
- **The deploy window.** For a few minutes the previous colour does not know about removal or
  held deletions. Nothing is removed before the new staff page is live, so there is nothing to
  hide yet. A rollback after a removal would show it again: note this in the hand-back.
- **Shared e2e accounts.** The specs above use `e2e.teacher`'s library, and
  `resource-assignment.spec.ts` expects the student's list to be empty at its end. The new spec
  sorts after it and deletes what it made; assert on titles, never on totals.
- **`content/services.py` is 824 lines.** The new logic goes in `reports.py` and
  `moderation.py`; no other refactor (D10).
- **Scope.** If staff need to act on a resource nobody reported, stop and escalate.

## Verification

- Full `backend-gate.sh` and `dashboard-gate.sh` green, `makemigrations --check` clean,
  `lint-imports` unchanged, `gitleaks-range.sh` clean, no floor touched.
- CI's e2e log names all five new flows and the four edited specs.
- Staging, by the conductor with pool accounts, in both themes, Arabic and 320 px: with a link
  resource, since uploads there answer 503 until the bucket exists: report as the parent, remove
  as staff (the staff test account, on only during the check), confirm it is gone for the
  student, restore, delete. The rights box shows and enables the picker.
- Owed and not blocking: `hg-counsel-review`, `hg-arabic-review`, the phone pass, a file upload
  on staging.
