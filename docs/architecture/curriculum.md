# curriculum — architecture

What kaleem teaches, and who teaches or wants to study it. Its core is two halves: a `Subject`
catalogue with the teacher and student links to it (`curriculum` exists this early because
Phase C's matcher needs subject as an input), and the course builder, where a teacher makes
a `Course` of ordered `Unit`s and `Lesson`s, and gives lessons to the students they teach
(`LessonAssignment`). The public teacher application and its staff review live here too
(below).

Specs: `docs/superpowers/specs/2026-09-04-phase-c0-matching-inputs-design.md` (subjects,
ADR-0031, shipped Phase C0) · `docs/superpowers/specs/2026-10-18-cur-course-structure-design.md`
(the course builder, v1 wave 2) · `docs/superpowers/specs/2026-10-25-cur-lesson-assignment-design.md`
(assigning lessons and the student's view, v1 wave 3).

## Data model

```mermaid
erDiagram
    User ||--o{ TeacherSubject : teaches
    User ||--o{ StudentSubjectInterest : "wants to study"
    Subject ||--o{ TeacherSubject : "taught as"
    Subject ||--o{ StudentSubjectInterest : "wanted as"
```

- **Subject** — `slug` (unique), `name`, `is_active`, timestamps. Admin-managed, so adding
  a fourth subject is a row rather than a migration and a deploy. Seeded with `quran`,
  `tafsir` and `arabic` by migration `0002_seed_subjects`, which uses `update_or_create` so
  it converges on a database where a row was added by hand instead of failing the deploy.
  Retiring a subject means `is_active = False`, never a delete — existing links stay
  readable.
- **TeacherSubject** — `user` → `subject`, unique together. A teacher teaches many.
- **StudentSubjectInterest** — `user` → `subject`, unique together. A student wants many.

Both links are **rows, not a JSON blob on a profile** (rule #3) and **many-over-time, not a
`OneToOneField`** (rule #7). Both key to `AUTH_USER_MODEL` **by string**, which is what lets
this module reference users without importing `identity`'s models.

### The course builder

```mermaid
erDiagram
    User ||--o{ Course : owns
    Subject ||--o{ Course : "is the subject of"
    Course ||--o{ Unit : "ordered by position"
    Unit ||--o{ Lesson : "ordered by position"
```

- **Course** — `owner` → user (by string, CASCADE), `subject` → `Subject` (PROTECT:
  subjects are retired, never deleted), `title` (200), `description` (at most 2,000
  characters), timestamps. A course is **private to its owning teacher**
  (dec-cur-ownership, option 1: students keep access after a teacher change, which binds
  cur-lesson-assignment, not this table).
- **Unit** — `course` (CASCADE), `title`, `position`. **Lesson** — `unit` (CASCADE),
  `title`, `body` (plain text, at most 20,000 characters), `position`. A lesson belongs to
  one unit for good: lessons do not move between units.
- **Positions are 0-based and dense** (0..n-1) after every add, delete and reorder. Each
  `(parent, position)` pair has a `UniqueConstraint` with `deferrable=DEFERRED`, so a
  reorder can rewrite every position in one transaction without tripping over a
  half-finished swap. ⚠ pytest-django never commits, so a deferred violation passes
  silently in an ordinary test: `test_models.py` forces the check with
  `SET CONSTRAINTS ALL IMMEDIATE`, and swapping inside one transaction is its own test.
- **Limits**, enforced in the services, not the database: 50 courses per teacher, 50 units
  per course, 100 lessons per unit. A limit is reported as a 400 on the `title` field.
- **Deletes are hard deletes.** Deleting a course takes its units and lessons with it.

### Lesson assignment

```mermaid
erDiagram
    Lesson ||--o{ LessonAssignment : "is assigned as"
    User ||--o{ LessonAssignment : holds
    LessonAssignment {
        datetime created_at
        datetime completed_at "nullable"
    }
```

- **LessonAssignment** — `lesson` → `Lesson` (CASCADE, `related_name="assignments"`),
  `student` → user (by string, CASCADE, `related_name="lesson_assignments"`), `created_at`,
  `completed_at` (nullable; null means not done), unique on `(lesson, student)`. The assigner is always the course's owner, so there is no
  `assigned_by`. **Withdrawal is a hard delete**; assigning again later makes a new row. Many
  rows over time, never a `OneToOneField` (rule #7).
- **What removes a row.** The teacher withdrawing it; deleting the lesson, its unit or its
  course (the cascade, so a deleted course disappears from every student who holds it live);
  the teaching ending, which turns the row into a kept lesson (ADR-0086, "Kept lessons"
  below); erasing the student; erasing the teacher (their courses go, and the cascade takes the
  assignments).
  A lesson added to a unit later is **not** assigned automatically.
- **A student keeps their lessons after a teacher change** (dec-cur-ownership, option 1), as
  they were when the teaching ended (ADR-0086, "Kept lessons" below).
  `get_student_curriculum` makes no teaching-link check. The teacher's side is the opposite:
  every teacher service checks the link *now*, so a former teacher cannot list, assign to or
  withdraw from that student.
- **Parents** see their linked children's lessons read-only (dec-cur-parent-visibility,
  option 1), including which are done. A parent never marks anything.
- **Completion** (cur-lesson-completion). Only the student marks a lesson done, and only one
  they hold: holding the row is the right to mark it, so there is no profile or teaching-link
  check, and a student still marks after a teacher change. The row holds the current state
  and nothing else, so there is no history of marks and undos and no new table. Marking sets
  `completed_at` only where it is null (one `UPDATE`), so a second mark, or two racing, keep
  the first date. Undo sets it back to null, and neither call fails on a lesson already in
  the state asked for. A teacher, a parent, a classmate and an unknown id all get the same
  404 "Lesson not found." (the error carries the `error resource` entry, so it is answered in
  Arabic). Editing a lesson keeps it done. **Withdrawing a done lesson forgets that it was
  done** (the row is hard-deleted), and assigning it again starts not done: the owner's answer
  to Q3, so completion does not survive in a table of its own. **The event**
  (`eng-more-sources`, `curriculum/events.py`): a mark that changes a row from not done to
  done publishes `curriculum.lesson_completed` (version 1: `lesson_id`, `student_id`,
  `occurred_at` = the stored `completed_at`) in the same transaction, so a second mark, a 404
  and a rollback publish nothing, and an undo publishes nothing. Engagement subscribes and
  rewards a lesson once; curriculum offers it no read service (engagement may import only
  identity), so the HTTP reads below are the read API.

ADR-0023 for assignments: the table holds which lessons a student holds and since when,
linked to the student's user id (for a child account, children's data), plus whether and
when the student marked each one done. It is what the student studies and tracks. Kept until
the teacher withdraws it, the lesson, unit or course is deleted, the student's account is
erased, or the teaching ends, when it becomes a kept lesson that carries the date assigned and
the date done (ADR-0086). Seen by the student, their linked parents (read-only) and the owning
teacher while they teach that student, who sees only progress, never a way to change it; not in
the Django admin (dec-admin-surface).

ADR-0023: the course, unit and lesson tables hold text a teacher writes (titles,
descriptions, lesson bodies), linked to the teacher's user id; nothing about students. Kept
until the teacher deletes it or the account is erased (a student's kept copy, ADR-0086,
outlives a delete). Edited by the owning teacher only; the words of an assigned lesson and of
its course and unit are also read by the student who holds it and that student's parents. All
of it is through the API; none of these three tables is in the Django admin.

### Lesson resources (cur-lesson-resources)

```mermaid
erDiagram
    Lesson ||--o{ LessonResource : "lists"
    LessonResource }o..|| Resource : "resource_id (no FK, content's table)"
```

A teacher puts resources from their own library (`content.Resource`) on a lesson, in an
order they choose. A student who holds the lesson, and that student's parents, read the
list and download a file or open a link. Spec:
`docs/superpowers/specs/2026-12-14-cur-lesson-resources-design.md`.

- **LessonResource** (migration `0008_lessonresource`) — `lesson` (CASCADE, `related_name`
  `resource_links`), `resource_id` (a plain `BigIntegerField`, as
  `ApplicationDocument.upload_id` is: curriculum never touches content's tables),
  `position` (0-based, dense), `created_at`. `UniqueConstraint(lesson, resource_id)` and a
  DEFERRED `UniqueConstraint(lesson, position)`, the builder's reorder pattern.
- **Services** (`curriculum.services`): `attach_lesson_resource(teacher_id, lesson_id,
  resource_id)`, `detach_lesson_resource(...)`, `reorder_lesson_resources(teacher_id,
  lesson_id, resource_ids)` and `lesson_resource_download_url(student_id, lesson_id,
  resource_id)`. The three writes lock the course row first (the builder's rule), prune the
  lesson's dead links, then act, and answer with the whole course tree. `_tree` and
  `get_student_curriculum` carry `resources` on every lesson, in position order.
- **Reads go through `content.services.get_resources(owner_id, ids)`**, one owner-scoped
  query. The student view groups by the course's owner, so it costs one content query per
  distinct teacher and none for a lesson list with no resources, never one per lesson.
- **Rules.** At most 20 resources per lesson (400 on `resource`, "A lesson can have at most
  20 resources."). Attaching one already on the lesson is a no-op. A resource that is not
  the teacher's and one that does not exist are the same 404 "Resource not found.". A
  reorder whose ids are not exactly the lesson's current set is a 409 and writes nothing.
- **Removed by staff** (`cur-content-moderation`). `get_resources` leaves a removed resource
  out, so it leaves the student's lessons and the teacher's tree and cannot be attached, and it
  returns on restore unless the teacher changed that lesson's resources meanwhile (the dead
  link is pruned on that write).
- **Reporting from a lesson.** `report_lesson_resource(...)` and `POST
  students/<user id>/lessons/<lesson id>/resources/<resource id>/reports/` check the student
  holds the lesson (the same check as the download), then call
  `content.services.report_resource`. See `content.md`.
- **Deleting a resource** removes it from every live lesson at once, with no in-use refusal,
  and the delete makes no copy (a copy made when a teaching ended stays, ADR-0086). `content` cannot see curriculum's links (ADR-0049), so a link whose resource
  no longer resolves is left out of every read and pruned, with the rest renumbered, on the
  lesson's next resource write. Dead rows can sit until then; they are invisible and
  bounded by the per-lesson limit. Deleting a lesson, unit or course drops its links; the
  resources stay in the library. Withdrawing the lesson from a student takes its resources
  with it. When the teaching ends, the lesson and its resources become kept copies
  (ADR-0086, "Kept lessons" below), which the teacher's later edits and deletes do not reach.
- **Download.** `GET students/<user id>/lessons/<lesson id>/resources/<resource id>/download/`
  is for that student or a linked parent (the view); the service then checks that the
  student holds the lesson and that the link exists, and returns
  `content.services.resource_download_url(course.owner_id, resource_id)`, made absolute
  with `request.build_absolute_uri` as content's own download is. A stranger, a lesson not
  held, a resource not on the lesson, a deleted resource and a link (it has no file) all
  get the same 404 body.
- **Personal data (ADR-0023).** Which of a teacher's resources are on which of their
  lessons, linked to the teacher through the course. Through the link a resource's title,
  address, file name and file are visible to the students who hold the lesson and to their
  parents, and a file can contain anything the teacher put in it, so this can be children's
  data shown to other students. Held until the teacher detaches it, deletes the resource,
  lesson, unit or course, or their account is erased. Seen by the owning teacher, a student
  while they hold the lesson, and that student's parents (read only); not in the Django
  admin. `COURSES_MODELS` gains `curriculum.LessonResource`; the teacher's export lists each
  lesson's resource ids in order (the resources themselves are in `content.resources`),
  and erasure is the existing course cascade. A student's export is unchanged.

### Teacher applications (adm-teacher-application)

Someone who wants to teach applies at the public `/apply`, and staff decide under `/staff`
(Flow 3, BR-12). The tables live here because identity may import no other business module
and the files must go through `content.services`; curriculum already may call both.

```mermaid
erDiagram
    TeacherApplication }o--o{ Subject : "wants to teach"
    TeacherApplication ||--o{ ApplicationAnswer : has
    TeacherApplication ||--o{ ApplicationDocument : has
    ApplicationQuestion |o--o{ ApplicationAnswer : "asked as"
    User |o--o{ TeacherApplication : "approved as"
```

- **ApplicationQuestion** — `label_en`, `label_ar` (1 to 200 each), `kind` (`short` up to 255
  characters, `long` up to 4,000), `required`, `is_active`, `position`. Reference config with
  no personal data (listed in `NOT_PERSONAL`). At most 20 active; a question is retired,
  never deleted.
- **TeacherApplication** — `full_name`, `email`, `language` (`en`/`ar`, from the request),
  `video_url` (https only; a link, never fetched or embedded), `subjects` (plain M2M: Django
  cannot say PROTECT on the automatic through table, and subjects are retired, never
  deleted), `status` (`pending`/`approved`/`rejected`), `submitted_at`, `decided_at`,
  `decided_by` (SET_NULL), `rejection_reason` (at most 1,000), `teacher_user` (PROTECT, set on
  approval). Index on `(status, submitted_at)`.
- **ApplicationAnswer** — keeps `label`, the question's text as the applicant saw it, so
  editing or retiring a question never changes what a past answer says.
- **ApplicationDocument** — `upload_id` is a plain unique integer, not a foreign key
  (as `messaging` holds content ids, ADR-0074), and `name`, `content_type`, `size` are
  copied from `UploadInfo`. One `cv` (PDF) and up to three `certificate`s (PDF or image) per
  application; the files are `content` uploads with **no owner**.

**The public form.** `GET teacher-applications/form/` returns the active subjects and
questions in the request's language and, when set up, the security check's widget settings
(`captcha`: provider, public site key, script address, the support address). `POST` takes one
multipart body. The order is the control: throttles before the body is read (5 an hour per
address, fail-closed, and `content.UploadThrottle`); the store and the declared length (85 MB)
before it is parsed; the honeypot and the per-email limit (3 a day) before any field is judged;
every field error at once; the security check, verified with the provider before any file is
read; then each file through `upload_user_file(owner=None, ...)`. One transaction: a refused
file rolls every row back. The 201 body is empty and never depends on whether the address has
an account. The receipt email is queued on commit, and only when delivery is set up. It
greets nobody by name and carries nothing that was typed into the form: the address may be
anyone's. The decision email staff send after review does greet by name.

**The security check** (`kaleem/platform/captcha.py`) is Cloudflare Turnstile. Not configured
(either `DJANGO_TURNSTILE_SITE_KEY` or `DJANGO_TURNSTILE_SECRET_KEY` missing) is a supported
state: the form works behind the other protections and startup logs one WARNING naming the
missing variables. Configured, it is never skipped: a refused token is 400 `captcha_failed`, a
missing one 400 `captcha_required`, and a provider that cannot be reached or reports a fault of
its own or a wrong secret is 503 `captcha_unavailable`. A field error does not spend the
token. The secret, the token and the client address are never logged.

**Staff** (`IsStaff`, under `/api/v1/curriculum/staff/`): list (by status, newest first, at
most 200 and a `truncated` flag), one application, a file's 300-second link, approve, reject,
erase, and the question editor. Every endpoint that returns or changes an application writes one
`StaffRead` in the request's transaction, naming the application by ref
(`curriculum.teacherapplication:<id>`) and the teacher's user id once there is one
(ADR-0069, amended). **Approve** calls `identity.staff_create_teacher` (a new account, out of
the matching pool, set-password link queued on commit) and gives the new teacher the
applicant's subjects; an address any account already uses is refused on `email` and the
application stays pending. **Reject** emails the applicant, in their language, with the
optional reason. **Erase** (pending or rejected) deletes rows, answers, stored files and the
staff reads naming it. A decision locks the row (`SELECT ... FOR UPDATE`) and answers 409 if it
was already taken.

**Retention (the owner's answer to Q4).** Rejected: 6 months (183 days) after the decision.
Pending: 12 months (365 days) after submission. Withdrawn: erased by staff on request. Approved:
the teacher account's lifetime, erased with it. `curriculum.tasks.purge_expired_teacher_applications`
applies it (batched, idempotent, never touches an approved row); it shipped without a beat entry
(blue-green rule); the daily 04:47 UTC entry landed in meta #366 on 2026-12-15.

**Personal data (ADR-0023, ADR-0048).** Collected: name, email, language, subjects, a video
link, free-text answers, files. Why: to decide whether to take someone on as a teacher. Who
sees it: `is_staff` users only, every read audited. Hooks `curriculum.teacher_applications`
are keyed by `teacher_user`: export is status, dates, subject slugs, the link, answers and file
names (never a staff id, key or URL); erase deletes the application and its files. **Someone
with no account is outside the user-keyed registry**: staff answer a request by hand (Erase
deletes everything; the detail page shows everything held, for an export). See
`docs/runbook/teacher-applications.md`.

Cloudflare becomes a processor of the check's request metadata once the keys are set; the
privacy notice owes a line for it (`ISSUES.md`).

### Kept lessons (ADR-0086)

```mermaid
erDiagram
    KeptLesson ||--o{ KeptLessonResource : carries
    User ||--o{ KeptLesson : keeps
```

- **KeptLesson** (`student`, `teacher`; plain `lesson_id`, `course_id`, `unit_id`; `subject`
  PROTECT; the course, unit and lesson words and positions; `assigned_at`, `completed_at`,
  `kept_at`), unique on `(student, lesson_id)`. **KeptLessonResource** names content's copy by a
  plain `copy_id` (ADR-0074). Not in the admin.
- `freeze_assigned_lessons(teacher_id, student_id, *, ended_at)` runs from the teaching port. It
  locks the teacher's courses (and takes the course-creation lock), turns each of the pair's
  `LessonAssignment` rows into a kept row and deletes it, and asks `content.keep_resources` for
  copies of what is on those lessons, removed resources included.
- The student and parent read live and kept lessons in one list and one shape. Where one course
  or unit holds both, the heading is the live one. Marking done, download and report try the live
  row, then the kept one.
- **Given again** (`assign_lessons`), the kept row is deleted, its done date carries over, and
  copies no other kept lesson names are released.
- The teacher's rosters read live rows only, so a kept lesson shows as not assigned.

## Public API

Everything outside the module goes through `kaleem.curriculum.services`. Callers never touch
the models.

| Service | Does |
| --- | --- |
| `list_active_subjects()` | Every `is_active` subject |
| `get_teacher_subjects(user_id)` | The teacher's slugs, sorted |
| `set_teacher_subjects(user_id, slugs)` | Replaces the whole set; returns what was stored |
| `get_student_subjects(user_id)` | The student's slugs, sorted |
| `set_student_subjects(user_id, slugs)` | Replaces the whole set; returns what was stored |
| `subject_display_name(name)` | The stored subject name in the language of the current request (`pgettext("subject name", name)`). A name with no catalog entry comes back as stored |

Teacher applications (the form's own endpoints and the staff screens call these):

| Service | Does |
| --- | --- |
| `list_active_application_questions()` / `list_application_questions()` | The form's questions in order / every question, active first |
| `create_application_question(...)` / `update_application_question(id, ...)` | Add; edit labels, `required`, retire or restore. 20 active at most |
| `submit_application(...)` | Check, verify the security check, store rows and files. `ApplicationInvalid` carries every field error and any upload code |
| `list_applications(status)` / `get_application(id)` / `application_document_url(id, doc_id)` | Staff reads (the caller records the `StaffRead`) |
| `approve_application(id, *, staff_user_id)` / `reject_application(...)` / `erase_application(id, *, actor_id)` | Staff decisions |
| `purge_expired_applications(*, now=None)` | The retention purge |

`subject_display_name` is how a subject name reaches a client in Arabic. The services that build
course answers (`list_courses`, the course tree and `get_student_curriculum`) return the
translated name, so course reads and writes answer in the request's language. Elsewhere the
stored name is kept (scheduling hands one to the video provider) and the serializers of
curriculum and of scheduling (`SubjectNameField`) translate at the edge. The three seeded names are marked with
`pgettext_lazy` in `services.py` so `makemessages` finds them; a subject an admin adds shows its
stored name until a catalog entry ships (ADR-0058).

Course builder services take the acting teacher's id first and scope every query to it, so
a course nobody owns and a course somebody else owns are the same `NotFoundError`:

| Service | Does |
| --- | --- |
| `create_course(teacher_id, *, title, subject_slug, description="")` | New course; returns the tree |
| `list_courses(teacher_id)` | The teacher's courses, oldest first, with unit and lesson counts |
| `get_course(teacher_id, course_id)` | The tree: units and lessons in position order |
| `update_course(...)` / `delete_course(...)` | Change only the fields given / hard delete |
| `add_unit` / `rename_unit` / `delete_unit` / `reorder_units` | By course id, then unit id |
| `add_lesson` / `update_lesson` / `delete_lesson` / `reorder_lessons` | By unit id, then lesson id |
| `list_course_assignments(teacher_id, course_id)` | The roster: `{students: [{id, name}], assignments: [{lesson, student, completed_at}]}`. `students` is who the teacher teaches now (the teaching port, names from `identity.services.get_users`); `assignments` covers this course's lessons and only those students |
| `assign_lessons(teacher_id, course_id, *, lesson_ids, student_ids)` | Gives every lesson to every student; pairs that exist are skipped. Returns the roster. Tells each student who gained a row (bell and email) and each of their parents (email only) once per call, saying nothing about what was shared (`curriculum/notices.py`; see `notifications.md`, Producers). Withdrawing tells nobody |
| `withdraw_lessons(...)` | Same signature; deletes the pairs, ignores absent ones. Returns the roster |
| `complete_lesson(student_id, lesson_id)` | Marks a lesson the student holds done and returns the date; a lesson already done keeps its first date. `NotFoundError` if the student does not hold it. A single-row update, no course lock |
| `undo_lesson_completion(student_id, lesson_id)` | Marks it not done; `NotFoundError` as above, and a no-op on a lesson not done |
| `get_student_curriculum(student_id)` | `{courses: [{id, title, subject, units: [{id, title, lessons: [{id, title, body, completed_at, resources}]}]}]}`: what the student holds now and what they kept when a teaching ended (ADR-0086), courses oldest first, units and lessons in the teacher's order, in a fixed number of queries, plus one content read per teacher whose lessons carry resources. Takes no actor: the caller has decided the viewer is the student or their parent. The subject name is in the language of the request |

Every builder service above (`create_course` to `reorder_lessons`) except `list_courses` and
`delete_course` returns the whole course tree, so the dashboard replaces its cache in one step.
The assignment and completion services return what their rows say. A course keeps a subject that is retired
later; only changing *to* an unknown or retired subject is refused.

**Ordering and locking.** Every write runs in one transaction and takes
`select_for_update()` on the course row first (a unit or lesson id is resolved to its
course, locked, then re-read, so a concurrent delete surfaces as not-found). Concurrent
edits of one course are therefore serialized rather than interleaved. Creating a course
takes a transaction-scoped Postgres advisory lock per teacher instead, because there is no
row to lock for "the next course" and locking the user row would reach into identity's
table. A reorder must name **exactly** the current set of ids: a missing, extra,
duplicated or foreign id is a `ConflictError` (409, "reload"), never a partial write,
because it means the caller is working from a stale view.

**Assignment writes** run in one transaction that locks the course row first (so they
serialize with edits and deletes), then refuse, writing nothing, unless every lesson id is in
that course (`ConflictError`, 409: the caller's view is stale) and every student id is
taught by the teacher right now (`NotFoundError` "Student", the same 404 for a student the
teacher does not teach and for an id that is no account). Empty lists, more than 100 lessons
or more than 50 students are a `ValidationError`.

A symmetric quartet on purpose: the dashboard hooks mirror these names exactly, so a reader
can move between the two repos without translating.

**`_resolve` runs before the delete inside `_set`.** Validation first is not incidental — the
obvious ordering (delete, then insert what resolves) wipes a user's existing subjects on its
way to rejecting a payload with one bad slug, and passes every other test. Pinned by
`test_a_rejected_payload_leaves_the_previous_set_intact`.

Unknown or inactive slugs raise `platform.exceptions.ValidationError` rather than being
dropped silently: a typo'd slug that vanished would look to the caller like a successful save
of a smaller set (rule #8).

## API surface

All under `/api/v1/curriculum/`, mounted through `config.api_router` (ADR-0029).

| Method | Path | Who |
| --- | --- | --- |
| `GET` | `subjects/` | any authenticated user |
| `GET` `PUT` | `me/teacher-subjects/` | teacher (403 otherwise) |
| `GET` `PUT` | `me/student-subjects/` | student (403 otherwise) |
| `GET` `POST` | `courses/` | teacher (403 otherwise) |
| `GET` `PATCH` `DELETE` | `courses/<id>/` | the owning teacher (404 for anyone else) |
| `POST` | `courses/<id>/units/` | the owning teacher |
| `PUT` | `courses/<id>/unit-order/` | the owning teacher |
| `PATCH` `DELETE` | `units/<id>/` | the owning teacher |
| `POST` | `units/<id>/lessons/` | the owning teacher |
| `PUT` | `units/<id>/lesson-order/` | the owning teacher |
| `PATCH` `DELETE` | `lessons/<id>/` | the owning teacher |
| `GET` `POST` | `courses/<id>/assignments/` | the owning teacher; `POST {lessons, students}` assigns, both answer with the roster |
| `POST` | `courses/<id>/assignments/withdraw/` | the owning teacher; `{lessons, students}`, answers with the roster |
| `PUT` `DELETE` | `lessons/<id>/completion/` | the student acting on their own row: `PUT` answers 200 `{lesson, completed_at}`, `DELETE` 204, both idempotent. Anyone who does not hold the lesson, a parent included, and an unknown id get the same 404 "Lesson not found."; `GET` is 405 |
| `POST` | `lessons/<id>/resources/` | the owning teacher; `{resource: id}`, answers with the course tree |
| `DELETE` | `lessons/<id>/resources/<resource id>/` | the owning teacher; one not on the lesson changes nothing |
| `PUT` | `lessons/<id>/resource-order/` | the owning teacher; `{resources: [id]}`, exactly the current set or 409 |
| `GET` | `students/<user id>/lessons/<lesson id>/resources/<resource id>/download/` | that student, or a linked parent; `{url}`, absolute. Every other case is one 404 "Resource not found." |
| `GET` | `students/<user id>/lessons/` | that student, or a parent linked to them (`identity.services.is_parent_of`); anyone else, and an unknown id, get the same 404 "Student not found." No write verbs |

Lessons in the course tree and in the lessons view carry `resources: [{id, kind, title, url, file: {name, content_type, size} | null}]`. Every mutation of a course, unit, lesson or a lesson's resources, except a course delete
(204), answers with the whole course tree; order is
the array order and positions are not exposed. "Teacher" means a teacher *profile*, so an
account that is also a student can build. A course that is not yours and one that does not
exist return the same 404.

**Two role-explicit paths rather than one `/me/subjects/`.** A person may hold both profiles,
so a single endpoint would have to guess which set the caller meant, or reject the ambiguity
with a 400 that has no correct follow-up. Two paths make the dual-role case ordinary.

There is no shared base class behind the two views. An earlier draft had one; its entire
content was stubs that existed to be overridden, and covering them meant a test reaching into
private members. Two explicit views duplicate three lines per verb and name the table they
touch.

## Personal-data registry and e2e seed

`curriculum.kept_lessons` (ADR-0086) exports, for a student, the kept lessons as the assignment
export names them with the day kept, and for a teacher the copies of their material, text
included, never who keeps them; erasing either side deletes the rows.

Besides the kept lessons' hooks and the teacher applications' (above),
`kaleem/curriculum/personal_data.py` registers three hook sets from `CurriculumConfig.ready()`
(ADR-0048), each with an export and an erase hook: `curriculum.courses`,
`curriculum.lesson_assignments` and `curriculum.subjects`. The courses export is the teacher's
course trees in the order they built them, with ISO dates and each lesson's resource ids in
order; its erase deletes the teacher's
courses, and keeps its cascade on purpose: erasing a teacher removes their students' lessons too
(decided with cur-lesson-assignment). The assignments export is a student's lessons as course,
unit and lesson titles with the date assigned and the date done, or null (the lesson text is
the teacher's, so it is not in it); its erase deletes the student's rows. The subjects erase (lb-gdpr-erasure) deletes the
person's `TeacherSubject` and `StudentSubjectInterest` rows and leaves the `Subject` catalogue
alone, so curriculum is no longer in the coverage guard's `PENDING_ERASE`.

`seed_e2e_curriculum` (listed in `config/e2e_seeds.txt` after `seed_e2e_matching`) deletes
`e2e.teacher@kaleem.test`'s courses and rebuilds "E2E Course" through the services: Unit 1
with Lesson A, B and C, and an empty Unit 2. It also empties that teacher's resource library
through `content.services` (the lesson-resource e2e spec fills it through the UI), and leaves
every other teacher's resources alone. It adds no `TeacherSubject` row, so matching
state is unaffected, and it refuses `DEBUG=False`. Deleting the courses cascades to any
assignment, so a re-run leaves `e2e.booked` holding no lessons, which is what the assignment
e2e flows start from.

## Boundaries

`curriculum` depends on `identity`, `content` and `notifications`, each only through its
`services` module (plus the `AUTH_USER_MODEL` string for identity). Four import-linter
contracts hold it there:

- `curriculum imports no business modules except identity and content` — the name predates
  the `notifications` edge, which the contract does not forbid
- `curriculum does not reach past identity's public API` — `allow_indirect_imports`, so the
  legitimate `curriculum.services → identity.services → identity.models` chain stays legal
  while a direct model import fails.
- `curriculum does not reach past content's public API` — the same shape for
  `kaleem.content.models`.
- `curriculum does not reach past notifications' public API` — the same shape for
  `kaleem.notifications.models`. The edge is ADR-0059's: curriculum is a producer, registering
  its two kinds and calling `notify()` from `assign_lessons` (`curriculum/notices.py`).

The `content` edge is allowed by ADR-0049. Teacher applications use it for their files, and
cur-lesson-resources reads resources through it (`get_resources`, `resource_download_url`;
the e2e seed also calls `list_resources` and `delete_resource`). Scheduling's contract
ignores that one import (`curriculum → content.services`) so the transitive rule does not
turn it red; the `unmatched_ignore_imports_alerting = "warn"` that waited for the edge is
gone, so a future change that removes the edge turns the contract red instead of silently
passing.

**`curriculum` never imports `scheduling`** (`scheduling → curriculum` exists, ADR-0033, and
the reverse would be a cycle). "Does this teacher teach this student?" is answered by the
platform port `kaleem.platform.teaching` (`teaches`, `student_ids_taught_by`), which
scheduling fills from its `ready()`. Both raise `ImproperlyConfigured` when nothing is
registered rather than answering False. Lesson assignment is its first consumer
(`student_ids_taught_by`, once per call). curriculum's own tests register a fake provider;
`tests/test_curriculum_assignment_wiring.py` drives the real one over HTTP, because a
curriculum test may not import scheduling.

The identity mirror was written **before** any code and verified by breaking it. That is the
lesson from `scheduling`, which shipped without the mirror and where a direct
`from kaleem.identity.models import User` passed CI until 2026-09-04.

Note the arrow's direction is load-bearing in the other direction too: **`identity` may not
import `curriculum` at all.** This is why `seed_e2e`, which lives in `identity`, cannot reset
a teacher's subjects — the e2e specs converge their own fixture instead.

## Dashboard text

The course builder's and the lessons view's English and Arabic copy is a feature catalogue
(`dashboard/src/locales/{en,ar}/curriculum.json`, namespace `curriculum`), not part of the
global `common.json`. The `/curriculum` layout route's `loader` registers it before either
child route renders, so it stays out of the entry chunk and the initial-JS budget. The
pattern and its guards are in `docs/developer-guide/i18n.md`.

The student's lessons page carries the **Done** toggle beside each lesson (one stable name,
"Done: <title>", with the state in `aria-pressed`) and "N of M lessons done" per course; a parent
sees a plain "Done" and no toggle. The teacher's course builder gets a **Student progress**
section below the units: each current student with their count, opening to their lessons in this
course marked "Done on <date>" or "Not done yet". It reads the roster the assign dialog already
fetches, so it adds no endpoint.

Each lesson row in the builder has a **Resources** button ("Resources for <lesson>", with the
count when some are attached) opening `LessonResourcesDialog`: the resources on the lesson in
order, each with move up, move down (buttons only, SC 2.5.7) and Remove, then "Add from your
library" with the teacher's other resources. Every change saves at once and announces
"Resources updated"; Add stops at 20 with the reason attached to the control. The library
comes from the resources feature's own `useResources`. A student or parent opening a lesson
sees "Resources" under its text, a Download button for a file and an Open link
(`rel="noopener noreferrer"`, `http`/`https` only) for a link, and nothing that changes
anything. The library's delete confirmation says the resource is also taken off anything it is
attached to (worded without the noun "lesson", which the terminology guard keeps out of the
`resources` catalogue).

## Phase C exit

The exit was walked in ADR-0089 and **the phase stays open**. The criteria that `content` and
`curriculum` answer for (`docs/superpowers/specs/2026-12-22-cur-phase-exit-walk-design.md`):

| Criterion | Verdict (ADR-0089) | Proof |
| --- | --- | --- |
| A teacher builds a 3-unit course with 10 lessons referencing uploaded resources | **Not met in one part: a file upload on staging** | `dashboard/e2e/phase-exit-curriculum.spec.ts`, through the screens: a PDF uploaded on `/resources`, 3 units and 10 lessons created and the PDF attached to each, all still there after a reload. The upload is proven in CI only |
| Assigning a lesson notifies the student | Met | The same flow: one lesson assigned in the dialog, exactly one new notice in the student's bell, which leads to that lesson, its PDF and none of the other nine. The parent's email is `assignment-notices.spec.ts`'s |
| New modules have architecture docs, green coverage (the roadmap says 100%; ADR-0026 replaced that with ratchet floors) and e2e, and pass import-linter | Met as redefined | This page and `content.md`; the coverage floors and e2e jobs that block a merge (CLAUDE.md D3 table); the contracts in the backend's `pyproject.toml` |

**Staging walk:** passed on 2026-12-22, with a link as the resource: a course of 3 units and 10
lessons kept its order after a reload, one assignment gave the student exactly one notice, and the
parent saw the lesson with nothing to edit. Not walked: a file upload (no bucket on staging) and
the emails. The steps are in `docs/superpowers/plans/2026-12-22-cur-phase-exit-walk.md`.

The 24-hour session reminder is judged in ADR-0089, and trial sessions were cut (ADR-0046).

| Owed | Holds the phase open | When |
| --- | --- | --- |
| Uploading a PDF, attaching it and downloading it on staging | Yes | Uploads bucket credentials (final setup step) |
| `hg-visual-review` | Yes | The owner's visual review |
| `hg-phone-pass` | No | The owner's phone session |
| `hg-arabic-review` | No (it holds spec closure) | The owner's Arabic review |
| The assignment email in a real inbox | No | Mail credentials, with `hg-mail-client-render` |

## Deliberately not here

- **Matching.** No `TeacherAssignment`, no ranking. Phase C1.
- **Booking, sessions, quota, video.** Phases C2 and C3.
- A teacher or parent marking a lesson done, a history of marks, and notifying the teacher.
  Points and badges for a completed lesson are engagement's (`eng-more-sources`).
- **Resources on a unit or a course, uploading from the builder**, a "used in" view in the
  library, refusing to delete an attached resource, and telling students of a new attachment,
  which `cur-assignment-notifications` left out. Sharing a resource with one student, and staff
  takedown, are `content`'s (`content.md`).
- Moving a lesson to another unit, assigning
  a whole course in one action, due dates, assigning to a group, and sharing, duplicating or
  publishing a course. Later units build on
  these tables.
- **Subject proficiency or level** (beginner vs advanced Arabic). A matching refinement; C1
  adds it if the ranking needs it.

## Personal-data export

`curriculum.subjects` (`personal_data.py`, registered from `CurriculumConfig.ready()`)
exports the subjects a person teaches and the subjects they want to study, as
`{subject (slug), since}`. `Subject` itself is a `NOT_PERSONAL` catalogue row.
