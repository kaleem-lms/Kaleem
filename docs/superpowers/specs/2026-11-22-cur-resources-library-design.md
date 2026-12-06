---
name: cur-resources-library
phase: v1 (wave 3, content stream)
modules: [content]
status: approved
created: 2026-11-22
approved: 2026-11-22
closed: null
---

## Goal

A teacher keeps their teaching material in one place: files (PDF, images, audio) and links
(a video, an article). This unit adds a `Resource` (a file or an external link) and an
admin-managed `ResourceCategory` to `content`, the teacher's create, read, update and delete
API under `/api/v1/content/`, and a **Resources** page in English and Arabic. Files go through
`content.services.upload_user_file` only, so `cur-upload-safety`'s checks (type sniffing, caps,
quota, re-encode, name cleaning) apply without this unit re-implementing any of them.

A resource is **private to the teacher who made it** (`dec-cur-ownership`, option 1). Nobody
else sees it in this unit. Giving resources to students is `cur-resource-assignment`,
attaching them to lessons is `cur-lesson-resources`, and reports and takedown are
`cur-content-moderation`.

Decisions cited: `dec-cur-ownership` (option 1, resolved 2026-10-18), `dec-cur-file-policy`
(PDF, images, MP3/M4A; video as links), `dec-cur-retention` (option 1), `dec-spec-approval`.
The old MVP's resources app is no longer in the tree (removed in meta `9a6eb23`), and nothing
here depends on it.

## User flow

A **teacher** opens **Resources** in the main navigation (`/resources`).

1. **Upload files.** They choose or drop one or more files. Each file uploads with progress
   (the `FileUpload` primitive). When a file is accepted it becomes a resource titled with its
   cleaned name, minus the extension, with no category. It appears in the list at once.
   - **Refused** (400, nothing stored). The row shows the server's message in the page's
     language and offers Dismiss: "This type of file can't be uploaded here.", "This file is
     too large. The limit is 20 MB.", the quota message or the unreadable-file message
     (`cur-upload-safety`'s four codes).
   - **Too many uploads** (429, `throttled`) and **storage not set up** (503,
     `storage_not_configured`) also show the server's message. Staging answers 503 until the
     bucket credentials are set (ADR-0062).
   - **Network failure.** The row offers Retry.
2. **Add a link.** "Add link" opens a dialog with title (required), URL (required, `http` or
   `https`), description and category. Saving adds the resource. An invalid URL or an empty
   title is shown on its field.
3. **Find.** The list shows the newest first. Each row shows the title, the category, the kind
   (a file icon with its type and size, or a link icon with the link's host) and the date. A
   category filter narrows the list in the browser.
4. **Open.** A file's "Download" asks for a signed URL and navigates to it. The provider's
   `attachment` disposition makes the browser download the file. A link's "Open" opens the URL
   in a new tab with `rel="noopener noreferrer"`.
5. **Edit.** "Edit" opens a dialog for the title, description and category, plus the URL for a
   link. Replacing a file's bytes is not offered: the teacher deletes it and uploads again.
6. **Delete.** "Delete" asks for confirmation, then removes the resource and, for a file, the
   stored object.
7. **Limit.** A teacher holds at most **500** resources. The 501st create is refused on the
   `title` field with "You can keep at most 500 resources. Delete some to add more."

A **non-teacher** sees no nav item. If they open `/resources` directly, they see "Resources
are for teachers." The API answers `permission_denied` (403) to anyone without a teacher
profile. A teacher who asks for another teacher's resource gets `not_found` (404), which is
the same answer as for an id that does not exist.

## Data model delta

Two tables in `content`, one migration for the schema and one data migration for the seed.

```mermaid
erDiagram
    User ||--o{ Resource : owns
    ResourceCategory |o--o{ Resource : "files under"
    UserUpload |o--o| Resource : "is the file of"
```

- **ResourceCategory**: `slug` (unique), `name`, `is_active`, `created_at`. It is managed in
  the Django admin, like `curriculum.Subject`. A category is retired with
  `is_active = False` and is never deleted. Migration `0003_seed_resource_categories` creates
  four with `update_or_create`: `worksheets` "Worksheets" (أوراق عمل), `reading` "Reading"
  (قراءة), `audio` "Audio" (صوتيات) and `reference` "Reference" (مراجع). The Arabic names
  are subject to `hg-arabic-review`. Names reach a client through
  `pgettext("resource category", name)` (ADR-0058). A category an admin adds shows its stored
  name until a catalog entry ships.
- **Resource**:
  - `owner`: FK to the user model, `CASCADE`, `related_name="+"`.
  - `kind`: `file` or `link`.
  - `title`: 200 characters.
  - `description`: blank allowed, at most 2,000 characters.
  - `category`: nullable FK, `PROTECT`.
  - `upload`: nullable one-to-one to `UserUpload`, `PROTECT`.
  - `url`: blank allowed, at most 2,000 characters.
  - `created_at`, `updated_at`.

  A `CheckConstraint` enforces that a `file` row has an upload and no URL, and a `link` row
  has a URL and no upload. An index on `(owner, -created_at)` serves the list. `kind` never
  changes after creation. The one-to-one is a fixed 1:1 identity (one stored file is one
  resource for its whole life), not something that happens over time, so rule #7 does not
  apply.
- **Hard deletes.** Deleting a resource deletes its row and its upload row in one
  transaction. `content.services.delete_upload` removes the object once the transaction
  commits. A non-current object version expires within 30 days under the bucket lifecycle
  (`dec-cur-retention`, ADR-0062).
- **Expand/contract.** The change is additive only: two new tables and new routes. The
  previous dashboard bundle calls none of them.

**Personal data (ADR-0023).**
- *What.* The teacher's titles, descriptions, URLs and files, linked to the teacher's user id.
  A file can hold anything the teacher puts in it, including a student's name, work or voice,
  so for a child that can be **children's data**.
- *Why.* It is the teacher's own teaching material, which later units assign to students.
- *How long.* Until the teacher deletes it or the account is erased. A deleted object's
  non-current version lasts up to 30 days.
- *Who sees it.* The owning teacher only, through the API. `Resource` is not in the Django
  admin (`ResourceCategory` is). Staff have no view in this unit. No student or parent sees a
  resource until `cur-resource-assignment`.
- *Hooks.* `content.resources` export and erase, at erase order **800**, so the rows go before
  `content.uploads` (900) removes their uploads and objects. Export covers kind, title,
  description, category slug, URL, the file's original name, and `created_at`, in id order.

## API delta

All routes are under `/api/v1/content/` (ADR-0029). Every call needs `IsAuthenticated` and a
teacher profile (otherwise 403 `permission_denied`). Every id is scoped to the caller
(otherwise 404 `not_found`). Errors carry `error_code` (ADR-0058).

| Method and path | Body | Answer |
| --- | --- | --- |
| `GET resource-categories/` | none | 200 `[{slug, name}]`: active categories in seed order |
| `GET resources/` | none | 200 `[Resource]`: the caller's resources, newest first |
| `POST resources/files/` | multipart: `file` (required), `title`, `description`, `category` (a slug) | 201 `Resource`. Throttled with `UploadThrottle` |
| `POST resources/links/` | JSON: `title` and `url` (required), `description`, `category` | 201 `Resource` |
| `PATCH resources/<id>/` | any of `title`, `description`, `category` (a slug or `null`), `url` (links only) | 200 `Resource` |
| `DELETE resources/<id>/` | none | 204 |
| `GET resources/<id>/download/` | none | 200 `{"url": <absolute signed URL>}`. A link resource is 404 |

`Resource` is `{id, kind, title, description, category: {slug, name} | null, url: string |
null, file: {name, content_type, size} | null, created_at, updated_at}`.

**Validation.** A field error is 400 `validation_error` on its field:
- `title` is trimmed and must be 1 to 200 characters.
- `description` is at most 2,000 characters.
- `url` must be absolute with the `http` or `https` scheme and at most 2,000 characters.
- `category` must be an active category's slug.
- Sending `url` for a file resource is refused.
- The 500 limit is reported on `title`, as `curriculum` reports its limits.

**Order on a file create.** The teacher check runs first, then the metadata fields, then the
limit. Then `upload_user_file(owner, kind="resource", file, original_name)` runs. It answers
503 `storage_not_configured` or a 400 refusal before anything is written. The resource row is
written last. All of these steps run in one `transaction.atomic()`. If the row insert fails,
the transaction rolls back and the object is left behind. Its key is random and never signed,
and `cur-content-retention` sweeps it (as `cur-content-storage` documents).

**Download** wraps `content.services.download_url` (300 s, `attachment`) in
`request.build_absolute_uri`. In production this returns the provider's absolute URL
unchanged. Locally and in CI it gives the API origin's `/media/…`, so the dashboard never
builds a URL itself.

## Frontend

- **Route.** `/_authed/resources` (`src/routes/_authed/resources.tsx`, page in
  `-pages/ResourcesPage.tsx`, split by `autoCodeSplitting`). Its loader runs
  `loadNamespace("resources")`.
- **Nav.** One `NAV_ITEMS` entry, `{to: "/resources", labelKey: "nav.resources", requires:
  "teacher"}`, with a lucide folder icon, after Curriculum. `nav.ts` is a shared file:
  `ana-foundation` restructures the nav once and merges first, so the entry goes into its
  structure at the freshness merge.
- **Feature.** `src/features/resources/` holds `api.ts` (through `src/lib/api.ts`),
  `queries.ts`, `schemas.ts` (zod) and these components:
  - `ResourceUpload`: `FileUpload`, `multiple`, and `accept` and `maxBytes` (30 MB) that
    mirror the policy as a convenience. `describeError` shows the server's `detail` for
    `upload_*`, `throttled` and `storage_not_configured` (branching on `error_code`) and
    otherwise the generic message.
  - `ResourceList` with its category filter, and `ResourceRow`.
  - `LinkFormDialog`, `EditResourceDialog`, `DeleteResourceDialog`.
- **States.** Loading (skeleton), empty ("No resources yet. Upload a file or add a link."),
  error (an alert with Retry), not a teacher, and success. Every mutation invalidates the list
  query.
- **Copy.** `locales/{en,ar}/resources.json` and `nav.resources` in `common.json`. All copy
  is subject to `hg-arabic-review`.
- **Baseline.** Styles from tokens only. WCAG 2.2 AA: each row action's accessible name
  includes the resource title, targets are at least 24×24, and the dialogs restore focus.
  Full RTL, and no sideways scroll at 320 px.
- **Budget.** The page, the dialogs and the catalogue are lazy, so the initial JS grows by the
  nav entry and the route stub only. That is within the unit's +3,000-byte allowance.

## Module boundaries

- `content` owns everything here. It calls `kaleem.identity.services` (`get_teacher_profile`,
  plus `get_user_by_email` in the seed) and `kaleem.platform`, both already allowed. **No
  import contract changes**, and no new edge or ADR (`needs_adr: none`).
- `content` keeps its rule that it never decides who may read a file
  (`services.py` docstring). The resource services are the consumer here, and their check is
  ownership: every resource query filters on `owner_id = caller`.
- The e2e account comes from identity's `seed_e2e` (one constant and one `_account` line, the
  established pattern). `seed_e2e_resources` lives in `content` and appends one line to
  `config/e2e_seeds.txt`.
- No events, no Celery task, no beat slot.

## Out of scope

- Any view for students, parents or staff, sharing, assignment (`cur-resource-assignment`),
  lesson attachments (`cur-lesson-resources`), reports, takedown and teacher terms
  (`cur-content-moderation`).
- Replacing a file in place, folders, tags, search, sort options and pagination. The 500
  limit bounds the list.
- Video files: video is shared as a link (`dec-cur-file-policy`). Link previews, and fetching
  or checking a URL on the server.
- Retention purges and the orphan sweep (`cur-content-retention`).
- A real-phone pass. `hg-phone-pass` is deferred, and this unit does not wait for it.

## Test plan

**Backend** (`kaleem/content/tests/`). Upload tests run against `LocalUploadsStorage` on a
temp directory, never live S3. The fixtures are real files of the right shape
(`cur-upload-safety`'s builders).

- **Models.** The `CheckConstraint` refuses a file with a URL, a link with an upload and a
  link with neither. `PROTECT` on `category` and on `upload` is enforced.
- **Services and API, happy paths.** List (newest first, own rows only), a file create (the
  row has the upload, the title is derived from the cleaned name), a link create, a partial
  update, a category cleared with `null`, delete (the row, the upload row and, on commit, the
  object are gone), and download (an absolute URL, 200).
- **Access.**
  - A user with no teacher profile gets 403 on every route.
  - Another teacher's id gets 404 on PATCH, DELETE and download, and their rows are untouched.
  - An anonymous caller gets 403 (the session-auth default).
- **Validation.**
  - The title: blank or whitespace-only is refused, and 201 characters is refused.
  - The description: 2,001 characters is refused.
  - The URL: `javascript:`, `ftp:` and a relative URL are refused, and so is a URL of 2,001
    characters.
  - An inactive or unknown category is refused, except that an edit naming the category the
    resource already has is accepted: a retired category stays on its resources, which can
    still be renamed. The dashboard's edit sends only the fields that changed.
  - `url` on a file is refused.
  - A link's download is 404.
- **Upload path.**
  - An HTML file named `.pdf` gets 400 `upload_type_not_allowed`, an over-cap PDF gets
    `upload_too_large`, and for both no resource row, no upload row and no object exist.
  - With storage not configured, a file create gets 503 and nothing is written.
  - The view lists `UploadThrottle`: the (n+1)th upload is 429 at a rate set with
    `override_settings`, and the links endpoint is not throttled.
- **Limit.** The constant is patched small: the request at the limit passes, and the next is
  400 on `title` for both files and links.
- **Personal data.**
  - The export shape, in id order.
  - Erase removes the teacher's resources and then, through `content.uploads`, their uploads
    and objects in one `erase_user` run.
  - The order 800 runs before 900. A test registers both and asserts no `ProtectedError`.
- **Seeds and i18n.**
  - The category data migration converges on a database with a hand-added row.
  - `seed_e2e_resources` refuses `DEBUG=False`, is idempotent, and removes only its own
    teacher's resources and uploads.
  - Every new message and each seeded category name has an Arabic entry and renders under
    `ar`.
- **Mutation checks.** Revert each of these and see its test go red: the owner filter, the
  teacher gate, the URL scheme check, the limit, the erase order, `UploadThrottle` on the
  files view, and the `build_absolute_uri` wrap.

**Dashboard** (vitest, MSW or mocked `api`).
- The schemas parse both kinds.
- The upload maps each error code to the server's text, and uses the generic text otherwise.
- The link dialog: field errors from a 400, and submit is disabled while pending.
- Edit and delete invalidate the list.
- The filter, the empty, error and not-a-teacher states.
- Nav visibility for teacher and non-teacher.
- The RTL render, and the jsdom axe pass.

**e2e** (`e2e/resources.spec.ts`, its own account `e2e.resources.teacher@kaleem.test`, reset
by `seed_e2e_resources`, budget about 30 s):
1. **An uploaded PDF persists.** Upload a real small PDF and see it listed. After a reload it
   is still listed, and its download URL serves the same bytes (`page.request`).
2. **A disallowed file is refused.**
   - An HTML file named `notes.pdf` with a PDF MIME type passes the browser's `accept` and is
     refused with the type message.
   - A 20 MB + 1 byte PDF passes `maxBytes` and is refused with the size message.
   - After a reload, neither is listed.

   This is the refusal flow `cur-upload-safety` deferred to this unit.
3. **Edit and delete persist.** Add a link, rename it and set a category, then reload: the
   change has persisted. Delete it, confirm, then reload: it is gone.
4. `e2e/routes/content.ts` adds `{path: "/resources", as: "resourcesTeacher"}` to
   `AUTHED_ROUTES`. The Arabic, reflow and RTL sweeps then cover the page, and
   `shell.spec.ts` asserts the Resources link both ways (teacher yes, parent no).

**What e2e does not prove.**
- That the real bucket's `attachment` disposition downloads rather than renders. CI uses the
  filesystem, and staging has no bucket yet.
- The file picker on a phone (`hg-phone-pass`, deferred).

The staging click-through (`dec-d9-substitute`) covers link CRUD and the 503 message for a
file until the credentials are set.

## Open questions

**Resolved.** The owner approved this spec on 2026-11-22 (`dec-spec-approval`) with every
recommendation below, unchanged. The spec was approved because it adds new product behaviour
and because resources can hold children's data. These are the choices that approval covered:

1. **Who sees what:** the owning teacher only. There is no staff view and no Django admin entry
   for resources until `cur-content-moderation`.
2. **Hard delete**, with the bucket's 30-day non-current-version expiry as the only grace
   period.
3. **The four seeded categories** and their Arabic names (the names also go to
   `hg-arabic-review`).
4. **A limit of 500 resources per teacher**, alongside the 1 GiB quota (`cur-upload-safety`).
5. **An uploaded file becomes a resource at once**, titled from its name. The teacher edits
   the title and category afterwards.
6. **A link can point to any `http`/`https` URL.** The server does not fetch it or build a
   preview.

**Owner's answers, 2026-11-22.** All six recommendations were accepted as written: (1) only
the owning teacher sees a resource, with no staff view yet; (2) a delete becomes permanent
after 30 days; (3) the four starting categories Worksheets, Reading, Audio and Reference;
(4) at most 500 resources per teacher on top of the 1 GiB quota; (5) an uploaded file becomes
a resource at once, titled from its file name and editable afterwards; (6) a link may be any
`http` or `https` address, and kaleem never fetches it.
