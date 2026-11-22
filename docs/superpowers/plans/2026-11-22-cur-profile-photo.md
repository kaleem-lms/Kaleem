---
spec: docs/superpowers/specs/2026-11-22-cur-profile-photo-design.md
status: approved
---

The owner approved the spec on 2026-11-22.

**Worktrees.** Create these as runbook section 1 says. The branch is `feat/cur-profile-photo` in
`backend` and in `dashboard`. The meta branch is already in `meta-cur-profile-photo`.

- **backend:** `cur-upload-safety` has landed on `origin/main` (#105), so no local merge is
  needed. Before hand-back, run `git merge --no-edit origin/main` again.
- **dashboard:** run `pnpm install --frozen-lockfile`. There is no dependency change.

**Gates.** Use `_tools/backend-gate.sh` and `_tools/dashboard-gate.sh`. Each has a focused mode
for the TDD loop and a full mode before hand-back. The dashboard gate needs Node 22. The
backend gate includes mypy. Never edit a coverage floor.

## Steps

### Backend (`kaleem/content`)

1. [x] **Resize. Tests first,** in `tests/test_images.py` and `tests/test_policy.py`:
   - a 2000×1000 PNG through `reencode(file, max_edge=512)` comes out at 512×256;
   - a 100×100 image keeps its size;
   - a JPEG with an orientation tag is resized after it is turned upright, and has no EXIF;
   - `policy.MAX_IMAGE_EDGE` has exactly `{"profile_photo": 512}`.

   Then add `max_edge: int | None = None` to `images.reencode` (`Image.thumbnail` after
   `exif_transpose`). In `services.upload_user_file`, pass
   `policy.MAX_IMAGE_EDGE.get(kind)`. Add a `test_services.py` case: a `resource` image is
   not resized.
2. [x] **Services. Tests first,** in `tests/test_profile_photo.py`. Users come from
   `identity.services.create_teacher_account` and `register_user`, never from identity's
   models (the mirror contract has no test ignore). The cases are the spec's services list:
   - set, then get;
   - replace leaves one row, the old object is deleted on commit, and it survives a rollback
     (`django_capture_on_commit_callbacks`);
   - a student, a parent and staff are each refused, with nothing written;
   - a refused PDF leaves the old photo;
   - remove with no photo raises `not_found`;
   - the newest of two rows wins.

   Then add `get_profile_photo`, `set_profile_photo` (`transaction.atomic`) and
   `remove_profile_photo` to `services.py`. Add the two `pgettext` strings and their Arabic
   entries to `locale/ar/LC_MESSAGES/django.po`.
3. [x] **API. Tests first,** in `tests/test_profile_photo_api.py`: every API case in the
   spec's test plan, including the throttle at a real rate under `override_settings`, the
   503 and `null` behaviour with `NotConfiguredStorage`, and B never seeing A's photo. Then:
   - `content/api/views.py`: `ProfilePhotoView(APIView)`, with `IsAuthenticated` and
     `MultiPartParser`. `get_throttles()` returns `[UploadThrottle()]` for `PUT` and the
     defaults otherwise. Add `extend_schema` for each method.
   - `content/api/urls.py`: `path("profile-photo/", ..., name="profile-photo")`.
   - `tests/test_api_versioning_is_enforced.py` needs no change (the route is under `/api/v1/`).
4. [x] **The e2e account. Test first:** `identity/tests/test_seed_e2e.py` asserts that
   `e2e.photo.teacher@kaleem.test` exists, is verified and has a `TeacherProfile`. Then add
   it to `seed_e2e.py`. This is a shared file, so merge it carefully.
5. [x] **Mutation checks.** Revert each of these five, see its test go red, then restore it:
   - the teacher check;
   - the old-photo delete;
   - `max_edge`;
   - a `GET` that touches storage with no row;
   - `build_absolute_uri`.

   Record the failure lines for the hand-back.
6. [x] Run the **full backend gate**.

### Dashboard

7. [x] **API and queries. Tests first,** in `src/features/content/queries.test.tsx`:
   - disabled sends no request;
   - a 404 reads as `{ url: null }`;
   - a set or a remove invalidates `["content", "profile-photo"]`;
   - the `PUT` sends `FormData` with `file` and passes `onUploadProgress` and `signal`.

   Then write `api.ts` and `queries.ts`.
8. [x] **Card. Tests first,** in `components/ProfilePhotoCard.test.tsx`: each spec state, the
   server `detail` on a refusal, and Remove hidden or shown. Then build the component. The
   copy goes in `src/locales/{en,ar}/account.json`, styled with token utilities only and
   logical properties. Then:
   - `Account.tsx`: render the card for teachers only. Extend `account.test.tsx` so it is
     absent for a parent and for a student.
9. [x] **Shell. Tests first,** in `UserMenu.test.tsx`: with a `src` the avatar image is
   shown, without one the initials are, and the trigger's accessible name is unchanged. In
   `AppTopbar.test.tsx`: a teacher's topbar asks for the photo, and a parent's does not.
   Then wire `UserMenu` and `AppTopbar`.
10. [x] **Bundle.** Run `pnpm build` and read `check-bundle-budget`'s initial figure,
    compared with `origin/main`. If it grew by more than 3,000 bytes, lazy-load the shell
    avatar with the `User` icon as its fallback, and measure again.
11. [x] **e2e.** Write `e2e/profile-photo.spec.ts` with the spec's three flows, using the
    fixtures:
    - the PNG and the PDF are built in the test, as real bytes;
    - the 11 MB file is a `Buffer`;
    - the no-`PUT` check uses `page.on("request")`.

    Add the account to `e2e/accounts/identity.ts`. Run it in an e2e slot (runbook section 2)
    if one is free. CI is the authority.
12. [x] **Mutation checks.** Revert the teacher-only render and the query invalidation, and
    see their tests go red.
13. [x] Run the **full dashboard gate**, `--maxWorkers=6`.

### Meta

14. [x] `docs/architecture/content.md`: the first route, the owner-only rule, the three
    services, `MAX_IMAGE_EDGE`, and the line that no `profile_photo` is shown to anyone
    else yet. Also add the `content` profile-photo row (3 flows) to the CLAUDE.md D3 table.
15. [x] Hand back as runbook section 3 says, once for each repo:
    - origin/main contained;
    - a clean tree;
    - `gitleaks-range.sh`;
    - no floor touched;
    - the mutation-check lines.

    `needs:` none. There is no migration and no env var.

## Files

- **backend:** `kaleem/content/{policy,images,services}.py`, `kaleem/content/api/{views,urls}.py`,
  `kaleem/content/locale/ar/LC_MESSAGES/django.po`, `kaleem/content/tests/{test_images,test_policy,
  test_services,test_profile_photo,test_profile_photo_api}.py`,
  `kaleem/identity/management/commands/seed_e2e.py`, `kaleem/identity/tests/test_seed_e2e.py`.
- **dashboard:** `src/features/content/{api,queries}.ts(+tests)`,
  `src/features/content/components/ProfilePhotoCard.tsx(+test)`,
  `src/routes/_authed/-pages/Account.tsx`, `src/routes/_authed/account.test.tsx`,
  `src/features/shell/{UserMenu,AppTopbar}.tsx(+tests)`, `src/locales/{en,ar}/account.json`,
  `e2e/profile-photo.spec.ts`, `e2e/accounts/identity.ts`.
- **meta:** `docs/architecture/content.md`, `CLAUDE.md` (the D3 row only).
- **Migrations:** none. **Dependencies:** none.

## Risks

- **The local `/media/` image may not render across subdomains.** The local filesystem URL has
  no extension, so Django serves it as `application/octet-stream` with `nosniff`. Chromium's
  cross-origin `<img>` blocking may refuse it, even though S3 sends the signed `image/*`
  type. e2e flow 1 asserts `naturalWidth > 0` to catch this. If it fails, the fix stays
  inside `content`: `LocalUploadsStorage.url()` gives the stored extension or type to a
  DEBUG-only serve. That is a small change to a shared `config/urls.py`, and the conductor is
  told.
- **Concurrent uploads.** Two `PUT`s at once can leave two rows. The newest one wins on read,
  and the next set removes the extra one. This is tested, and accepted.
- **Bundle.** If the shell avatar exceeds the allowance, use the lazy fallback (step 10).
- **The upload-safety API may still change** before it lands. Merge `origin/main` before
  hand-back and re-run the gates. If its `reencode` signature changed, step 1 adapts to it.
- **Staging answers 503** for `PUT` until the bucket exists (deferred credentials). The D9
  click-through is the agent's Playwright run against CI's local storage
  (`dec-d9-substitute`). The real S3 render waits for the setup-and-deployment step, and is
  recorded as owed.

## Verification

- Each step's named tests go red before the code and green after it. The mutation checks in
  steps 5 and 12 are recorded.
- The full backend gate passes: migrate, `makemigrations --check`, pytest with coverage at or
  above the floor, ruff, mypy and lint-imports, with all contracts kept.
- The full dashboard gate passes: tsc, lint, coverage, build, the bundle budget and the
  built-CSS check.
- e2e `profile-photo.spec.ts` is green in CI (3 flows, about 15 s), and the existing
  `account`, `shell`, `reflow` and `arabic-sweep` specs stay green.
- Owed after the setup step: one staging check that a teacher's photo uploads to S3, renders
  through the signed URL, and is gone from the live bucket after Remove.

## Done (2026-11-22)

All steps are done. Two additions to the plan, recorded in the spec's "Found while building":
the CSP `img-src` entry for the API's origin (dashboard `docker/`), and the avatar root key
(`src/ui/avatar.tsx`). The bundle grew by 97 bytes, so step 10's lazy fallback was not used.
The e2e spec ran locally in an e2e slot under the enforced CSP and passed (3 flows, about 4 s).
