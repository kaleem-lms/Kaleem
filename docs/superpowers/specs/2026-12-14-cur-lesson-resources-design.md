---
name: cur-lesson-resources
phase: v1 (wave 4, curriculum stream)
modules: [curriculum, content (one new read), dashboard (curriculum)]
status: approved
created: 2026-12-14
closed: null
---

## Goal

A teacher attaches resources from their library (`cur-resources-library`) to a lesson in the
course builder, detaches them and puts them in order. A student who holds the lesson sees
them under it and can download a file or open a link. A parent sees the same for their
child, read-only. This is the roadmap's `curriculum → content` arrow (ADR-0049).

What exists (backend `origin/main` 7790060, dashboard `origin/main` 62f1dff):

- `Course` / `Unit` / `Lesson` with the builder at `/curriculum/$courseId`. Every builder
  mutation returns the whole course tree (`services._tree`). `LessonAssignment` (with
  `completed_at`), `get_student_curriculum` and the lessons view on `/curriculum` for
  students and parents.
- `content.Resource` (a file or a link, private to its owner), owner-scoped services
  (`list_resources`, `resource_download_url(owner_id, resource_id)`, `delete_resource`), the
  `/resources` page and `resourcesApi` in `src/features/resources/`.
- `curriculum` already calls `content.services` (teacher applications). The ADR-0049 mirror
  contract keeps it off `content.models`. Scheduling's contract still has
  `unmatched_ignore_imports_alerting = "warn"` on that edge, with a comment telling this
  unit to flip it back.

**Decision basis.** `dec-cur-ownership` (resolved 2026-10-18, option 1: private to the
teacher, students keep access after a teacher change). `dec-cur-parent-visibility` (option
1, read-only). `dec-cur-file-policy` and `dec-cur-retention` apply unchanged through
`content`. `dec-spec-approval`: this spec needs the owner, because it is new user-facing
behaviour and because it shows a teacher's files to students, who can be children.

## User flow

**Teacher**, in the builder:

1. Each lesson row has **Resources** ("Resources for Lesson A", showing the count when
   there are any). It opens a dialog with two lists:
   - **On this lesson**, in order. Each item has move up and move down (the builder's
     `MoveButtons`, no drag: SC 2.5.7) and **Remove**.
   - **Add from your library**: the teacher's resources not yet on the lesson, newest
     first, each with **Add**. Adding puts it last.
   - An empty library says "Your library is empty." and links to `/resources`.
   - The dialog says "Students who hold this lesson can open these."
2. Every change saves at once and announces "Resources updated".
3. At most **20** resources per lesson. Add is then disabled and the dialog says why.

**Student**, on `/curriculum`, opening a lesson they hold: a **Resources** list under the
text, in the teacher's order. A file shows its name, type and size with **Download**. A link
shows its title and host and opens in a new tab (`rel="noopener noreferrer"`). No resources:
nothing is shown.

**Parent**: the same list for the selected child. Download and open work. No control
changes anything.

**Deletion rules (defined here, as the programme asks):**

- **The teacher deletes a resource** from their library: it disappears from every lesson at
  once. Nothing asks first and nothing is kept. `content` cannot see curriculum's links
  (ADR-0049), so a link whose resource no longer resolves is dropped from every read and
  pruned on the lesson's next resource write. The library's Delete confirmation gains "It
  is also taken off anything it is attached to." (the terminology guard keeps the noun
  "lesson" out of the `resources` catalogue, so the sentence does not name it)
- **The teacher deletes a lesson, unit or course**: its links go with it (cascade). The
  resources stay in the library.
- **The lesson is withdrawn from a student**: the student loses its resources with it.
- **Teacher change**: the student keeps the lesson (option 1) and so its resources, for as
  long as the teacher keeps both.
- **Teacher account erased**: courses and resources both go (their own erase hooks).

**Errors:**

- Not the course's owner, or no such lesson: 404, as the builder does today.
- A resource that is not the teacher's, or does not exist: 404 "Resource not found.", the
  same either way.
- Adding one already on the lesson: no change, 200.
- The 21st: 400 on `resource`, "A lesson can have at most 20 resources."
- A reorder whose ids are not exactly the lesson's current set: 409 "The resources changed.
  Reload and try again." Nothing is written; the dialog refetches.
- Student download: a viewer who is neither the student nor their parent, a lesson the
  student does not hold, a resource not on that lesson, a deleted resource or a link: 404,
  all with the same body.

## Data model delta

Migration `curriculum/0008_lessonresource` (the conductor renumbers at freshness).

```mermaid
erDiagram
    Lesson ||--o{ LessonResource : "lists"
    LessonResource }o..|| Resource : "resource_id (no FK, content's table)"
```

- **LessonResource**: `lesson` → `Lesson` (CASCADE, `related_name="resource_links"`),
  `resource_id` (`BigIntegerField`, a plain id as `ApplicationDocument.upload_id` and
  ADR-0074 do: curriculum never touches content's tables), `position` (0-based, dense),
  `created_at`. `UniqueConstraint(lesson, resource_id)` and a DEFERRED
  `UniqueConstraint(lesson, position)`, the builder's reorder pattern.
- No logic on the model (rule 4). Many rows over time (rule 7).

**ADR-0023:**

- **What:** which of a teacher's resources are on which of their lessons, linked to the
  teacher through the course. Through the link, a resource's title, URL, file name and
  file become visible to the students who hold the lesson and to their parents. A file can
  contain anything the teacher put in it, so this can be **children's data** shown to other
  students.
- **Why:** it is how a teacher gives material with a lesson.
- **How long:** until the teacher detaches it, deletes the resource, lesson, unit or course,
  or the teacher's account is erased.
- **Who sees it:** the owning teacher; a student while they hold the lesson; that student's
  parents, read-only. Not in the Django admin. Staff have no view.

Registry (ADR-0048): no new hook pair. `curriculum.courses` covers the table:
`COURSES_MODELS` gains `curriculum.LessonResource`, the teacher's export lists each lesson's
resource ids in order (the resources themselves are in `content.resources`), and erasure is
the existing course cascade. A student's export is unchanged: the links are the teacher's.

**Expand/contract:** one new table, new routes, and a new `resources` key on lessons in two
existing responses. The previous dashboard bundle reads those responses through plain
TypeScript types with no schema parse, so the extra key is ignored. The old colour never
reads the table. No column changes.

## API delta

All under `/api/v1/curriculum/` (ADR-0029), session auth and CSRF.

| Method | Path | Body | Result |
| --- | --- | --- | --- |
| POST | `lessons/<id>/resources/` | `{resource: id}` | course tree |
| DELETE | `lessons/<id>/resources/<resource id>/` | | course tree |
| PUT | `lessons/<id>/resource-order/` | `{resources: [id]}` | course tree |
| GET | `students/<user id>/lessons/<lesson id>/resources/<resource id>/download/` | | `{url}` |

- Lessons in the course tree and in the lessons view gain `resources: [{id, kind, title,
  url: string | null, file: {name, content_type, size} | null}]`, in position order. `id`
  is the resource's id.
- The three writes need a teacher profile (403 otherwise), lock the course row first (the
  builder's rule), prune the lesson's unresolved links, then act. Detaching one that is not
  on the lesson is a no-op.
- Download: the view authorizes (self, or `is_parent_of`), then the service checks that the
  student holds the lesson and that the link exists, and returns
  `content.services.resource_download_url(course.owner_id, resource_id)`, wrapped in
  `request.build_absolute_uri` as content's own download is. A teacher downloads from their
  library's endpoint, unchanged.

New curriculum services: `attach_lesson_resource(teacher_id, lesson_id, resource_id)`,
`detach_lesson_resource(...)` (same signature), `reorder_lesson_resources(teacher_id,
lesson_id, resource_ids)` and `lesson_resource_download_url(student_id, lesson_id,
resource_id)`. `_tree` and `get_student_curriculum` fill `resources`.

New content read: `content.services.get_resources(owner_id, resource_ids) -> dict[int,
ResourceInfo]`, owner-scoped like every resource query, absent ids omitted, one query. The
student view groups by the course's owner, so it costs one content query per distinct
teacher, not per lesson.

## Frontend

- `LessonRow` gains a **Resources** trigger opening the new `LessonResourcesDialog`
  (`src/features/curriculum/components/`), built from `Dialog`, `MoveButtons` and `Button`.
  The library list comes from `resourcesApi.list` (`src/features/resources/api.ts`) through
  a query hook; states: loading, empty library, error with retry.
- Hooks in `queries.ts`: `useAttachLessonResource`, `useDetachLessonResource`,
  `useReorderLessonResources`. Each writes the returned tree into the course query, as the
  other builder mutations do. A 404 or 409 refetches the course.
- `StudentLessons`' `LessonItem` renders a `LessonResourceList` beside the body. Download
  calls the new endpoint and navigates to the returned URL, as `ResourceRow` does.
- The library's `DeleteResourceDialog` body gains the "taken off anything it is
  attached to" sentence.
- `schemas.ts`: a `LessonResource` type; `Lesson` gains `resources`.
- Copy: new keys in `src/locales/{en,ar}/curriculum.json` and one in `resources.json`.
  Arabic goes to `hg-arabic-review` (deferred, owed).
- Tokens-only styles, logical properties, both themes, Arabic RTL, 320 px reflow, 24 px
  minimum targets, WCAG 2.2 AA. Each item's accessible names include the resource title
  ("Move Worksheet up", "Remove Worksheet from Lesson A", "Download Worksheet").
- Lazy as today: the dialog sits in the already split curriculum route, so the initial
  bundle does not grow.

## Module boundaries

Owner: `curriculum`. It calls `content.services` (`get_resources`,
`resource_download_url`, and in the e2e seed `list_resources` and `delete_resource`),
`identity.services` (`get_teacher_profile`, `is_parent_of`) and `kaleem.platform`. All
allowed by ADR-0049. `content` gains one public read and still imports nothing from
curriculum. No events: the read-side prune makes a delete event unnecessary (an outbox
event, ADR-0063, was considered and rejected: it would add a producer and an async path to
clear rows that are already invisible).

`pyproject.toml`: scheduling's contract drops `unmatched_ignore_imports_alerting = "warn"`
and the comment that asks for it, because the edge now exists. No contract widens.

Docs: `docs/architecture/curriculum.md` (the model, the services, the endpoints, the deletion
rules) and `docs/architecture/content.md` (`get_resources`, and that a resource can now be
seen by the students of a lesson it is on).

## Out of scope

- Attaching to a unit or course, uploading straight from the builder, and per-student
  resources (`cur-resource-assignment`).
- Copying a resource so it survives its deletion, a "used in" view in the library, or
  refusing to delete an attached resource.
- Notifying students of a new attachment (`cur-assignment-notifications`).
- Takedown and hidden resources (`cur-content-moderation` decides whether `get_resources`
  omits them).
- A real-phone pass (`hg-phone-pass`, deferred).

## Test plan

Backend (pytest, written first):

- Model: both unique constraints; deleting a lesson, unit or course removes its links.
- Services: attach appends at the end and is idempotent; detach removes one and renumbers;
  reorder with the exact set rewrites positions, anything else is `ConflictError` with
  nothing written; another teacher's resource or an unknown id is `NotFoundError`; another
  teacher's lesson is `NotFoundError`; the 21st is `ValidationError` on `resource`; a deleted
  resource vanishes from `_tree` and from `get_student_curriculum`, and the next write
  prunes its row; the student view's query count is constant in lessons and resources.
- Download: allowed for the student and a parent; 404 with one body for a stranger, a lesson
  not held, a resource not on the lesson, a deleted resource and a link; the URL is
  absolute.
- `get_resources`: owner-scoped, absent ids omitted, one query.
- API: 403 without a teacher profile; CSRF on all three writes; exact response keys.
- Registry: `curriculum.courses` still honours the contract and lists the new model; export
  carries the ids in order.
- Seed: `seed_e2e_curriculum` removes `e2e.teacher`'s resources and leaves another teacher's.
- Mutation checks: revert the owner scope, the hold check, the link check, the prune and the
  limit, and see each test go red.

Dashboard (vitest): the dialog's lists, add, remove and move send the right calls; the limit
disables Add; empty-library and error states; 409 refetches; the student list renders a
file and a link, download navigates to the returned URL; a parent sees no write control;
jsdom axe and RTL renders.

e2e (`e2e/curriculum-resources.spec.ts`, serial, budget 45 s, accounts `teacher`, `booked`,
`guardian`; it sorts after `curriculum-completion.spec.ts`, so `booked` starts holding
nothing, and before `curriculum.spec.ts`, so it must leave the course as seeded):

1. **An attachment persists.** As `teacher`, upload `e2e/files/worksheet.pdf` on
   `/resources`, attach it to Lesson B in the builder, reload: it is listed on Lesson B.
   Assign Lesson B to E2E Booked Student.
2. **It downloads.** As `booked`, reload `/curriculum`, open Lesson B: the resource is
   listed. The download endpoint's URL serves the same bytes (`page.request`). As
   `guardian`, the resource is listed with Download, and the page has no Add, Remove or
   move control.
3. **Deletion removes it.** As `teacher`, delete the resource on `/resources`. As `booked`,
   after a reload, Lesson B shows no resources. The teacher withdraws Lesson B.

Not covered by e2e: the real bucket's `attachment` disposition (CI uses the filesystem), the
reorder (vitest and backend), Arabic layout, and any browser but Chromium. The CLAUDE.md D3
table gains a `curriculum — lesson resources` row at ship.

**Owed:** `hg-arabic-review` for the new copy, and `hg-phone-pass`. Both deferred by the
owner's standing decision; neither blocks the build.

## Open questions

Approved by the owner on 2026-12-14, all four as recommended (`dec-spec-approval`):

1. **Students and parents see attached resources**, including the file, while the student
   holds the lesson. Recommended: yes (the point of the unit).
2. **Deleting a resource removes it from lessons at once**, with no warning beyond the
   confirmation sentence and no "in use" refusal. Recommended: yes.
3. **Parents can download**, not only see. Recommended: yes, read-only already covers
   reading.
4. **At most 20 resources per lesson.** Recommended: 20.
