---
name: cur-resource-assignment
phase: v1 (wave 4, content stream)
modules: [content, dashboard (resources, shell)]
status: approved
created: 2026-12-14
closed: null
---

## Goal

A teacher shares resources from their library with the students they teach, and can take
them back. A student sees the resources they hold under **Resources** and opens or downloads
them; a parent sees their children's, read-only. This unit adds `ResourceAssignment` to
`content`, the assign, withdraw and student-list API, and the student and parent view.
Notifications are `cur-assignment-notifications`, retention sweeps are
`cur-content-retention`, and attaching resources to lessons is `cur-lesson-resources`.

What exists (backend `origin/main` 7790060, dashboard `origin/main`):

- `Resource` and `ResourceCategory` (`content/0002`, latest migration `content/0004`), the
  owner-scoped resource services and `/api/v1/content/resources/…`, and the teacher's
  `/resources` page (`cur-resources-library`).
- The teaching-link port `kaleem.platform.teaching` (`teaches`, `student_ids_taught_by`),
  which scheduling answers from its read API (ADR-0049, `cur-module-edges-adr`).
  `identity.services.is_parent_of` and `get_users`.
- The same shape for lessons in `curriculum` (`cur-lesson-assignment`): a roster dialog,
  `students/<id>/lessons/`, a "Lessons for" picker. This unit copies its rules on purpose,
  so students and parents meet one behaviour for both.

**Decision basis.** `dec-cur-ownership` option 1 (resources private to the teacher;
**students keep access after a teacher change**). `dec-cur-parent-visibility` option 1
(read-only, owner 2026-10-25). `dec-cur-file-policy`, `dec-cur-retention` (unchanged by this
unit). `dec-spec-approval`: this spec needs the owner, because it is new user-facing
behaviour and the rows are children's data for a child student. The choices it asks the
owner to confirm are under Open questions.

## User flow

**Teacher**, on `/resources`:

1. Every row gains **Assign** ("Assign Tajweed worksheet"). It opens a dialog listing the
   students the teacher teaches now, by name, as checkboxes. A student who holds the
   resource is checked.
2. **Save** assigns the resource to each newly checked student and withdraws it from each
   newly unchecked one; the others are not touched. The dialog closes and announces
   "Assignments saved".
3. No students yet: the dialog says "You have no students yet." and offers nothing to save.
4. Deleting a resource also takes it from every student who holds it. The delete
   confirmation gains "Students it is assigned to lose it too."
5. Editing a resource's title, description, category or link changes what students see.
   There is no snapshot.

**Student**, on `/resources`: "Your resources", newest assignment first. Each row shows the
title, kind (file type and size, or the link's host), category, the teacher's name, the
date assigned and the description. A file has **Download** (a signed URL); a link has
**Open** (new tab, `rel="noopener noreferrer"`). Nothing can be changed. Empty: "No
resources yet. Your teacher shares them here."

**Parent**, on `/resources` (the nav item now shows to parents and students): the same view
for a child, with a "Resources for" picker listing each linked child, and "Me" when the
parent is also a student. The picker is hidden with one choice. Downloads work; nothing can
be changed. No children and no student profile: "Link a child to see their resources",
linking to `/family`.

A teacher who is also a student or parent sees their library first, then the assigned view
under it (as `/curriculum` does). In that stacked case the student's own heading reads "Shared with you" (an `h2`), because
the library's list heading already says "Your resources".

**After a teacher change** (the teaching link ends): the student keeps every resource they
hold and can still download it. The former teacher no longer lists that student and can
neither assign to nor withdraw from them. The teacher can still edit or delete the
resource, which changes or removes what the student sees.

**Errors:**

- Not the resource's owner, or no such resource: 404, as today.
- A student the teacher does not teach now, or no such account: 404 "Student not found.",
  the same either way. Nothing is written.
- An empty list, or more than 50 students in one request: 400 on `students`.
- The student list or a student download for someone who is neither you nor your child:
  404 "Student not found.". A resource the student does not hold, or a link's download:
  404 "Resource not found.".
- Download with storage not configured: 503 `storage_not_configured`, as for the teacher.

## Data model delta

Migration `content/0005_resourceassignment` (the conductor renumbers at freshness).

```mermaid
erDiagram
    Resource ||--o{ ResourceAssignment : "is assigned as"
    User ||--o{ ResourceAssignment : holds
```

- **ResourceAssignment**: `resource` → `Resource` (CASCADE, `related_name="assignments"`),
  `student` → `AUTH_USER_MODEL` (by string, CASCADE, `related_name="+"`), `created_at`.
  `UniqueConstraint(resource, student)`; index `(student, -created_at)` for the student
  list.
- The assigner is always the resource's owner, so there is no `assigned_by`. Withdrawal is a
  hard delete; assigning again later makes a new row. Many rows over time, never a
  OneToOne (rule 7). No logic on the model (rule 4).

**ADR-0023:**

- **What:** which resources a student holds and since when, linked to the student's user
  id. For a child account this is children's data. The resource itself stays the teacher's
  data (`cur-resources-library`).
- **Why:** it is the material the student studies.
- **How long:** until the teacher withdraws it, deletes the resource, or erases their
  account, or the student's account is erased.
- **Who sees it:** the student; their linked parents, read-only; the owning teacher, only
  while they teach that student. Not in the Django admin.

Registry (ADR-0048): a new `content.resource_assignments` pair at erase order **700**
(before `content.resources` at 800). Export gives a student their rows as resource title,
kind and date assigned, in id order; no URL, no file key. Erase deletes the student's rows.
A teacher's erase is unchanged: `content.resources` deletes their resources, and the
CASCADE removes their students' rows with them (the rule approved for lessons).

**Expand/contract:** one new table and new routes. The old colour never reads the table,
and the previous dashboard bundle calls none of the routes. No column changes.

## API delta

All under `/api/v1/content/` (ADR-0029), session auth and CSRF. Errors carry `error_code`
(ADR-0058).

| Method | Path | Body | Result |
| --- | --- | --- | --- |
| GET | `resources/<id>/assignments/` | | roster |
| POST | `resources/<id>/assignments/` | `{students: [id]}` | roster |
| POST | `resources/<id>/assignments/withdraw/` | `{students: [id]}` | roster |
| GET | `students/<user id>/resources/` | | `[AssignedResource]` |
| GET | `students/<user id>/resources/<id>/download/` | | `{url}` |

- Roster: `{students: [{id, name}], assigned: [student id]}`. `students` is the teacher's
  current students (`teaching.student_ids_taught_by`, names from
  `identity.services.get_users`, sorted by name); `assigned` is the subset holding this
  resource. The three routes need a teacher profile (403) and ownership (404).
- Assign creates the missing pairs (`bulk_create(ignore_conflicts=True)`); withdraw deletes
  the named pairs and ignores absent ones. Both lock the resource row first
  (`select_for_update`), so they serialize with an edit or delete of it, then check every
  student against the port, writing nothing on a refusal.
- `AssignedResource`: `{id, kind, title, description, category: {slug, name} | null,
  url: string | null, file: {name, content_type, size} | null, teacher: {name},
  assigned_at}`, newest assignment first. No teaching-link check (option 1's "students keep
  access").
- Both student routes: the caller is the student or `is_parent_of` them, else 404. Download
  wraps `content.services.download_url` (300 s, `attachment`) in
  `request.build_absolute_uri`, as the teacher's download does.

New services, by id: `list_resource_assignments(teacher_id, resource_id)`,
`assign_resource(teacher_id, resource_id, *, student_ids)`,
`withdraw_resource(...)` (same signature), `list_student_resources(student_id)` and
`student_resource_download_url(student_id, resource_id)`. The last two take no actor: the
view authorizes, as `get_student_curriculum` does.

## Frontend

- `/resources` (`ResourcesPage`) becomes role-aware: a teacher sees `ResourceList` as today;
  a student or parent sees `AssignedResourcesSection`; both, stacked, for an account that is
  both (the section then takes an `h2`). Anyone else sees "Resources are for teachers,
  students and parents."
- Nav: Resources changes `requires: "teacher"` to `requiresAny: ["teacher", "student",
  "parent"]`.
- New in `src/features/resources/components/`: `AssignResourceDialog` (`Dialog`,
  `Checkbox`, `SubmitButton`; sends exactly the diff as one assign and one withdraw call),
  `AssignedResourcesSection`, `AssignedResourceList`, `AssignedResourceRow` and
  `ResourcesForPicker` (the curriculum picker's shape; a shared picker is an `ISSUES.md`
  line, not this unit, per D10). `ResourceRow` gains Assign; `DeleteResourceDialog` gains
  the sentence above.
- API through `resourcesApi`; hooks in `queries.ts`: `useResourceAssignments(id)`,
  `useAssignResource`, `useWithdrawResource`, `useStudentResources(studentId)` and a
  download call. A 404 on save refetches the roster.
- States: loading, empty, error with retry, success, for the dialog and the list.
- Copy in the lazy `resources` namespace (`src/locales/{en,ar}/resources.json`). The
  heading description changes from "only you can see" to "Keep your teaching material here
  and share it with your students." All copy goes to `hg-arabic-review`.
- Tokens-only styles, logical properties, both themes, Arabic RTL, 320 px reflow, 24×24
  minimum targets (44 px where the primitives give it), WCAG 2.2 AA: each row action's
  accessible name includes the resource title; the dialog restores focus.

## Module boundaries

Owner: `content`. It calls `kaleem.platform.teaching` (allowed; ADR-0049 names this unit as
a consumer), `identity.services.get_users`, `get_teacher_profile`, `is_parent_of` and
`get_user_by_email` (seed), and `kaleem.platform`. **No import-linter contract changes**,
no new edge, no ADR (`needs_adr: none`). `content` still imports neither `scheduling` nor
`curriculum`. No events, no Celery task, no beat slot.

`kaleem/content/services.py` is a shared file: the unit appends one section after the
resource section and edits only `delete_resource`'s docstring above it.

Docs: `docs/architecture/content.md` gains the model, the five services, the routes and the
visibility rule.

## Out of scope

- Notifications on assign (`cur-assignment-notifications`, `dec-cur-notify-recipients`).
- Assigning several resources at once, due dates, groups, completion or "seen" marks.
- Resources inside lessons (`cur-lesson-resources`), moderation and takedown
  (`cur-content-moderation`), retention purges (`cur-content-retention`).
- Keeping a resource after the teacher deletes it or erases their account.
- A staff view. Pagination (a student's list is bounded by their teachers' 500-resource
  limits).
- A real-phone pass (`hg-phone-pass`, deferred) and the Arabic review (`hg-arabic-review`,
  deferred to the final pass). Both are owed, neither blocks the build.

## Test plan

**Backend** (pytest, written first; the port gets a fake provider per test, saved and
restored):

- Model: the pair is unique; deleting the resource or the student removes the row.
- Services: assign creates the pairs and is idempotent; withdraw removes only the named
  pairs and ignores absent ones; an untaught or unknown student is `NotFoundError` with
  nothing written (assign and withdraw); another teacher's resource is `NotFoundError` on
  all three teacher services; the roster lists only current students, sorted, and only
  their pairs; after the link ends the student still lists and downloads the resource while
  the teacher can no longer list, assign or withdraw them; the student list orders newest
  first, carries the teacher's name and takes a constant number of queries; deleting the
  resource empties the student's list.
- API: 403 without a teacher profile on the three roster routes; CSRF enforced on both POSTs;
  400 on an empty list and on 51 students; 404 bodies equal for an untaught and a missing
  student; student routes 200 for self and a linked parent, 404 with equal bodies for an
  unrelated user and an unknown id; a resource not held and a link's download are 404;
  download returns an absolute URL; exact response keys.
- Registry: `assert_hooks_honour_contract("content.resource_assignments", …)`; erasing one
  student leaves another's rows; erasing the teacher removes their students' rows in one
  `erase_user` run with no `ProtectedError`.
- Seed: `seed_e2e_resource_assignment` refuses `DEBUG=False`, is idempotent, and touches
  only `e2e.teacher`'s resources.
- Arabic catalog entries for every new message.
- Mutation checks: revert each and see red: the teaching check on assign and on withdraw,
  the parent check on both student routes, the ownership filter on the roster, the
  "held by this student" filter on download.

**Dashboard** (vitest): the dialog's checked state and exact diff; the no-students state;
404 refetches; the student list's states, order and both row actions; the picker hides with
one option; a parent sees no control that writes; nav shows Resources to student and
parent; the page for each profile mix; RTL render and the jsdom axe pass.

**e2e** (`e2e/resource-assignment.spec.ts`, serial, budget 40 s, accounts `teacher`,
`booked`, `guardian`; `seed_e2e_resource_assignment` empties `e2e.teacher`'s library):

1. **Assign.** The teacher uploads `e2e/files/worksheet.pdf` and assigns it to E2E Booked
   Student; after a reload the dialog shows the student checked.
2. **Student sees and downloads.** As `booked`, after a reload, "Your resources" lists the
   worksheet; its download URL serves the same bytes (`page.request`).
3. **Parent read-only.** As `guardian`, the same row shows, the download works, and the page
   has no Assign, Edit or Delete control.
4. **Withdraw.** The teacher unticks the student; as `booked`, after a reload, the empty
   state shows.

The untaught-student refusal is a backend API test (above), as the programme entry says.
`e2e/routes/content.ts` adds `/resources` as `booked` and as `guardian` to the Arabic and
reflow sweeps. `shell.spec.ts` changes its parent assertion: Resources is now visible to a
parent. At ship the CLAUDE.md D3 table gains a `content — resource assignment` row.

**What e2e does not prove:** the real bucket's `attachment` disposition (CI uses the
filesystem), a teacher change (backend test over the port), and any browser but Chromium.

## Open questions

**Approved 2026-12-14: all six as recommended.** For the owner (`dec-spec-approval`). Each has a recommendation; the unit builds the
recommendation unless told otherwise.

1. **Where students and parents see resources:** on the existing `/resources` page, with
   the nav item shown to all three roles (recommended), rather than a new route.
2. **Parents can download** their child's files, not only see the list (recommended:
   yes; reading is what read-only allows).
3. **Same lifecycle as lessons:** a teacher's delete or account erasure takes the resource
   from students; a teacher change does not (recommended, as approved for lessons on
   2026-10-25).
4. **Students and parents see the teacher's name** on each resource (recommended: yes; it
   matters once a student has had two teachers).
5. **One resource to many students per action;** no multi-resource assign, no due dates
   (recommended for v1).
6. **Edits show through:** a student sees the resource as the teacher last edited it, with
   no snapshot (recommended).
