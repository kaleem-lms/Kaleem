---
spec: docs/superpowers/specs/2026-11-22-cur-resources-library-design.md
status: in-progress
---

Branch `feat/cur-resources-library` in backend, dashboard and meta. Worktrees are created as
in runbook §1, and gates are run only through `_tools/*.sh` (runbook §2).

**The backend starts after `cur-upload-safety` merges to backend `main`.** This unit calls its
new `upload_user_file(*, owner, kind, file, original_name)` signature, its `UploadThrottle` and
its test file builders. The dashboard can start at once against the spec's API shape. Every step
is test first: write the named test, see it fail, then write the code. Each regression test is
mutation-checked (revert the fix and see red).

## Steps

### Backend (`kaleem/content/`)

1. [x] **Models and migrations.** Tests first, in `tests/test_resource_models.py`:
   - The `CheckConstraint`: a file row with a URL, a link row with an upload, and a link row
     with neither are each refused.
   - `PROTECT` on `category` and on `upload`.
   - The category seed converges on a database with a hand-added row (`update_or_create`).

   Then add `ResourceCategory` and `Resource` to `models.py`, and the migrations
   `0002_resourcecategory_resource` and `0003_seed_resource_categories`. `makemigrations
   --check` must be clean.
2. [x] **Services.** Tests first, in `tests/test_resource_services.py`:
   - List: own rows only, newest first.
   - File create, with the title derived from the cleaned name, and link create.
   - Update, including clearing the category with `None`.
   - Delete: the row and the upload row go, and the object goes on commit
     (`django_capture_on_commit_callbacks(execute=True)`).
   - The download URL.
   - Another teacher's id raises `NotFoundError`.
   - The validation rules from the spec, and the limit with `RESOURCE_LIMIT` patched to 3.
   - A refused upload (HTML named `.pdf`, an over-cap PDF) leaves no rows and no object.
   - Storage not configured: `StorageNotConfigured`, and nothing is written.

   Then add the functions to `services.py`: `list_resource_categories`, `list_resources`,
   `create_file_resource`, `create_link_resource`, `update_resource`, `delete_resource`,
   `resource_download_url` and `category_display_name`. They return frozen dataclasses, never
   models, and are mypy-clean.
3. [x] **API.** Tests first, in `tests/test_resource_api.py`:
   - Every route: 403 for no teacher profile and for anonymous, 404 for another teacher's id.
   - The request and response shapes, and the status codes 201/200/204.
   - The download is absolute (`http://testserver/media/...`), and a link's download is 404.
   - `error_code` on every error body.
   - The throttle: `UploadThrottle` on `resources/files/` only. With `override_settings` the
     (n+1)th request is 429, and `resources/links/` is not throttled.

   Then add `api/serializers.py`, `api/views.py` and `api/urls.py`, following curriculum's
   `APIView` and `_teacher_id` pattern. The versioning test
   (`tests/test_api_versioning_is_enforced.py`) stays green.
4. [x] **Admin.** Test first: `ResourceCategory` is registered and `Resource` is not. Then add
   `admin.py`.
5. [x] **Personal data.** Tests first, extending `tests/test_personal_data.py`:
   - The export shape, in id order.
   - `erase_user` removes the resources, the uploads and, on commit, the objects, with no
     `ProtectedError`.
   - The order is 800, below 900.

   Then add the `content.resources` hook pair to `personal_data.py`.
6. [x] **e2e seed.**
   - Identity: add `RESOURCES_TEACHER_EMAIL = "e2e.resources.teacher@kaleem.test"` and one
     `_account(..., TeacherProfile, verified=True)` line to
     `identity/management/commands/seed_e2e.py`. Extend the identity seed test.
   - Content: `management/commands/seed_e2e_resources.py`. It is DEBUG-guarded and deletes
     only that teacher's resources through the services. Test it in
     `tests/test_seed_e2e_resources.py` (the guard, idempotency, and other teachers left
     untouched). Append `seed_e2e_resources` to `config/e2e_seeds.txt`.
7. [x] **i18n.** Test first: each new message (the limit, the "Resource" noun, the
   permission action) and each seeded category name renders in Arabic. Then add them with
   `pgettext_lazy` and the right context, and fill `locale/ar/LC_MESSAGES/django.po`.
8. [x] **Full backend gate.** Run `backend-gate.sh <wt>`: migrate, `makemigrations --check`,
   pytest with coverage, ruff, format, `lint-imports` (no contract changes), and mypy. Never
   edit the floor.

### Dashboard

9. [x] **Schemas and API.** Tests first, in `features/resources/api.test.ts`: both kinds
   parse, and a bad shape fails. Then write `schemas.ts` (zod) and `api.ts`, which calls the
   relative paths through `src/lib/api.ts`. The file upload is multipart with
   `onUploadProgress` and `signal`.
10. [x] **Queries.** Tests first, in `queries.test.tsx`: create, update and delete invalidate
    the list. Then write `queries.ts`.
11. [x] **Components.** Write tests first for each one:
    - `ResourceUpload`: each `upload_*`, `throttled` and `storage_not_configured` shows the
      server's `detail`, and anything else shows the generic text.
    - `LinkFormDialog`: field errors from a 400, and submit is disabled while pending.
    - `EditResourceDialog`: no URL field for a file.
    - `DeleteResourceDialog`: confirm and cancel, and focus is restored.
    - `ResourceList` and `ResourceRow`: the filter, the loading, empty and error states, the
      accessible names that include the title, and a link opening with
      `rel="noopener noreferrer"`.
    - A jsdom axe pass on each, and an RTL render.
12. [x] **Route, page, nav and copy.**
    - Tests first: `routes/_authed/resources.test.tsx` covers teacher and non-teacher, and the
      nav test checks `visibleNavItems` both ways.
    - Then add `routes/_authed/resources.tsx` with a `loadNamespace("resources")` loader,
      `-pages/ResourcesPage.tsx`, the `resources` entry in `FEATURE_CATALOGUES`,
      `locales/{en,ar}/resources.json` and `nav.resources` in both `common.json` files.
    - Add the nav entry to `features/shell/nav.ts` and regenerate `routeTree.gen.ts`.
    - The parity, key-usage and terminology tests stay green.
13. [x] **e2e.**
    - Add the account file `e2e/accounts/content.ts` (`resourcesTeacher`) and spread it into
      `fixtures.ts`.
    - Add `e2e/routes/content.ts` and list it in `AUTHED_ROUTES`.
    - Add the "Resources" link both ways to `e2e/shell.spec.ts`.
    - Write `e2e/resources.spec.ts` with the spec's three flows. Build the PDF in-test as a
      real minimal PDF, the HTML file as `notes.pdf`, and the oversize file as
      `20 * 1024 * 1024 + 1` bytes behind a `%PDF-` header.
    - Run it locally in an e2e slot if one is free. CI is the authority.
14. [x] **Full dashboard gate.** Run `dashboard-gate.sh <wt>`: tsc, lint, coverage, build,
    bundle budget and the built-CSS check. Record the initial-JS delta, which must be at most
    +3,000 bytes. Never edit a floor.

### Meta

15. [x] **Docs.**
    - `docs/architecture/content.md`: the two tables, the routes, the access rule, the hooks
      at 800, and "Not here" updated.
    - The `CLAUDE.md` D3 table: a `content` resources row with the three flows, and what is
      not proven (the real bucket disposition, the phone picker).
16. [x] **Hand-back.** Merge `origin/main` into each submodule branch, and never rebase. Re-run
    both full gates. Run `gitleaks-range.sh` over `origin/main..feat/cur-resources-library` in
    each repo. Commit with explicit paths, `PIP_CONFIG_FILE=/dev/null`.

## Risks

- **`cur-upload-safety` slips or changes its API.** The backend cannot start against
  `main`. The dashboard proceeds, and the backend waits. It is not built against an unmerged
  branch.
- **`ana-foundation` restructures `nav.ts` and the shell e2e.** The freshness merge carries
  the one nav entry into the new structure, and the shell assertion follows. It is a conflict
  in one shared file, which the conductor resolves.
- **Migration numbers collide** with another content unit landing first, such as
  `cur-profile-photo`. Renumber at freshness. Both migrations are additive.
- **The oversize e2e upload is slow** (about 20 MB to the local dev server). If it pushes the
  spec past its budget, drop the oversize case to a backend API test and keep the type case
  in e2e. Record that in the D3 row.
- **Download in CI** is `/media/` served by Django under `DEBUG`. The spec proves the bytes
  with `page.request`, not with a browser download event, which is unreliable for PDFs in
  headless Chromium.
- **Staging has no bucket**, so a file upload cannot be verified there until the credentials
  step. Link CRUD and the 503 message are verified there instead, and this is stated in the D3
  row and the journal.
- **Children's data in files.** A file can hold a student's name or voice. Only the owner can
  reach it through the API, the object key is random, and URLs are signed for 300 s.
  Moderation is a later unit.

## Verification

- **Each step.** Its named tests go red before the code and green after, and the mutation
  checks are recorded in the hand-back.
- **The whole.**
  - Both full gates are green.
  - CI's e2e log names `resources.spec.ts`'s three tests, and the sweeps include
    `/resources`.
  - On staging: an agent Playwright click-through as the pool teacher, in both themes, in
    Arabic RTL and at 320 px (`dec-d9-substitute`), covering link create, edit and delete
    across a reload, the 503 message on a file upload, and a non-teacher with no nav item.
