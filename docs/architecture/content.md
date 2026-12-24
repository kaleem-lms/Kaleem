# content — architecture

Durable, private storage for the files people upload, the checks every upload passes, a
small Python API to use it, and two consumers of its own: the teacher's profile photo
(`/api/v1/content/profile-photo/`) and a teacher's resource library, which the teacher can
share with the students they teach. The store is one table, the service functions, one
storage alias, the upload policy, the personal-data hooks and one operator command. The
library adds two tables, its services, its routes under `/api/v1/content/` and a
**Resources** screen (see "Teacher resources" below); sharing adds one more table and
five services (see "Assigning resources"), and one for the copies a student keeps
(ADR-0086); moderation adds two more, for a family's reports and staff takedowns (see
"Rights, reports and takedown"). Consumers in other modules (teacher applications in
`curriculum`, chat attachments in `messaging`) have their own endpoints and access checks.

Spec: `docs/superpowers/specs/2026-10-25-cur-content-storage-design.md`,
`docs/superpowers/specs/2026-11-22-cur-upload-safety-design.md` (the upload checks),
`docs/superpowers/specs/2026-11-22-cur-profile-photo-design.md` (the profile photo),
`docs/superpowers/specs/2026-11-22-cur-resources-library-design.md` (the library),
`docs/superpowers/specs/2026-12-14-cur-lesson-resources-design.md` (lesson attachments, served
by curriculum),
`docs/superpowers/specs/2026-12-14-cur-resource-assignment-design.md` (sharing) and
`docs/superpowers/specs/2026-12-23-cur-content-moderation-design.md` (rights, reports and
takedown) ·

ADR-0062 (storage and file serving) · ADR-0049 (the edges to curriculum) · ADR-0048 (export and erase hooks).

## Data model

```mermaid
erDiagram
    User ||--o{ UserUpload : "owns"
    UserUpload }o--|| OBJECT : "key"
```

- **UserUpload** — `owner` (FK to the user model, `PROTECT`, `related_name="+"`), `kind`
  (an `UploadKind` value, plain text), `key` (unique, `u/<uuid4 hex>`), `original_name`,
  `content_type`, `size`, `created_at`, `held_at` (null; set when the owner took the file back
  and its consumer keeps it for a limited time). The FK is `PROTECT` so a row, and its object, goes
  only through `delete_upload` or the erase hook, never as a silent cascade.

`key` is a `CharField`, not a `FileField`: a `FileField` resolves its storage once at
import, so tests could not move it onto a temporary directory and production could not tell
"configured" from "not configured" at call time. Kinds are a code enum, so adding one needs
no migration.

## Public API (`kaleem/content/services.py`)

| Call | What it does |
| --- | --- |
| `upload_user_file(owner, kind, file, original_name)` | Checks the file (below), then writes the object and the row. Removes the object if the insert fails. `ValueError` for an unknown kind, `UploadRefused` for a file that fails a check. There is no `content_type` parameter: the type is read from the bytes. |
| `get_upload(id)` | `UploadInfo` (a frozen dataclass; never the model). |
| `download_url(id)` | A signed URL, 300 seconds, `attachment` disposition, the stored type. |
| `hold_upload(id)` | Sets `held_at`, once; the row and object stay. The file moves to the owner's held allowance ("Quota" below). The consumer decides who may still read it and deletes it when its time is up. |
| `delete_upload(id)` | Deletes the row now and the object once the transaction commits. |

`UploadThrottle` is also exported from `content.services`; see "The throttle" below. The
resource services are listed under "Teacher resources".

An unknown id raises `NotFoundError("File", id)` (code `not_found`, with an Arabic catalog
entry). Deleting an already-deleted id is the same not-found.

**The access rule.** The upload functions never decide who may read a file. `download_url`,
`get_upload`, `hold_upload` and `delete_upload` trust their caller, and every consumer checks access
(chat membership, the teaching link, ownership) first. Its own spec states the check. The
resource services are one such consumer, and their check is ownership.
`content` imports `kaleem.platform` and, of the business modules, only the public APIs of
`identity` (`identity.services`) and `notifications` (`notifications.services`: the notices
in `content/notices.py`, ADR-0059). Three import-linter contracts hold it there:
`content imports no business modules except identity` (the name predates the
`notifications` edge, which it does not forbid), `content does not reach past identity's
public API` and `content does not reach past notifications' public API`.

## The upload policy

`upload_user_file` is the only way into the store (ADR-0062), so the checks live there and no
consumer can skip them or get them wrong. They are constants in `kaleem/content/policy.py`;
changing one is a one-line PR. The type is **sniffed from the file's own bytes**
(`sniff.py`, the first 4 KiB, no `libmagic`): the name and the declared type are never used.

| Family | Accepted when the bytes are | Stored as | Size cap (as received) |
| --- | --- | --- | --- |
| image | JPEG, PNG or WebP, one frame, at most 30 megapixels | the same format, re-encoded | 10 MB |
| pdf | `%PDF-` at offset 0 | `application/pdf`, byte for byte | 20 MB |
| audio | MP3 (an ID3 tag or a Layer III frame header), or M4A (an `ftyp` box with `M4A ` as a major or compatible brand) | `audio/mpeg`, `audio/mp4`, byte for byte | 30 MB |

| Kind | Families |
| --- | --- |
| `profile_photo` | image |
| `resource` | pdf, image, audio |
| `message_attachment` | image, pdf |
| `message_document` | pdf |

`message_document` is what a student under 18 sends in a chat (`dec-safeguarding-under-18`):
messaging picks the kind by who is sending, so an image from a child is refused by this
sniffed check and not by a second one in the consumer. Messaging is the first consumer to
call these two kinds (`msg-attachments`, ADR-0074).

Megabytes here are 1024 x 1024 bytes. Anything else is refused, including GIF, HEIC, SVG,
animated PNG and WebP, and every video format (video is shared as a link). A kind that is
added to `UploadKind` without a row in the policy fails `test_policy.py`.

The order inside `upload_user_file`: kind, then `require_storage()` (before the file is read
and before any query), sniff and the kind's families, the cap on the received bytes, the image
re-encode, the owner's quota, the name, then the object and the row. Nothing is written for a
refusal.

- **Image re-encode** (`images.py`). The size in pixels is read from the header and checked
  before any pixel is decoded, so a small file that declares a huge canvas is refused cheaply.
  The image is then decoded, the EXIF orientation is applied, a kind with a row in
  `policy.MAX_IMAGE_EDGE` is scaled down to it (below), and a new file is written with
  nothing but pixels (and transparency): EXIF, GPS, text chunks, colour profiles and print
  resolution are not carried over. CMYK becomes RGB. Pillow's own global pixel limit is left
  alone.
- **Quota.** 1 GiB stored per owner across all kinds, counted on the stored size (after a
  re-encode). Exactly reaching it is allowed. A held file (`hold_upload`) does not count
  against it: held files have an allowance of their own, also 1 GiB
  (`policy.HELD_ALLOWANCE_BYTES`), and only what goes over that counts, so storage per account
  stays bounded. Its users are an unsent message's file (messaging, 30 days) and a library
  file that outlives its delete (an open report or a kept copy).
- **Name** (`naming.py`). Only the last path segment, with control and direction-override
  characters removed, cut to 255 characters, and ending in the sniffed type's canonical
  extension (`.jpg .png .webp .pdf .mp3 .m4a`), so a PDF cannot be saved as `x.html`.
  `content_type` on the row is always the sniffed type, and `size` the bytes stored.
- **Refusals.** `UploadRefused` (in `content.errors`, exported from `content.services`) is a
  `platform` `ValidationError` without a field, so the existing handler answers 400
  `{"detail", "error_code"}`. The codes: `upload_type_not_allowed`, `upload_too_large` (a cap
  or the pixel limit), `upload_quota_exceeded`, `upload_unreadable` (an image that cannot be
  decoded). Messages follow the request's language, each with an Arabic catalog entry.
  Consumers branch on the code alone.
- **Dependency.** `pillow`, upper-bounded at the next major. Its wheel needs no system
  library, so the Dockerfile is unchanged.

### Scaling an image down (`MAX_IMAGE_EDGE`)

`policy.MAX_IMAGE_EDGE = {"profile_photo": 512}`. After the upright turn, an image whose
longer side is over the kind's value is scaled down to it, keeping its aspect ratio; a
smaller one is never enlarged, and a kind with no row (`resource`, `message_attachment`) is
stored at the size it arrived. It happens inside the one re-encode, so the file is still
written anew with no metadata. Why: an avatar is drawn at most 80 CSS px wide and its URL
is re-signed every few minutes, so the browser cannot cache it; a 10 MB camera picture
would be fetched again on every page.

### The throttle

`content.services.UploadThrottle` is a per-user throttle under the scope `upload`, 60 requests
an hour (`config/settings/base.py`; `local.py` raises it to 1000 for the e2e suite). Each
consumer's upload view lists it in `throttle_classes`, and its spec says so. It sets its own
scope, so a view cannot forget a second `throttle_scope` line and be silently unthrottled.

## The profile photo (`cur-profile-photo`)

The first route in `content`, and the template for the next: **the access rule lives in the
consumer.** Spec: `docs/superpowers/specs/2026-11-22-cur-profile-photo-design.md`.

| Call | Who | Result |
| --- | --- | --- |
| `get_profile_photo(owner_id)` | anyone | the owner's newest `profile_photo` as `UploadInfo`, or `None`; reads only the database, so an unconfigured store still answers "no photo" |
| `set_profile_photo(owner, file, original_name)` | a user with a `TeacherProfile` | `PermissionDeniedError` for anyone else, before anything is read; otherwise `upload_user_file(kind="profile_photo")`, then `delete_upload` of every older one, in one transaction, so a refused file leaves the old photo and the old objects leave the bucket only on commit |
| `remove_profile_photo(owner_id)` | anyone | deletes every `profile_photo` the owner has; `NotFoundError` when there is none |

None takes an upload id: a caller can only name themselves. The role check is
`identity.services.get_profile_types`, the first use of the `content -> identity.services`
edge; no import contract changed.

`GET|PUT|DELETE /api/v1/content/profile-photo/` (signed in; `PUT` is multipart, field
`file`, and is throttled with scope `upload`; `GET` and `DELETE` are not). `GET` answers
`{"url": <absolute signed URL> | null}`. The URL is made absolute with
`request.build_absolute_uri`, because the dashboard is on a sibling subdomain and the local
store's `/media/<key>` path would otherwise resolve against the wrong host. `GET` and
`DELETE` are open to any user so that someone who stops being a teacher can still see and
remove their photo. A refused file answers 400 with the `upload_*` codes, a missing
`file` 400 `validation_error`, a non-teacher 403 `permission_denied`, an unconfigured store
503 `storage_not_configured`.

**Who sees it: the teacher, on their own account page and top bar, and no one else.** No
other endpoint, payload or screen carries a photo. Showing it to students or parents needs an
opt-in and, if it goes into scheduling payloads, an ADR (`needs_adr`). Students, parents and
children have no photo (`dec-cur-profile-photos`).

**Dashboard.** A card on `/account` for teachers (`features/content/components/
ProfilePhotoCard`), and the shell's account menu draws the same photo in place of its icon
(`AppShell` asks for it only for a teacher; a failed read leaves initials and shows nothing).
`ui/avatar` keys its root on whether a picture is present, because Radix keeps its "loaded"
state after the image unmounts and a removed photo left an empty circle.

**Content-Security-Policy.** The photo is an `<img>` whose address is signed for the API's
own host, so the dashboard's `img-src` names the API origin (`docker/40-kaleem-runtime-config.sh`,
derived from `KALEEM_API_URL`). `e2e/profile-photo.spec.ts` runs under the
enforced policy, and with the directive reverted the image is blocked (`naturalWidth` 0).

Once uploads live in an object store the signed address is on the store's own origin. The
optional `KALEEM_UPLOADS_ORIGIN` (compose passes `UPLOADS_ORIGIN` to the `dashboard` service
only) names it: an `https://` origin with no path, trailing slash or wildcard, added to
`img-src` in both policy files and to no other directive. Profile photos and chat photos need
it (a chat photo's API address redirects to the signed one, and the policy is checked again
after the redirect). Downloads are navigations, uploads go to the API, and the service worker
answers same-origin requests only. Unset or empty, the policy is the same as without the
variable; a malformed value stops the dashboard container at start.
**Owed at the setup-and-deployment step:** the value itself, set together with the bucket's
credentials (`hg-vps-env`), and a staging check that a profile photo and a chat photo draw
with no violation in the browser console. CI stores uploads on local disk, so no test loads
from a bucket origin.

## The storage alias

`STORAGES["uploads"]` is read at call time. It has three shapes:

| Environment | Backend |
| --- | --- |
| local, test, CI (`base.py`) | `LocalUploadsStorage`, the filesystem under `MEDIA_ROOT`; `url()` accepts and ignores the signing parameters and returns `/media/<key>`, served only with `DEBUG` on |
| production, all four `DJANGO_UPLOADS_*` set | `S3Storage`: private bucket, `s3v4`, virtual-hosted addressing, `querystring_auth`, `querystring_expire=300`, no ACLs, `file_overwrite=True` |
| production, none set | `NotConfiguredStorage`: every operation raises `StorageNotConfigured` |

`StorageNotConfigured` lives in `kaleem.platform.exceptions` (the exception handler cannot
import `content`) and maps to **503** with `error_code` `storage_not_configured`. The
services call `require_storage()` before touching the database, so an unconfigured
deployment writes no row and deletes no row. `get_upload` and the export hook read only the
database and keep working.

Production **never** falls back to the disk, because a file written to a container's disk is
lost at the next colour flip. `ContentConfig.ready()` logs one warning per process when the
alias is `NotConfiguredStorage`; it names the variables and no value. Setting only some of
the four stops the deploy at import (`ImproperlyConfigured`).

Keys are random server-side, so the backend skips the existence check
(`file_overwrite=True`), which would otherwise need the list permission the application key
deliberately lacks.

## Teacher resources

A teacher keeps files and links in one private library. A resource is private to the
teacher who made it (`dec-cur-ownership`, option 1), with two exceptions. Once the teacher
attaches it to a lesson (`cur-lesson-resources`), the students who hold that lesson and their
parents can see its title, address or file name and download the file, through curriculum's
own routes (curriculum checks the student holds the lesson, then calls
`resource_download_url` as the owner; content's routes stay owner only). And once the teacher
shares it with a student they teach (see "Assigning resources"), that student and their
linked parents can see and download it through content's student routes. Deleting a resource
removes it from every live lesson and from every student it is shared with at once; a copy made
when a teaching ended stays (ADR-0086). Staff see a resource only while it
is reported or removed, through the audited review (see "Rights, reports and takedown").

```mermaid
erDiagram
    User ||--o{ Resource : "owns"
    ResourceCategory |o--o{ Resource : "files under"
    UserUpload |o--o| Resource : "is the file of"
```

- **ResourceCategory** — `slug` (unique), `name`, `is_active`, `created_at`. Managed in the
  Django admin; retired with `is_active = False`, never deleted. Migration
  `0003_seed_resource_categories` seeds Worksheets, Reading, Audio and Reference with
  `update_or_create`, so it converges on a database where an admin already added one. Names
  reach a client through `pgettext("resource category", name)`.
- **Resource** — `owner` (FK, `CASCADE`, `related_name="+"`), `kind` (`file` or `link`,
  fixed at creation), `title` (200), `description` (2,000), `category` (nullable FK,
  `PROTECT`), `upload` (nullable one-to-one to `UserUpload`, `PROTECT`), `url` (2,000),
  `rights_version` (the rights wording confirmed at upload; `""` for a link, and for a file
  uploaded before the confirmation existed),
  `deleted_at` (null; set only when deleted while reported), `created_at`, `updated_at`. A `CheckConstraint` makes a file row carry an upload and no
  URL, and a link row a URL and no upload. The index `(owner, -created_at)` serves the list.
  `Resource`, `ResourceReport` and `ResourceTakedown` are **not** in the admin, which
  records no reads.

The services (`content.services`) return frozen dataclasses, never models:

| Call | What it does |
| --- | --- |
| `list_resource_categories()` | The active categories, in seed order. |
| `list_resources(owner_id)` | The owner's resources, newest first. |
| `create_file_resource(owner, file, ...)` | Checks the limit, then `upload_user_file(kind="resource")`, then writes the row, in one transaction. A refused upload or an unset store writes nothing. The title defaults to the cleaned file name without its extension. |
| `create_link_resource(owner_id, title, url, ...)` | Validates and writes a link. The server never fetches the address. |
| `update_resource(owner_id, id, ...)` | A partial update; `category=None` clears it; `url` is refused for a file. |
| `get_resources(owner_id, ids)` | The owner's resources among `ids`, as `{id: ResourceInfo}`, in one query. An id that is absent, deleted or someone else's is simply missing, so the caller cannot tell the three apart. Used by `curriculum` to resolve a lesson's attachments. |
| `delete_resource(owner_id, id)` | Deletes the row and its upload row in one transaction; the object goes on commit. With an open report or a kept copy, the row and file stay, hidden (below). |
| `resource_download_url(owner_id, id)` | The upload's signed URL. A link has none (404). |

Every query filters on `owner_id`, so another teacher's id is the same `not_found` as an id
that does not exist. Rules: a title of 1 to 200 characters, a description of at most 2,000,
an `http` or `https` address of at most 2,000 characters (checked again on the way out in the
dashboard), an active category (an update may keep the one a resource already has after it is
retired, but not move to one), and **at most 500 resources per teacher** (reported on
`title`, counted under a per-owner advisory lock so two concurrent creates cannot both pass; a test asserts the lock is taken before the
insert).

Routes, all under `/api/v1/content/`, teacher profile required (403 `permission_denied`
otherwise), errors carry `error_code`:

| Route | Answer |
| --- | --- |
| `GET resource-categories/` | `[{slug, name}]` |
| `GET resources/` | the caller's resources |
| `POST resources/files/` | 201; multipart, throttled with `UploadThrottle`; `rights_version` (required: a missing, blank or unknown one is a 400 on that field) |
| `POST resources/links/` | 201; JSON, not throttled. `category` is a slug or absent: `null` is refused |
| `PATCH resources/<id>/` | 200; `category` may be `null` to clear it |
| `DELETE resources/<id>/` | 204 |
| `GET resources/<id>/download/` | `{"url": <absolute signed URL>}` |

The download is wrapped in `request.build_absolute_uri`, so the provider's absolute URL is
unchanged and the local store's `/media/...` becomes an API-origin URL the dashboard can
navigate to without building one itself.

**Personal data (`content.resources`).** Export: kind, title, description, category slug, URL,
the file's original name, `rights_version` and `created_at`, in id order; a resource deleted
while reported is left out. Erase: removes the rows at
`order=800`, before `content.uploads` (900) removes their uploads and objects, so no
`ProtectedError`. The category table is reference data, listed as such in the
personal-data coverage guard.

**Screen.** `/resources` (the nav shows it to teachers, students and parents; anyone with none
of the three who opens it is told it is not for them). The route, page, dialogs and the
English and Arabic text are lazy chunks. The
upload is the `FileUpload` primitive, which shows the server's own message for
`upload_*`, `throttled` and `storage_not_configured`.

**e2e.** `seed_e2e` creates `e2e.resources.teacher@kaleem.test`, and `seed_e2e_resources`
(DEBUG only, listed in `config/e2e_seeds.txt`) empties that teacher's resources through the
services before each run.

## Assigning resources

A teacher gives a resource of their own library to the students they teach now, and takes it
back; a student sees what they hold, and a linked parent sees their children's, read only
(`dec-cur-parent-visibility`). Spec `2026-12-14-cur-resource-assignment-design.md`.

```mermaid
erDiagram
    Resource ||--o{ ResourceAssignment : "is assigned as"
    User ||--o{ ResourceAssignment : "holds"
```

- **ResourceAssignment** — `resource` (FK, `CASCADE`, `related_name="assignments"`),
  `student` (FK to the user model by string, `CASCADE`, `related_name="+"`), `created_at`.
  Unique on `(resource, student)`; the index `(student, -created_at)` serves the student's
  list. There is no `assigned_by` (the assigner is always the owner) and withdrawal is a hard
  delete, so assigning again makes a new row. Not in the admin.

**Who may do what.** The teaching link gates the teacher's side only: assign and withdraw
check every student against `kaleem.platform.teaching.student_ids_taught_by(teacher_id)`
(scheduling answers the port; `content` imports neither `scheduling` nor `curriculum`). The
student's side takes no actor and no link check, so **a student keeps what they were given
after a teacher change** (`dec-cur-ownership`). The view authorizes the viewer: the student
or `identity.services.is_parent_of`. Anyone else, and an id that is not an account, get the
same 404.

| Call | What it does |
| --- | --- |
| `list_resource_assignments(teacher_id, id)` | `ResourceRoster`: the teacher's current students (name order) and which of them hold the resource. |
| `assign_resource(teacher_id, id, student_ids=...)` | Locks the owned resource row, checks every student against the port (404 "Student not found." for any that is not taught, nothing written), then `bulk_create(ignore_conflicts=True)`. 1 to 50 students (`students` 400 otherwise). Returns the roster. Tells each student who gained a row (bell and email) and each of their parents (email only) once per call, saying nothing about the resource (`content/notices.py`; see `notifications.md`, Producers). Withdrawing tells nobody. |
| `withdraw_resource(teacher_id, id, student_ids=...)` | The same checks, then one filtered delete; an absent pair is ignored. |
| `list_student_resources(student_id)` | `AssignedResourceInfo` list, newest assignment first, with the teacher's name. Two queries however many rows. |
| `student_resource_download_url(student_id, id)` | The signed URL of a held file. A resource the student does not hold, and a link, are the same 404. |

While the teaching lasts, a teacher's edit shows through (no snapshot). Deleting a resource, or
erasing its owner, removes every student's row through the `CASCADE`; a teacher change turns it
into a copy (below).

### Kept copies (ADR-0086)

When the teaching ends, `freeze_assigned_resources` (the teaching port) turns each of the
pair's rows into a **KeptResource**: `resource` (PROTECT; kind and file never change),
`student`, the title, description, category and address as they were, `assigned_at`, `kept_at`.
A row with `assigned_at` is in the student's library, at most one per student and resource; a
row without it is held only through a kept lesson.

- **A deleted resource outlives the delete while a copy exists**, hidden, its file on the
  teacher's held allowance. `destroy_if_unkept` destroys it only with no open report and no copy,
  and is the one rule used by delete, `staff_resolve` and wherever a copy is dropped.
- **Takedown** covers copies: every read, download and report of one goes through
  `reports.visible_copies`. Staff can remove, and restore, a deleted resource while a copy
  exists; its teacher is not told in that case. The staff report detail says `resource.kept`.
- **Given again**, the direct copy is replaced by the live row.
- For curriculum, which has decided the viewer: `keep_resources`, `get_kept_resources`,
  `kept_resource_download_url`, `report_kept_resource`, `release_kept_resources`.
- **Personal data (`content.kept_resources`, erase order 700).** Export: what the person keeps
  (title, kind, dates), and for a teacher the copies of their material (words, address, file
  name), never who keeps them. Erase: a student's copies, then any deleted resource only they
  were keeping; a teacher's erasure removes every copy of their material.

Routes, all under `/api/v1/content/`:

| Route | Answer |
| --- | --- |
| `GET resources/<id>/assignments/` | `{students: [{id, name}], assigned: [student id]}`; teacher profile and ownership |
| `POST resources/<id>/assignments/` | `{students: [id]}`, the roster |
| `POST resources/<id>/assignments/withdraw/` | `{students: [id]}`, the roster |
| `GET students/<user id>/resources/` | `[{id, kind, title, description, category, url, file, teacher: {name}, assigned_at}]`; the student or their parent |
| `GET students/<user id>/resources/<id>/download/` | `{"url": <absolute signed URL>}`; 503 `storage_not_configured` with no bucket |

**Personal data (`content.resource_assignments`).** Export: the resource's title and kind and
the date assigned, in id order (no address, no file key; the resource is the teacher's data).
Erase: the student's rows at `order=700`, before `content.resources` (800). A teacher's erase
needs no hook of its own: deleting their resources removes their students' rows. Who sees the
rows: the student, their linked parents (read only) and the owning teacher while they teach
that student; not the Django admin.

**Screen.** `/resources` is role-aware. A teacher gets the library, with an **Assign** dialog
on each row (a checkbox per current student; Save sends exactly the difference). A student
gets "Your resources", a parent "Resources for <child>" with a picker when there is more than
one choice, and an account that is both a teacher and a student or parent gets the library
first, then the shared list under it. A file has **Download**, a link **Open**; nothing writes.

**e2e.** `seed_e2e_resource_assignment` (DEBUG only, listed after `seed_e2e_resources` in `config/e2e_seeds.txt`)
empties `e2e.teacher@kaleem.test`'s library; `e2e/resource-assignment.spec.ts` drives assign,
the student's list and download, the parent's read-only view and withdraw.

## Rights, reports and takedown (`cur-content-moderation`)

Teachers keep ownership of what they share (`dec-cur-copyright`). A teacher confirms, before
uploading a file, that they may share it; a student or linked parent can report a resource they
were given; staff review it, remove it from everyone and can restore it, and the teacher is
told why. Code: `content/reports.py` (reporting and the visibility rule; imports no
`services`), `content/moderation.py` (staff review, takedown, retention) and
`content/api/staff_views.py`.

**Rights confirmation.** `policy.RIGHTS_VERSIONS` is a set of the wording versions the server
accepts, so new wording deploys beside the old. The dashboard's picker is off until the box is
ticked (`features/resources`, `RIGHTS_VERSION`; a test pins the English wording to it). Links
have no box: only an address is stored.

```mermaid
erDiagram
    Resource ||--o{ ResourceReport : "is reported as"
    Resource ||--o{ ResourceTakedown : "is removed by"
```

- **ResourceReport** — `resource` (null once the resource is gone), `teacher`, `reporter`,
  `title`, `url` and `kind` as they were when reported, `reason`, `note` (1,000), `status`
  (`open`, `dismissed`, `removed`), `staff_note`, `created_at`, `resolved_at`, `resolved_by`.
  One open report per reporter and resource.
- **ResourceTakedown** — a row over time, never a flag: `resource`, `teacher`, `title`,
  `reason`, `message` (500, what the teacher reads), `staff_note`, `created_by`, `created_at`,
  `restored_at`, `restored_by`, `restore_note`. At most one per resource without
  `restored_at`; a resource is **removed** while such a row exists.

**One rule.** `reports.visible_resources()` leaves out removed and deleted resources, and every
read that shows or serves a resource goes through it: `get_resources` (so lessons follow with
no change in curriculum), both download calls, the student's list, and the teacher's edit,
assign, withdraw and roster calls, which answer 404. Only `list_resources` keeps removed ones,
marked `removed: {at, reason, message}`, so the teacher can read why and delete it.
A download address already issued stops working within five minutes (its signature's life).

**Order of writes.** Report, delete, dismiss, remove and restore each lock the `Resource` row
first and read the state in a later statement (`reports.lock_resource`), so a report either
lands before a delete and keeps the file, or gets the 404 (a two-connection test,
`tests/test_resource_report_race.py`).

**Delete while reported.** The resource is gone for the teacher and students at once, with the
same 204. The row and the file are kept (`deleted_at`, `hold_upload`) until the last open report
is resolved, then deleted.

**Public calls.** `report_student_resource(reporter_id, student_id, resource_id, reason, note)`
and `report_resource(reporter_id, owner_id, resource_id, reason, note)` (for curriculum, after
it has checked the student holds the lesson) return `(ReportState, created)`;
`my_resource_reports(reporter_id)` gives the newest per resource as `open` or `closed`.
`ResourceReportThrottle` (`resource-report`, 10 an hour) is one budget for both report routes.

| Route (under `/api/v1/content/` unless said) | Who | Result |
| --- | --- | --- |
| `POST students/<sid>/resources/<rid>/reports/` | the student or a linked parent | 201, or 200 for a repeat of an open report |
| `POST /api/v1/curriculum/students/<sid>/lessons/<lid>/resources/<rid>/reports/` | the same, and the student holds the lesson | same |
| `GET resource-reports/mine/` | signed in | the caller's own reports' state |
| `GET staff/resource-reports/?status=open\|closed` | `IsStaff` | queue: open oldest first; closed = resolved in 90 days or still removed |
| `GET staff/resource-reports/<id>/` | `IsStaff` | report, other open reports, the resource now, the takedown; 404 unless open or removed |
| `GET staff/resource-reports/<id>/download/` | `IsStaff` | `{url}`, `Cache-Control: no-store` |
| `POST staff/resource-reports/<id>/resolve/` | `IsStaff` | `dismissed` closes one; `removed` closes all open ones and tells the teacher; 409 if already resolved or the teacher deleted it |
| `POST staff/resource-takedowns/<id>/restore/` | `IsStaff` | needs a note; 409 if already restored or deleted |

A request by someone who does not hold the resource answers the same 404 body as an unknown id,
before the body is validated. Each staff `GET` writes its `StaffRead` row first
(`content.staff_report_queue_viewed`, `content.staff_report_viewed`,
`content.staff_reported_file_opened`), naming every teacher and reporter shown; an empty queue
names nobody and writes none.

**Notices** (`content/notices.py`): the teacher gets `content.resource_removed` (in app and
email, mandatory) and `content.resource_restored`; every active staff user gets
`content.resource_reported` per new report. None carries a title, reason, note or name. The
open-report count is registered with `kaleem.platform.staff_queues` for the staff Home.

**Personal data (`content.moderation`).** What: who reported which resource and why, their
note, the resource's title and link at that time; what staff removed and why. A reporter may be
a child. Export: the reports the person filed and, for a teacher, their takedowns; reports about
a person and staff notes are left out. Erase (`order=100`): refused with `erasure_on_hold`
while a report on the teacher's resource is open; otherwise the reporter's notes and, on the
teacher's closed records, titles, links and messages are blanked. **Retention**
(`moderation.purge_moderation_records`, 365 days): a report after it is resolved; a takedown
after its restore, or after the removal once the resource is gone. **A report is kept while its
resource is removed**, dismissed ones too, because its review page is where staff restore it;
after a restore it goes 365 days after its resolution or the last restore, whichever is later,
so a report resolved
before the restore leaves with the takedown. Once the resource is deleted there is nothing to restore and the
report counts from its resolution again. An open report and a standing takedown are never
purged. The Celery task `content.tasks.purge_moderation_records` runs nightly at 03:41 UTC
(beat entry `content-purge-moderation-records`); it is idempotent, so both colours' beats
dispatching it is harmless.

**Screens.** `/resources` (the box, the removed row), Report on a student's or parent's resource
rows and lesson resources, and `/staff/resource-reports` with its review. `e2e/
resource-moderation.spec.ts` drives rights, report, takedown and restore.

## Bucket and IAM setup

Deferred to the setup-and-deployment step. Per environment, one bucket and one IAM user; the
exact settings (Block Public Access, bucket-owner-enforced, SSE-S3, versioning, the 30-day
lifecycle rule, the deny-insecure-transport policy, and the four-action inline IAM policy)
are in the spec's "Owner setup" section. The application key has no list and no version
actions, so a leak cannot permanently destroy stored files.

## Unowned uploads (the two application kinds)

`UserUpload.owner` is nullable. `policy.UNOWNED_KINDS` holds exactly `application_cv` (PDF) and
`application_certificate` (PDF or image), the kinds a person with **no account** may have
stored (a teacher applicant). `upload_user_file(owner=None, ...)` is allowed only for them: any
other kind with no owner raises `ValueError`. Everything else runs unchanged (the store is
checked first, the type is sniffed from the bytes, the family caps, the image re-encode, name
cleaning) except the per-owner quota, which has no owner to count against: the consumer bounds
the count (curriculum allows one CV and three certificates per application). The export,
erase and quota paths filter by owner, so they never see an unowned row; the consumer holds
the upload's id and deletes it with `delete_upload` when its own row goes.
`ensure_storage_configured()` lets a consumer refuse before it reads a request body.

## Personal data (`content.uploads`)

- **Export** — metadata only: kind, original name, content type, size and creation time, in
  id order. No key and no URL (a URL is not deterministic; a key is internal). Delivering the
  bytes is the export unit's job.
- **Erase** — deletes the user's rows and, on commit, their objects. Registered with
  `order=900`, so a consumer whose rows point at an upload runs its erase hook first. With no
  store configured it raises instead of deleting rows it could not delete objects for (and
  does nothing for a user with no rows).
- A failed object delete is logged and skipped, never raised: the row is already gone, and a
  surviving object is an unreachable orphan that `cur-content-retention` sweeps.
- Retention: the row and object live until a consumer deletes them or the user is erased; a
  non-current version stays in the bucket for up to 30 days (`dec-cur-retention`). A held file
  is exported and erased like any other, with one exception: the file of a resource deleted
  while reported is left out of the export (as is the resource in `content.resources`), so the
  export never tells a teacher there is a report.

## Operator command

`manage.py check_upload_storage` writes a random canary under `canary/`, reads it back,
fetches its signed URL when that is an absolute `https` URL, and deletes it. Any failure
exits non-zero and names the step (`write`, `read`, `url`, `fetch`, `delete`); with no store
it exits non-zero saying "not configured". `--keep` leaves the canary and prints its key;
`--existing <key>` checks and deletes one an earlier run kept. Run with `--keep` before a
deploy and `--existing` after the colour flip to prove a file survives.

## Not here

Any endpoint or permission check other than the profile photo's, the resource library's and
assignment's and moderation's (other modules' consumers, such as message attachments, have
their own); the lesson-attachment
routes, which are curriculum's (`docs/architecture/curriculum.md`); replacing a file in
place, folders, tags, search and pagination of resources; retention purges of uploads and the
orphan sweep (`cur-content-retention`); the offsite copy and restore drill
(`cur-media-backup`); serving through kaleem's domain or a CDN; the live value of
`UPLOADS_ORIGIN` (see the profile photo section).
