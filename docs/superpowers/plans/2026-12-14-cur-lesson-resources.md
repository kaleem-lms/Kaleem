---
spec: docs/superpowers/specs/2026-12-14-cur-lesson-resources-design.md
status: approved
---

# Plan: cur-lesson-resources

Starts once the owner approves the spec. Branch `feat/cur-lesson-resources` in
`backend-cur-lesson-resources` and `dashboard-cur-lesson-resources` (runbook section 1, from
`origin/main`), plus this meta worktree. Bases: backend 7790060 or later, dashboard 62f1dff
or later.

One migration (`curriculum/0008_lessonresource`). No dependency change, no floor edit
(dec-floor-ownership). `kaleem/curriculum/models.py` and `services.py` are shared files:
append new sections, and touch `_tree` and `get_student_curriculum` only where `resources`
is added. Tests run only through `_tools/backend-gate.sh` and `_tools/dashboard-gate.sh`.

## Steps

### Backend

1. [ ] **Red: content read.** `kaleem/content/tests/test_resource_services.py`:
   `test_get_resources_is_owner_scoped`, `test_get_resources_omits_absent_ids`,
   `test_get_resources_is_one_query`.
2. [ ] **Green:** `content.services.get_resources(owner_id, resource_ids)` over `_resources`.
3. [ ] **Red: model.** `kaleem/curriculum/tests/test_models.py`:
   `test_lesson_resource_pair_is_unique`, `test_lesson_resource_position_is_unique_at_commit`,
   `test_deleting_a_lesson_unit_or_course_removes_its_resource_links` (parametrized).
4. [ ] **Green: model and migration.** `LessonResource` as the spec says; generate with
   `makemigrations curriculum -n lessonresource` through the gate compose file.
   `test_migrations.py`: 0008 applies after 0007.
5. [ ] **Red: services.** New `kaleem/curriculum/tests/test_lesson_resource_services.py`
   (resources made through `content.services` against `LocalUploadsStorage` on a temp dir,
   real PDF fixtures):
   - `test_attach_appends_last`, `test_attach_twice_is_a_no_op`,
     `test_detach_removes_and_renumbers`, `test_detach_absent_is_a_no_op`.
   - `test_reorder_exact_set_rewrites_positions`,
     `test_reorder_stale_set_conflicts_and_writes_nothing` (missing, extra, duplicate).
   - `test_another_teachers_resource_is_not_found`, `test_unknown_resource_is_not_found`,
     `test_another_teachers_lesson_is_not_found` (all three writes).
   - `test_twenty_first_resource_is_refused_on_resource`.
   - `test_deleted_resource_vanishes_from_tree_and_student_view`,
     `test_next_write_prunes_unresolved_links`.
   - `test_tree_lists_resources_in_order`, `test_student_view_lists_resources_in_order`,
     `test_student_view_query_count_is_constant` (`django_assert_num_queries`, 1 vs 3
     lessons with resources, one teacher).
   - `test_student_keeps_resources_after_teacher_change` (fake teaching provider).
6. [ ] **Green:** the four services, `_tree` and `get_student_curriculum` filling
   `resources`, `MAX_LESSON_RESOURCES = 20`. Writes lock the course first, prune, then act.
7. [ ] **Red: download.** Same file: `test_download_for_student_and_parent`,
   `test_download_not_found_cases` (parametrized: stranger, lesson not held, resource not on
   lesson, deleted resource, link; one body).
8. [ ] **Green:** `lesson_resource_download_url`.
9. [ ] **Red: API.** New `kaleem/curriculum/tests/test_lesson_resource_api.py`: 403 without a
   teacher profile, CSRF enforced on the three writes (`enforce_csrf_checks=True`), 400/404/
   409 bodies, exact keys of a lesson's `resources`, download URL is absolute, stranger 404
   body equals unknown-id 404 body.
10. [ ] **Green:** serializers, views (`LessonResourcesView`, `LessonResourceView`,
    `LessonResourceOrderView`, `StudentLessonResourceDownloadView`), urls.
11. [ ] **Registry.** Extend `test_personal_data.py`: export lists ids in order; contract
    holds with `curriculum.LessonResource` in `COURSES_MODELS`. Then the code.
12. [ ] **Seed.** `test_seed_e2e_curriculum.py`: `e2e.teacher`'s resources are removed, another
    teacher's stay. Then `seed_e2e_curriculum` calls `content.services.list_resources` and
    `delete_resource` for that teacher.
13. [ ] **Arabic.** New messages in `curriculum/locale/ar/LC_MESSAGES/django.po`, plus the
    catalog test pattern the module uses.
14. [ ] **Contract.** `pyproject.toml`: remove `unmatched_ignore_imports_alerting = "warn"`
    and its comment from scheduling's contract. `lint-imports` stays green; mutation-check by
    adding a scratch `from kaleem.content.models import Resource` in
    `curriculum/services.py` (red) and removing it.
15. [ ] **Mutation checks** (revert, see red, restore): owner scope in `get_resources`, the
    hold check and the link check in download, the prune, the limit, `build_absolute_uri`.
16. [ ] Full backend gate.

### Dashboard

17. [ ] **Red:** `api.test.ts` (three writes and the download call, paths and bodies);
    `queries.test.tsx` (writes put the tree in the course query; 404/409 refetch).
18. [ ] **Green:** `schemas.ts` types, `curriculumApi` calls, hooks.
19. [ ] **Red:** `LessonResourcesDialog.test.tsx`: lists, add, remove, move up/down, limit
    disables Add with the reason, empty library links to `/resources`, error with retry, axe,
    RTL. `StudentLessons.test.tsx`: file and link rendering, download navigates, no list when
    empty, parent sees no write control. `DeleteResourceDialog.test.tsx`: the new sentence.
20. [ ] **Green:** the dialog, the `LessonRow` trigger, `LessonResourceList`, copy in
    `locales/{en,ar}/curriculum.json` and `resources.json`.
21. [ ] **e2e:** `e2e/curriculum-resources.spec.ts`, the three flows in the spec, serial,
    45 s, `retries: 0`. Mutation-check flow 3 against a build that skips the prune-on-read.
22. [ ] Full dashboard gate.

### Meta

23. [ ] `docs/architecture/curriculum.md` and `content.md`. The D3 table row and the
    journal/STATE lines are written at ship.
24. [ ] Merge `origin/main` into each feature branch (never rebase) right before hand-back.

## Risks

- **Sort order in e2e.** The spec relies on `curriculum-resources.spec.ts` running after
  `curriculum-completion.spec.ts` and before `curriculum.spec.ts` with one worker. If a later
  unit adds a `curriculum-*` file between them, flows can collide on `booked`. Mitigation:
  use Lesson B by name and always withdraw and delete in the last flow; the seed resets both.
- **Query count in the student view.** A naive per-lesson content call is N+1. The grouped
  call is tested with `django_assert_num_queries`.
- **Shared files.** `curriculum/models.py` and `services.py` move with other curriculum units;
  the conductor renumbers the migration at freshness.
- **Stale links.** Prune-on-write means dead rows can sit until the next write. They are
  invisible and bounded by the per-lesson limit; acceptable, and stated in the spec.

## Verification

- Every backend and dashboard step: its named tests red first, then green, through the gate
  scripts. Full gates green before hand-back. Each regression test mutation-checked.
- `lint-imports` green with the warn flag gone.
- e2e flows green in CI (the authority); optional local run in an e2e port slot.
- Staging click-through per `dec-d9-substitute` (both themes, Arabic RTL, 320 px) after
  landing; file download on staging waits for the bucket credentials (ADR-0062), link
  resources do not.
