---
name: cur-profile-photo
phase: v1 (wave 4, content stream)
modules: [content, identity]
status: approved
approved: 2026-11-22
created: 2026-11-22
closed: null
---

## Goal

Today every person is drawn as their initials. This unit lets a **teacher** set a profile
photo. They upload it on `/account`, and it replaces the initials in their own shell. The photo
is a `UserUpload` of kind `profile_photo`, which already exists. It reaches storage through
`content.services.upload_user_file`, the only way in (ADR-0062). That function applies
`cur-upload-safety`'s controls: a sniffed type, the 10 MB and 30 MP caps, and a re-encode that
strips all metadata. **Identity stays photo-free.** No column is added to `User` or to a
profile, and `/identity/me/` is unchanged.

Base at writing: backend `origin/main` `86140c5`, which also has the local branch
`feat/cur-upload-safety` merged in (it has not landed yet). Dashboard `origin/main` is
`c7bce31` and meta `master` is `1c4d492`. Dependencies:

- `cur-content-storage` has merged.
- `cur-file-upload-primitive` has merged. `Avatar` is in `src/ui/avatar.tsx`, and
  `FileUpload` is in `src/ui/file-upload.tsx`, imported by path.
- `cur-upload-safety` is landing now.

## Who may have a photo, and who sees it (`dec-cur-profile-photos`)

This spec follows the decision's recommended option, **teachers only**. The owner confirms it
by approving this spec.

| Question | This unit's answer |
| --- | --- |
| Who may upload | A user with a `TeacherProfile`. Students, parents and staff without one are refused (403), and their account page shows no photo card. **No child can have a photo**: a child is always a student account. |
| Who sees it | Only the teacher, on `/account` and in their own top bar. No other person, endpoint or payload receives it. |
| Public or cross-user use | None. Showing a teacher's photo to their students or parents, on a matching card or on the marketing site, is a later unit. It needs an opt-in ("public use only with opt-in"), and it needs an ADR if the photo goes into scheduling payloads (`needs_adr`). |

If the owner picks "all roles" instead, the role check below goes away. The spec would then
also need to say who sees a child's photo, and it goes back for approval.

## User flow

1. A teacher opens `/account`. A **Profile photo** card shows their avatar: the photo, or their
   initials. Under it is the upload control, with the hint "JPEG, PNG or WebP, up to 10 MB".
2. **Upload.** They choose or drop one image. The row shows progress. On success the card and
   the top bar show the new photo, and it is still there after a reload. A new photo
   **replaces** the old one, and the old file is deleted.
3. **Remove.** "Remove photo" deletes it, and both avatars go back to initials. The button is
   there only while a photo exists.
4. **Refused in the browser.** A file over 10 MB, or one whose name or type is not
   JPEG/PNG/WebP, is refused before any bytes are sent, using the primitive's own messages.
   This is a convenience only.
5. **Refused by the server (400).** The row shows the server's translated message for
   `upload_type_not_allowed`, `upload_too_large`, `upload_unreadable` or
   `upload_quota_exceeded` (for example, a PDF renamed `.png`).
6. **Throttled (429)** or **storage not set up (503)**. The row shows the server's message.
   Staging answers 503 until the AWS credentials arrive at the setup-and-deployment step
   (ADR-0062 decision 9). The card still renders.
7. **The photo cannot be loaded.** If the GET fails or the image fails to load, the avatar
   shows initials. No error is shown in the top bar.

## Data model delta

None, and no migration. A photo is a `content_userupload` row with `kind="profile_photo"`. A
user's current photo is their newest such row. Setting a photo deletes every older
`profile_photo` row the user has.

The only policy addition is in `content/policy.py`: `MAX_IMAGE_EDGE = {"profile_photo": 512}`.
A profile photo is scaled down, keeping its aspect ratio, until its longer side is at most
512 px, and it is never scaled up. This happens inside the existing re-encode, so the image is
still written anew with no metadata. Other kinds are not resized.

Why scale it down: the avatar is drawn at most 80 CSS px wide. Its URL is re-signed every few
minutes, so the browser cannot cache it, and a 10 MB camera picture would otherwise be fetched
again on every page.

## API delta

One new route, `content`'s first, mounted at the existing `content/` in `config.api_router`.
The path is `/api/v1/content/profile-photo/`, and it needs a signed-in user.

| Method | Who | Request | Response |
| --- | --- | --- | --- |
| `GET` | any user, own photo only | — | 200 `{"url": "<absolute signed URL>"}` or `{"url": null}` |
| `PUT` | teacher | multipart, field `file` | 200 `{"url": ...}`. Errors: 400 `upload_*`, or `validation_error` on field `file` when it is missing; 403 `permission_denied`; 429 `throttled`; 503 `storage_not_configured` |
| `DELETE` | any user, own photo only | — | 204, or 404 `not_found` when there is no photo |

- `GET` reads only the database when there is no photo, so a deployment without a bucket
  answers `{"url": null}` and does not fail on every page.
- The URL is `content.services.download_url`, made absolute with `request.build_absolute_uri`.
  On S3 it is the 300-second provider URL. In local, test and CI it is the API host's
  `/media/<key>`, because the dashboard runs on a different subdomain.
- `PUT` lists `content.services.UploadThrottle` (scope `upload`). `GET` and `DELETE` use the
  default throttles.
- `GET` and `DELETE` allow any user, so that someone who stops being a teacher can still see
  and remove their photo.

New service functions in `kaleem/content/services.py`. Each takes the owner, and none takes an
upload id, so no caller can reach another person's photo:

```python
def get_profile_photo(owner_id: int) -> UploadInfo | None: ...
def set_profile_photo(*, owner, file: File, original_name: str) -> UploadInfo: ...
    # PermissionDeniedError unless identity.services.get_profile_types(owner.id) has "teacher";
    # then upload_user_file(kind="profile_photo"), then delete_upload on every older one, atomically
def remove_profile_photo(owner_id: int) -> None: ...   # NotFoundError when there is none
```

Two new server strings, each with an Arabic entry in `content`'s catalog:
`pgettext("error action", "set a profile photo without a teacher profile")` and
`pgettext("error resource", "Profile photo")`.

**Expand/contract.** The route is additive, and the previous dashboard bundle never calls it.
If the backend rolls back under a new bundle, `GET` returns 404. The dashboard reads that as
"no photo" and shows initials.

## Frontend

- **Route:** `/account` (existing, lazy). Its page is `src/routes/_authed/-pages/Account.tsx`,
  a shared file. It gains `{isTeacher ? <ProfilePhotoCard me={me} /> : null}`, placed after the
  profile card.
- **New in `src/features/content/`:**
  - `api.ts`: `contentApi.profilePhoto()`, `setProfilePhoto(file, handlers)` (axios `PUT`
    with `FormData`, `onUploadProgress` and `signal`, through `src/lib/api.ts`) and
    `removeProfilePhoto()`.
  - `queries.ts`: `useProfilePhoto({ enabled })`, keyed `["content", "profile-photo"]`, with
    `staleTime` 4 minutes (under the URL's 5) and no retry on 404. Plus
    `useSetProfilePhoto()` and `useRemoveProfilePhoto()`, which both invalidate that key.
  - `components/ProfilePhotoCard.tsx`: a `Card` holding `Avatar size="xl"` and
    `FileUpload`. The `FileUpload` gets `accept="image/jpeg,image/png,image/webp"`,
    `maxBytes={10 * 1024 * 1024}`, the hint, and `describeError`, which returns the
    server's `detail`. The card also has a "Remove photo" `Button variant="outline"`, and a
    polite status line ("Photo updated" or "Photo removed").
- **Shell:** `UserMenu` swaps its `User` icon for `<Avatar size="sm" decorative name src>`.
  The trigger keeps its `aria-label`, and `AppShell` calls `useProfilePhoto`
  (enabled only for teachers) and hands the address down through `AppTopbar`, which stays
  presentational. Non-teachers send no request. If this puts initial JS
  over the unit's +3,000-byte allowance, the shell avatar loads with `React.lazy` and the
  current icon as its fallback. The plan measures this.
- **States:** loading (initials); no photo (initials, upload, no Remove); has photo (photo,
  upload to replace, Remove); load error (initials, upload still offered); each refusal (the
  row's message).
- **Copy:** in the `account` namespace (`en` and `ar`). The Arabic is reviewed in
  `hg-arabic-review`, which holds the spec's closure, not the merge.
- **WCAG 2.2 AA and RTL:** the controls are the primitives', which are already swept. The
  Remove button is at least 44 px tall. The card uses logical spacing only. The `account`
  route stays in the reflow and contrast sweeps.

## Module boundaries

- **Owner:** `content` owns the route, the services and the access rule. The rule is **owner
  only**, and it comes from the request's user, never from an id in the URL. This is the
  consumer's check that ADR-0062 decision 3 asks for. Here the consumer lives in `content`,
  because `identity` may not import `content` (import-linter).
- **`content → identity.services`:** this is the first use of the edge.
  `get_profile_types` is the role check. The existing contracts already allow it, and the
  mirror keeps `identity.models` off limits. No contract changes and no ADR is needed.
- **`identity`:** only `seed_e2e` changes. It gains one e2e account,
  `e2e.photo.teacher@kaleem.test`, so that no other flow's teacher gets a photo.
- **Personal data (ADR-0023):**
  - What: one photo per teacher, re-encoded with no metadata and at most 512 px, plus the
    existing upload metadata.
  - Why: so the teacher can recognise their own account now, and later units can show the
    photo (with an opt-in).
  - How long: until they replace it, remove it or erase their account. A replaced or removed
    photo leaves the live bucket when the request commits, and old versions expire within
    30 days (`dec-cur-retention`).
  - Who sees it: the teacher only.
  - Export and erase are the existing `content.uploads` hooks. Export lists the photo's
    metadata, and erase deletes it.
- No event, no migration and no new dependency.

## Out of scope

- Photos for students, parents or children (`dec-cur-profile-photos`).
- Showing anyone's photo to anyone else: matching cards, My Teacher, the call tile, staff
  screens, marketing. This includes the opt-in and any scheduling-payload ADR.
- Cropping or editing in the browser, and HEIC or GIF input (`cur-upload-safety`'s policy).
- Orphan sweeps (`cur-content-retention`), and the object store's origin in the CSP `img-src`
  (see "Found while building": the API's own origin is in this unit, the bucket's is owed).
- A phone pass: `hg-phone-pass` is deferred, and this unit does not depend on it.

## Test plan

Backend (`kaleem/content/tests/`). Images are built with Pillow in the test, as in
`tests/files.py`.

- **Services:**
  - A teacher sets a photo, and `get_profile_photo` returns it.
  - A second photo replaces the first: one row is left, and the old object is deleted on
    commit and survives a rollback.
  - A student, a parent and staff are each refused with `PermissionDeniedError`, and nothing
    is written.
  - A refused file (a PDF) leaves the old photo in place.
  - `remove_profile_photo` with no photo raises `not_found`.
  - With two leftover rows, `get_profile_photo` returns the newest.
- **Resize:** a 2000×1000 PNG is stored at 512×256. A 100×100 image is not enlarged. A
  `resource` image keeps its size. The EXIF-free and orientation results from
  `cur-upload-safety` still hold after the resize.
- **API:**
  - `GET`, `PUT` and `DELETE` each answer 403 when signed out.
  - `GET` returns `null` and then an absolute URL.
  - `PUT` without `file` gives 400. As a student it gives 403. With a GIF it gives 400
    `upload_type_not_allowed`.
  - `PUT` is throttled at the real `upload` rate (`override_settings`), and `GET` is not.
  - With storage not configured: `PUT` gives 503, and `GET` with no row gives 200 `null`.
  - `DELETE` gives 204, then 404.
  - User B's request never returns A's photo.
- **i18n:** both new strings render under `ar`, and `test_translation_catalogs.py` stays
  green.
- **Mutation checks:**
  - drop the teacher check;
  - drop the old-photo delete;
  - drop the resize;
  - make `GET` touch storage when there is no row;
  - return a relative URL.

  Each one must turn its test red.

Dashboard (vitest):

- `ProfilePhotoCard`: the photo and initials states. Upload calls `PUT` with the file and
  invalidates the key. Remove is hidden without a photo, and clicking it calls `DELETE`. A
  server `detail` is shown on the row. A non-teacher page has no card (`Account` test).
- `UserMenu`: the avatar `img` is shown when a `src` is given, and initials otherwise. The
  trigger's accessible name is unchanged.
- `queries`: no request when not a teacher, and a 404 counts as no photo.

e2e (`e2e/profile-photo.spec.ts`, as `e2e.photo.teacher`, about 15 s; it starts with an API
`DELETE` that tolerates 404, so a failed earlier run leaves nothing behind):

1. **Upload:** a PNG through the card. The card's and the top bar's avatar images load
   (`naturalWidth > 0`, which proves the cross-subdomain `/media/` URL renders), and both
   are still there after a reload.
2. **Remove:** initials in both places, and still after a reload.
3. **Refuse:** an 11 MB file is refused in the browser, with no `PUT` sent. A PDF named
   `photo.png` is refused by the server, and its message is shown.

The CLAUDE.md D3 table gains a row for `content`, profile photo, with these 3 flows.

## Open questions

None. The owner approved this spec on 2026-11-22 (`dec-spec-approval`), and the approval
answers what it left open:

- `dec-cur-profile-photos` is confirmed as **teachers only**, visible to the teacher alone in
  this unit. No child and no other student has a photo.
- The 512 px downscale, with re-encoding, is confirmed.

Owner answers for the build (the same day):

- `cur-upload-safety` has landed on backend `main` (#105), so this unit builds on
  `origin/main` and needs no local merge of that branch.
- `cur-resources-library` is building in parallel and also adds content migrations. This
  unit adds none. Whichever of the two lands second renumbers at freshness.
- AWS credentials are deferred: storage is "not configured" on staging, so `PUT` answers the
  503 path there.
- Dashboard bundle: this unit has a +3,000-byte initial-JS allowance. The top-bar avatar is
  in the shell, so its entry-chunk cost is kept minimal, and the before and after initial JS
  is reported at hand-back.
- Conventions hold: errors carry `error_code`, strings use gettext with an Arabic entry,
  backend CI runs mypy, WCAG 2.2 AA and RTL apply, and the export and erase hooks of
  ADR-0048 already cover the photo (`content.uploads`).

## Found while building

Three things the spec did not foresee. Each is small and each is covered by a test that was
seen red with the fix reverted.

1. **The CSP blocked the photo.** `rch-security-headers` landed `img-src 'self' data:` after
   this spec was written, and the photo's address is signed for the API's own host, a sibling
   subdomain. Under the policy CI enforces the image never drew (`naturalWidth` 0). The
   dashboard's start-up hook now writes `img-src 'self' data: <API origin>`, derived from the
   variable it already reads, so no new variable. **Owed at the setup-and-deployment step:**
   an object store signs its URLs on the store's own origin, which the policy does not name
   yet. It needs the bucket's origin handed to the dashboard container (a new optional
   variable, so `hg-vps-env`). Until then staging answers 503 on upload and there is no photo
   to block.
2. **A removed photo left an empty circle.** Radix's Avatar keeps its "loaded" state in the
   root after the image unmounts, so after Remove the avatar showed neither picture nor
   initials. `ui/avatar` now keys its root on whether a picture is present (not on its
   address: a signed URL changes every few minutes and would flash the initials each time).
3. **`AppShell`, not `AppTopbar`, asks for the photo,** so the top bar and the menu stay
   presentational and their tests need no query client.

**Bundle.** Initial JS is 551,050 bytes against 550,953 on `origin/main`: +97 bytes, far
under the +3,000 allowance, so the shell avatar is not lazy-loaded.

**Mutation checks** (the revert is the left column; each test went red, then green again):

| Reverted | Red |
| --- | --- |
| the teacher check | `test_only_a_teacher_may_set_a_photo[student]` |
| the delete of older photos | `test_a_second_photo_replaces_the_first` |
| the scale-down (service, and in `images.py`) | `test_a_replacement_is_scaled_down_to_512_pixels`, `test_max_edge_scales_the_longer_side_down_keeping_the_aspect_ratio` |
| `GET` touching storage with no row | `test_without_storage_put_is_503_and_get_with_no_photo_is_null` |
| the absolute URL | `test_get_is_null_and_then_an_absolute_url` |
| the teacher-only render | the three "shows %s no profile photo card" cases in `account.test.tsx` |
| the query invalidation | `content queries > setting a photo ... invalidates`, `removing the photo invalidates it`, and the card's upload and remove tests |
| the shell asking everyone | the three "sends %s no request for a photo" cases in `AppShell.test.tsx` |
| the avatar's root key | `Avatar > shows the initials again when the picture is taken away`, and e2e flow 2 (an empty circle after Remove) |
| the shell's `photoUrl` | e2e flow 1 (no image in the top bar) |
| the CSP `img-src` change | `docker/test-runtime-config.sh` (six policy cases), and e2e flow 1 under the enforced policy (`naturalWidth` 0) |
