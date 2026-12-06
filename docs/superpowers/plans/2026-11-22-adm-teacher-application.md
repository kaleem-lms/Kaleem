---
spec: docs/superpowers/specs/2026-11-22-adm-teacher-application-design.md
status: approved
---

## Setup

The owner approved the spec on 2026-12-06 (Q1 to Q8 as recommended, plus a CAPTCHA on `/apply`).

- **Worktrees:** `backend-adm-teacher-application` and `dashboard-adm-teacher-application`
  from `origin/main` on `feat/adm-teacher-application` (runbook section 1). In each, `git
  merge --no-edit feat/adm-teacher-onboarding` (a merge, never a rebase): it brings
  `staff_create_teacher`, `StaffRead`, `IsStaff`, `requireStaff` and the `/staff` layout.
  Meta docs go in `meta-adm-teacher-application`. Right before hand-back, merge
  `origin/main` again and re-run the full gates.
- **Gates** only through `_tools/backend-gate.sh <wt> [pytest args]` and
  `_tools/dashboard-gate.sh <wt> [file]`. No uncapped vitest. Never edit a coverage floor.
- **Every step:** failing test first; mutation-check every regression test (revert the fix,
  see red); real fixture files (Pillow images, a PDF with a real header).
- **Migrations** (three, all additive; numbers set at freshness, after whatever is on
  main): `platform/0003_staffread_subject_refs`, `content/000N_useruploads_owner_nullable`,
  `curriculum/000N_teacher_applications`.

## Steps

### Backend

1. [ ] **StaffRead refs** (`platform/models.py`, `staff_reads.py`). Tests first in
   `platform/tests/test_staff_reads.py`: refs-only `record` writes a row; neither users
   nor refs raises `ValueError`; a malformed ref raises; `forget_refs` deletes only naming
   rows; `test_staff_reads_personal_data.py` unchanged and green. Then field and migration.
   Mutation: let an empty subject set through.
2. [ ] **Unowned application uploads** (`content/policy.py`, `services.py`, `models.py`).
   Tests first in `content/tests/test_services.py` and `test_policy.py`: an
   `application_cv` PDF and an `application_certificate` PNG store with `owner=None` and
   no quota query (`django_assert_num_queries`); `owner=None` with `resource` raises
   `ValueError`; a PNG as `application_cv` is `upload_type_not_allowed`; every kind has a
   policy row; content hooks ignore unowned rows. `UploadInfo.owner_id: int | None` (mypy).
   Mutation: drop the `UNOWNED_KINDS` check.
3. [ ] **Models** (`curriculum/models.py`, migration). Tests in
   `curriculum/tests/test_application_models.py`: field limits and defaults; unique
   `upload_id`; cascade to answers and documents. Add `curriculum.ApplicationQuestion` to
   `NOT_PERSONAL` in `tests/test_personal_data_hooks_cover_every_model.py`; that guard
   stays red for the other three models until step 9.
4. [ ] **Questions** (`curriculum/applications.py`, re-exported from `services.py`). Tests
   in `test_application_questions.py`: create, edit, retire, restore; both labels 1-200
   required; 21st active (create or restore) raises `ValidationError`; ordering active
   first, then position.
5. [ ] **Submit** (`submit_application`). Tests in `test_application_submit.py`: a full
   submission writes every row with unowned files; each spec field error writes nothing;
   a refused second certificate rolls back every row (`transaction=True`); honeypot stores
   nothing; the receipt is queued on commit only with delivery configured, via
   `send_templated_email` in the application's language; answer labels are snapshots in
   the submitted language.
5b. [ ] **CAPTCHA** (`platform/captcha.py`, `platform/exceptions.py`, `platform/drf.py`,
   `platform/apps.py`, settings). Tests first in `platform/tests/test_captcha.py` (the
   provider faked at `urllib.request.urlopen`): not configured is `is_configured() False`
   and one startup WARNING naming `DJANGO_TURNSTILE_SITE_KEY` / `DJANGO_TURNSTILE_SECRET_KEY`;
   a success verifies, a refusal raises `CaptchaFailed`, a network error or an
   `internal-error` raises `CaptchaUnavailable`; the request carries secret, token and
   address and nothing is logged. Mutation: treat a provider error as a pass.
6. [ ] **Public API** (`curriculum/api/application_views.py`, `throttling.py`, URLs,
   `base.py` and `local.py` rates). Tests in `test_application_public_api.py`: `GET form/`
   in `en` and `ar`; `POST` 201 with an empty body, identical whether or not the email has
   an account; with the CAPTCHA configured: missing, refused and unreachable each answer
   400/400/503 with nothing stored, a field error does not call the provider, and the file
   step is never reached; storage not configured gives 503 and a `Content-Length` over 85 MB gives 400
   `upload_too_large`, both asserted with the parser never called; each upload code on its
   file's field; the 6th request per address and the 4th per email get 429 at the real
   rates (`override_settings`); the address throttle fails closed when the strict cache is
   away; `UploadThrottle` is in `throttle_classes`; the email throttle is **not** (it would
   parse the body first). Plus a settings test for both files' rates.
7. [ ] **Staff reads.** Tests in `test_application_staff_api.py`: the permission matrix on
   every staff route (anonymous, parent, student, teacher: 403, no row written); list
   filter, order, truncation at 201; one `StaffRead` with refs, none for an empty list;
   detail and download one row each; another application's document 404; a failed
   `record` makes each endpoint 500 with no body. Mutations: remove `IsStaff`; drop one
   `record`.
8. [ ] **Decisions** (`approve_application`, `reject_application`, `erase_application`).
   Tests in `test_application_decisions.py`: approve creates the teacher out of the pool
   with the subjects, links `teacher_user`, `password_link` `sent` (link on commit) or
   `not_configured`; an email in use gives 400 on `email`, still Pending, no user; reject
   stores the reason, sends it, refuses 1,001 characters; a second decision 409, the lock
   proven by a two-connection `transaction=True` test; erasing Pending or Rejected deletes
   rows, objects on commit and refs; erasing Approved 409. Mutations: drop the lock; leave
   files on erase.
9. [ ] **Personal data and retention** (`curriculum/personal_data.py`, new
   `curriculum/tasks.py`). `test_application_personal_data.py`:
   `assert_hooks_honour_contract` for `curriculum.teacher_applications`; export holds no
   staff id, key or URL; erasing the teacher deletes the application and its files (the
   guard turns green). `test_application_retention.py`: 6- and 12-month boundaries a day
   either side; approved kept; idempotent and batched; not in `CELERY_BEAT_SCHEDULE`.
   Mutation: purge approved rows.
10. [ ] **Emails and Arabic.** Templates
    `curriculum/templates/curriculum/email/application_received.{subject.txt,txt,html}` and
    `application_rejected.*` extending `platform/email/layout`; `ar` entries in
    `curriculum/locale`. `test_application_arabic.py`: every new message renders under
    `ar`; both templates render `ar` with `dir=rtl`, the reason escaped in the HTML part.
11. [ ] **Seed.** `seed_e2e_curriculum` seeds one active required short question
    (idempotent). Extend its existing test.
12. [ ] **Full backend gate** green: `backend-gate.sh <wt>` (migrate, makemigrations
    --check, pytest with coverage, ruff, lint-imports with no contract change). mypy runs
    in CI; the `int | None` and nullable-FK changes are the likely findings.

### Dashboard

13. [ ] **Catalogues, schemas, API.** `teacherApplication` and `staffApplications` with
    `en`/`ar` twins, registered in `i18n-namespaces.ts`; `staffApplications` loaded in
    `routes/_authed/staff.tsx`'s loader. Tests first: `schemas.test.ts`, `api.test.ts` (the
    multipart field names, `onUploadProgress`), namespace parity.
13b. [ ] **CAPTCHA widget** (`features/teacher-application/components/CaptchaWidget.tsx`,
    `nginx.conf`, `docker/40-kaleem-runtime-config.sh`, `docker/test-runtime-config.sh`,
    `e2e/security-headers.spec.ts`). Tests first: widget script added only with a site key,
    token captured and reset, load failure shows reload and the fallback address; the hook
    writes `apply-csp.conf` with the three provider origins and `csp.conf` without them;
    the header spec asserts both. Mutation: drop `frame-src` from the apply policy.
14. [ ] **`/apply`** (`routes/apply.tsx`, `routes/-pages/ApplyPage.tsx`,
    `features/teacher-application/components/ApplicationForm.tsx`). Tests first in
    `ApplicationForm.test.tsx`: loading and error; required fields; 400 field mapping;
    per-file refusal; 429; 503; progress meter; success replaces the form; `ar` RTL; each
    file input has an accessible name; nothing is sent before Submit.
15. [ ] **Staff list and detail** (`features/admin/applications/`,
    `routes/_authed/staff/applications/index.tsx` and `$applicationId.tsx`). Tests first:
    list states and the search-param filter; detail sections; the video link's `rel`,
    `target` and hint; Download calls the endpoint and opens the URL; approve, reject and
    erase dialogs with both outcomes each; 409 reloads.
16. [ ] **Question editor** (`routes/_authed/staff/application-questions.tsx`). Tests
    first: add, edit, retire, restore; the limit error; every label field named.
17. [ ] **Staff home link** labelled `staffApplications:title`; extend `StaffHomePage` and
    `staff.test.tsx`.
18. [ ] **e2e** `e2e/teacher-application.spec.ts`, the spec's two flows: real PDF and PNG
    bytes built in the spec; mail through `e2e/support/inbox.ts`; a unique applicant
    address per run. Add `/apply` to the h1, contrast and touch-target lists
    (`identity.spec.ts`, `touch-targets.spec.ts`); add both staff routes to
    `e2e/routes/admin.ts`. Run once locally in a free e2e slot if one exists; CI is the
    authority.
19. [ ] **Full dashboard gate and bundle:** `dashboard-gate.sh <wt>` and
    `check-bundle-budget.mjs` under Node 22; record initial JS before and after (at most
    +3,000 bytes).

### Meta (`meta-adm-teacher-application`)

20. [ ] **Docs:** `docs/architecture/curriculum.md` (models, flow, hooks, retention);
    `content.md` (unowned kinds); `platform.md` (`subject_refs`); an "Amendment
    2026-11-22" section in ADR-0069 (written once families' meta has landed, since the ADR
    is not on master yet); a row in `_ops/programme/setup-and-deployment-checklist.md` for
    the two Turnstile variables; a CLAUDE.md D3 row (2 flows, and what they do not prove: the
    staging upload path, large bodies through the real proxy); a runbook line for an
    applicant's export or erasure request; `ISSUES.md` lines for the marketing link,
    question reordering, the purge's beat entry, and the privacy-notice section owed to
    `hg-counsel-review`.

## Risks

- **Migration and merge collisions:** `cur-resources-library` (content 0002, 0003),
  `cur-lesson-completion` (curriculum 0006), and `cur-profile-photo` / `msg-attachments`
  editing `content/policy.py` and `services.py`. Fallback: renumber at freshness and keep
  every kind; a conflict in another unit's migration escalates.
- **Onboarding changes before it lands.** If `staff_create_teacher`'s signature or errors
  change, re-merge its branch and adjust step 8 only.
- **Large bodies on the real proxy.** CI sends small files; the 85 MB and per-file caps are
  proven in backend tests only, and staging answers 503 until storage is configured. Owed
  to the storage-credentials setup step.
- **The e2e download.** Local storage returns a `/media/` URL served only under DEBUG. The
  flow asserts the endpoint's 200 and URL; fetching the bytes is added only if e2e's Django
  serves media, and the D3 row says which.
- **Bundle.** A public route adds route-tree lines to the entry chunk. If the +3,000 bytes
  is exceeded, move `/apply`'s loader logic into the lazy page; if still over, escalate
  (raising the budget needs an ADR).
- **ADR-0069 amendment refused** (Q3): the fallback is a curriculum-owned read table, a new
  model, so it is re-specced rather than improvised.

## Verification

- Each step closes with its focused gate green and its mutation check red then green.
- Full backend and dashboard gates green before hand-back; `gitleaks-range.sh` CLEAN; no
  floor touched; `origin/main` merged.
- CI e2e log shows both flows and the `/apply` sweeps.
- Staging click-through (`dec-d9-substitute`): `/apply` in both themes, Arabic RTL and
  320px, showing the 503 state; the staff pages' empty states and the question editor. The
  full upload path on staging waits for storage credentials.
