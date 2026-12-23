---
spec: docs/superpowers/specs/2026-12-23-cur-content-moderation-followup-design.md
status: approved
---

Size S. Repos: backend and meta (docs). Worktrees `backend-cur-content-moderation-followup` and
`meta-cur-content-moderation-followup`, branch `feat/cur-content-moderation-followup`, off
`origin/main` (backend a5b2016 or later) and `origin/master`. No migration, no dashboard change.

Each step: write the test, see it red, write the code, see it green, commit. Focused runs:
`_tools/backend-gate.sh <wt> <test path>`.

## Steps

### Backend

1. [ ] **Retention first.** In `kaleem/content/tests/test_moderation_retention.py`, let `_report`
   take a `resource` and `_takedown` a `resource`, then add:
   - `test_a_report_is_kept_while_its_resource_is_still_removed`: `removed` and `dismissed`,
     resolved five years ago, standing takedown; the purge returns 0.
   - `test_a_report_goes_twelve_months_after_the_restore`: `EDGES` on `restored_at`, the report
     resolved three years ago; the report and the takedown are kept or gone together.
   - `test_a_report_resolved_after_the_restore_runs_its_own_twelve_months`: `EDGES` on
     `resolved_at`, restored three years ago.
   - `test_a_removed_again_resource_keeps_its_reports`: an old restored takedown and a standing one.
   - `test_a_report_of_a_deleted_resource_follows_its_own_clock_again`: delete the resource through
     `services.delete_resource` while its takedown stands; `EDGES` on `resolved_at`.
   - `test_a_takedown_of_a_gone_resource_keeps_no_other_report`: a takedown restored yesterday with
     `resource=None` beside an old dismissed report on another resource, which goes. This pins the
     `NOT IN (NULL)` trap.

   In `tests/test_staff_resource_reports.py`, `test_a_resource_removed_long_ago_can_still_be_restored`:
   remove through the API, age the report and takedown 400 days, purge, then the closed queue lists
   the report, the review is 200 with the takedown, and restore is 200.

   Code, `moderation.purge_moderation_records`: leave out reports for which a takedown on the same
   resource is standing or was restored after the cutoff, as a correlated
   `~Exists(... OuterRef("resource_id") ...)`, not `exclude(resource_id__in=...)`. Update its
   docstring.
2. [ ] **Beat entry.** `tests/test_beat_schedule_followups.py`: add
   `"content-purge-moderation-records": ("kaleem.content.tasks.purge_moderation_records", "3", "41")`
   to `FOLLOWUPS`. Then the entry in `config/settings/base.py`, and drop "Not in
   `CELERY_BEAT_SCHEDULE` yet" from the docstring in `content/tasks.py`. **Never commit this before
   step 1.**
3. [ ] **`rights_version` required.**
   - `test_resource_api.py`: `test_an_upload_without_a_rights_version_is_a_400_on_that_field`, in
     English and with `Accept-Language: ar`: the reload message, no `Resource`, no `UserUpload`.
   - `test_resource_services.py`: `test_an_upload_without_a_rights_version_records_none` is
     replaced: `None` joins the refused versions in the parametrized test.
   - Code: `FileCreateSerializer.rights_version` loses `required=False` and gets the service's
     message for `required`, from one module-level `gettext_lazy` constant in `services.py` that
     `_rights_version` raises too; `allow_blank=True` stays, so the service still judges a blank.
     `create_file_resource` takes `rights_version: str` with no default; `_rights_version` loses
     its `None` branch; the view reads `data["rights_version"]`. Update both comments that say
     "optional for one release" or name the previous bundle.
   - Existing callers send the version: the helpers in content's `tests/moderation.py`,
     `test_resource_api.py`, `test_resource_services.py`, `test_resource_assignment_services.py`,
     `test_personal_data.py` (one expected export value changes), `test_seed_e2e_resources.py`,
     `test_seed_e2e_resource_assignment.py`, and curriculum's `test_lesson_resource_api.py`,
     `test_lesson_resource_services.py`, `test_seed_e2e_curriculum.py`. Use one shared constant in
     content's `tests/files.py`. In `test_resource_api.py`, the refusal tests that post a file
     must send it too, or they pass for the wrong reason.
4. [ ] **Full gate:** `_tools/backend-gate.sh <wt>`, with `makemigrations --check` clean and the
   import contracts unchanged.

**Mutation checks** (revert, see red, restore): the whole `~Exists` (still-removed test and the API
test red); only its "restored after the cutoff" half (restore edges red); `Exists` swapped for an
unfiltered `exclude(resource_id__in=...)` (gone-resource test red); the beat entry; the
serializer's `required` (missing-version test red).

### Meta

5. [ ] **Docs**, exactly the spec's "Documents" list. Schedule rows: replace "its nightly schedule
   is [owed: ...]" with "nightly [C:backend/config/settings/base.py]". Keep every source tag. Add
   the follow-up to the legal index's paragraph on the resource text. Remove the `ISSUES.md` entry.
   No D3 row change; `STATE.md`, the journal and the pin are the conductor's.

## Risks

- **Order.** With the beat entry but not step 1, an old report could be purged under a standing
  removal. Both ship in one backend PR, step 1 first. Nothing on staging is near 12 months old.
- **The deploy window.** The previous colour still accepts a missing version, and knows the task
  name. During the switch its worker may run the old purge once; no row is old enough to matter.
- **An old open tab** gets the 400 until it reloads. One release has passed, which is the agreed
  window.
- **Rollback** is safe: no schema change. The old code ignores the extra rule and field.
- **Scope.** If a deletion date turns out to be wanted for the deleted-resource clock, that is a
  migration: stop and escalate.

## Verification

- Full backend gate green, `gitleaks-range.sh` clean, no coverage floor touched.
- CI e2e green, with the five upload specs named in the log.
- Staging, by the conductor: `content-purge-moderation-records` is in the beat table at 03:41 and
  the first run returns 0. As the pool teacher, an upload without `rights_version` answers 400;
  with it, 503 `storage_not_configured` until the bucket exists, which shows the check passed.
- Owed and not blocking: `hg-counsel-review` of the changed retention wording.
