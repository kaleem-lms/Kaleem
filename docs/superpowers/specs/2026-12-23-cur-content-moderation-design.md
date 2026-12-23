---
name: cur-content-moderation
phase: v1 (wave 4, content stream)
modules: [content, curriculum (one route), messaging (one alert), analytics (two counts), platform (one port), dashboard resources + curriculum + staff]
status: approved
created: 2026-12-23
closed: null
---

## Goal

Teachers share their own files and links with students (`cur-resources-library`,
`cur-resource-assignment`, `cur-lesson-resources`). This unit adds three things around that:

1. **Rights confirmation.** A teacher confirms, when uploading, that they may share the file, and
   kaleem stores which version of the wording they confirmed.
2. **Reports.** A student, or a linked parent, can report a resource they were given.
3. **Takedown.** Staff review a reported resource, can remove it from everyone, and can restore
   it. The teacher is told why.

**Approved by the owner on 2026-12-23**, as written with one addition: staff are alerted to new
reports ("Staff alerts" below). It replaces the earlier "staff get no alert".

Decisions applied: `dec-cur-copyright` option 1 (owner, 2026-12-22: the teacher keeps ownership),
`dec-cur-ownership`, `dec-cur-parent-visibility`, `dec-admin-surface` (ADR-0057), ADR-0069 (staff
reads are logged), ADR-0023. The report and review patterns are `msg-moderation`'s.

## User flow

**Teacher, `/resources`**

1. Above the file picker is a checkbox with the wording below. The picker is off until it is
   ticked. The tick covers every file added during that visit and is not remembered after it.
   Links have no checkbox: kaleem stores an address, not a copy.
2. A removed resource stays in the teacher's library, marked "Removed by kaleem on {date}", with
   the reason and any message from staff, word for word, and "If you think this is a mistake,
   contact support." It can only be deleted: no open, download, edit, assign or attach.
3. The teacher gets a notice, in the app and by email: "One of your resources was removed". It
   names neither the resource nor the reason, and links to `/resources`. A restored resource
   sends "One of your resources is available again".

**Student and linked parent, `/resources` and a lesson's resources on `/curriculum`**

4. Each resource has **Report**: choose a reason, add an optional note (up to 1,000 characters),
   send. The row then says "Reported. Our team will review it.", also after a reload. When staff
   dismiss the report it says "Closed" and Report is available again.
5. A removed resource is no longer listed and no longer downloads, wherever it was shared. A
   download address issued earlier stops working within five minutes. Files already saved to a
   device are not affected.

**Staff, `/staff/resource-reports`** (a card on the Staff home)

6. **Open** lists open reports, oldest first: reason, date, resource title, teacher, reporter.
   **Closed** lists those resolved in the last 90 days, and any whose resource is still removed.
7. **Review** (`/staff/resource-reports/$reportId`) shows the report, the other open reports on
   the same resource, the title and link as they were when reported, and the resource now. Staff
   can download the file or open the link. It is available while the report is open or the
   resource is removed, and is a 404 otherwise.
8. **Dismiss** closes this one report, with an optional staff-only note.
9. **Remove** takes a reason, a message to the teacher (up to 500 characters; required when the
   reason is "Something else"; hint: "The teacher reads this word for word. Don't name the
   family."), and an optional staff-only note. It closes every open report on the resource.
10. **Restore** needs a staff-only reason. The resource returns to every student it was shared
    with. It also returns to lessons, unless the teacher changed that lesson's resources while it
    was removed; then they attach it again.

**Staff alerts** (owner's addition, 2026-12-23), for resource reports and for chat reports
(`msg-moderation` had neither):

11. Each new report sends every active staff user one alert, in the app and by email, through
    `notifications.services.notify`, as the 72-hour unmatched-request alert does. It says only
    that a report was made ("A resource was reported", "A chat was reported") and links to the
    staff page of that report. No name, title, reason or note. A repeat of an open report sends
    nothing. Staff may switch it off like their other alerts. It is written with the report and
    emailed after the commit, so a failed send never blocks the family's report.
12. The staff Home section shows the number of open resource reports and the number of open chat
    reports beside its other numbers, each linking to its list.

**Errors.** 404 for a resource the caller does not hold, exactly as for an unknown id; 400 for a
bad reason, a long note or an unknown wording version; 409 when a report is already resolved; 429
on too many reports. Staff endpoints answer 403 to anyone else.

### Wording (draft for counsel, `hg-counsel-review`)

Version `2026-12-draft-1`. Arabic is a draft until `hg-arabic-review`.

> **I have the right to share these files, and kaleem may show them to my students and their
> parents.**
> You keep ownership. If a file is reported, kaleem staff may open it. We may remove a file that
> breaks our rules, and we will tell you why.

Reasons, for reports and for removal: "Not suitable for a child" (`not_for_a_child`), "Copied
without permission" (`copyright`), "Offensive or harmful" (`harmful`), "Advertising, or nothing
to do with lessons" (`unrelated`), "Something else" (`other`).

## Data model delta

`content` migration `0007`, additive. It follows `0006_userupload_held_at` (`msg-unsent-file-hold`).

```text
Resource (+)                    ResourceReport                    ResourceTakedown
  rights_version  text ≤32        id                                id
    ("" = none recorded)          resource    FK null, SET_NULL     resource    FK null, SET_NULL
  deleted_at      null            teacher     FK User               teacher     FK User
                                  reporter    FK User               title       text ≤200
                                  title, url  (as reported)         reason      choice
                                  kind                              message     text ≤500 ("")
                                  reason      choice                staff_note  text ≤1,000 ("")
                                  note        text ≤1,000 ("")      created_by  FK User, SET_NULL
                                  status      open|dismissed|       created_at
                                              removed               restored_at null
                                  staff_note  text ≤1,000 ("")      restored_by FK User, SET_NULL
                                  created_at                        restore_note text ≤500 ("")
                                  resolved_at null                  UNIQUE (resource)
                                  resolved_by FK User, SET_NULL       WHERE restored_at IS NULL
                                  UNIQUE (reporter, resource)
                                    WHERE status=open
                                  INDEX (status, created_at)
```

- **A takedown is a row over time**, never a flag (don't-do 7), and is the audit record: who
  removed, when, why, who restored and why. "Removed" means a row with no `restored_at`.
- **Deleting a resource with an open report.** For the teacher and students it is gone at once,
  as now. The row and file are kept for staff (`deleted_at`, `hold_upload`) and are deleted when
  the last open report is resolved. The teacher sees no difference. This is the rule the owner
  chose for unsent chat files on 2026-12-22.
- `report`, `delete`, `dismiss`, `remove` and `restore` lock the `Resource` row first, so a
  report either lands before a delete and holds the file, or gets the 404.
- Neither table is in the Django admin.

**Personal data (ADR-0023)**

- *What:* who reported which resource and why, their note, the resource's title and link at that
  time; what staff removed, why, and what they told the teacher; the wording version per file.
  A reporter may be a child. A parent's report does not record which child.
- *Why:* children's safety, and handling material shared without permission.
- *How long:* a report, 12 months after it is resolved. A takedown, 12 months after the restore,
  or 12 months after the removal once the resource is gone; while the resource stays removed,
  the row stays. The wording version lives as long as the resource. Staff reads: 12 months.
- *Who sees it:* the reporter sees their own report's state (open or closed). The teacher sees
  the removal, its reason and message, and never that there was a report or who made it. Staff
  see the reports, and the resource only as step 7 says.
- *Export* (`content.moderation`): reports the person filed (title, reason, note, dates, open or
  closed) and, for a teacher, their takedowns (title, reason, message, dates). Reports about a
  person and staff notes are left out, as in chat. `content.resources` gains `rights_version`.
  A resource deleted while reported appears in neither `content.resources` nor, as a file, in
  `content.uploads`: naming it would tell the teacher there is a report.
- *Erase* (order 100): refused with `erasure_on_hold`, giving no reason, while a report on the
  teacher's resource is open, as in chat. Otherwise it blanks the note on reports the person
  filed, and the titles, links and messages on closed reports and takedowns about their resources.

## API delta

Under `/api/v1/`, session auth and CSRF. Authorisation runs before validation.

| Method and path | Who | Result |
| --- | --- | --- |
| `POST content/resources/files/` | teacher | gains `rights_version`; an unknown one is a 400 |
| `GET content/resources/` | teacher | each row gains `removed: null \| {at, reason, message}` |
| `POST content/students/<sid>/resources/<rid>/reports/` `{reason, note?}` | the student or a linked parent | 201 `{resource_id, status}`; 200 for a repeat of an open report |
| `POST curriculum/students/<sid>/lessons/<lid>/resources/<rid>/reports/` | same, and the student holds the lesson | same |
| `GET content/resource-reports/mine/` | any signed-in user | `[{resource_id, status: open\|closed}]`, the newest report per resource |
| `GET content/staff/resource-reports/?status=open\|closed&page=` | `IsStaff` | queue page |
| `GET content/staff/resource-reports/<id>/` | `IsStaff` | report, other open reports, the resource, any takedown |
| `GET content/staff/resource-reports/<id>/download/` | `IsStaff` | `{url}`, a signed address, `no-store` |
| `POST content/staff/resource-reports/<id>/resolve/` `{outcome: dismissed\|removed, reason?, message?, staff_note?}` | `IsStaff` | 200 `{id, status, resolved_at}` |
| `POST content/staff/resource-takedowns/<id>/restore/` `{note}` | `IsStaff` | 200 `{id, restored_at}` |

- **Staff reads.** Each staff `GET` records before it answers: `content.staff_report_queue_viewed`
  and `content.staff_report_viewed` (every reporter and teacher shown) and
  `content.staff_reported_file_opened` (the teacher). An empty queue names nobody and writes no
  row. The staff writes return no personal data and are recorded on their own rows.
- **One rule for "removed".** `get_resources`, `resource_download_url`, `list_student_resources`,
  `student_resource_download_url`, and the teacher's edit, assign and roster calls treat a removed
  or deleted resource as not found. `list_resources` keeps removed ones, marked; `delete_resource`
  still accepts them. Curriculum reads through `get_resources`, so lessons follow with no change.
- `removed` on a resource the teacher already deleted is a 409; staff dismiss instead.
- **Throttle** `resource-report`, 10/hour per user, one budget for both report routes, raised in
  `local.py` and `test.py`.
- **Notices.** `content.resource_removed` (in app and email, cannot be switched off) and
  `content.resource_restored` (can be).
- **Task.** `content.purge_moderation_records`, idempotent and batched.
- **Staff alert kinds.** `content.resource_reported` (link `/staff/resource-reports/<id>`, one
  per report id) and `messaging.chat_reported` (link `/staff/reports/<id>`, one per report id).
  No parameters, so neither can carry personal data.
- **`GET analytics/staff/overview/`** gains `open_resource_reports` and `open_message_reports`.
  Still counts only, so it stays on the staff-read allowlist and writes no `StaffRead` row.

**Expand/contract.** Everything is additive. Two things follow one release later, in one small
backend PR, per the blue-green rule: the task's beat entry, and `rights_version` becoming
required, so a tab still open on the previous bundle keeps working through the deploy. The server
accepts a set of known versions, so a later wording change deploys the same way.

## Frontend

- `features/resources`: `RightsConfirm` (the `Checkbox` primitive) driving `FileUpload`'s existing
  `disabled`; the version constant beside the copy; the removed state in `ResourceRow`;
  `ReportResource` (button, dialog, state), used by `AssignedResourceRow` and by curriculum's
  `LessonResourceItem`. The lesson attach picker leaves removed resources out.
- `features/admin/resources`: queue, review, dismiss, remove and restore dialogs. Route
  `staff/resource-reports/{-$reportId}.tsx` under the existing staff guard, and a card on
  `StaffHomePage`. Staff queries never refetch on their own, because each read is logged.
- States: loading, empty ("No open reports"), error with retry, not available, resolved.
- The staff Home panel gains the two report numbers, linking to `/staff/resource-reports` and
  `/staff/reports`.
- Copy: family and teacher text in `resources` (also loaded by `/curriculum`), staff text in a new
  lazy `staffResources` catalogue, English and Arabic. No nav change.
- Tokens only, logical properties, WCAG 2.2 AA, 44 px targets, reflow at 320 px.

## Module boundaries

`content` owns the tables, services, staff routes and notices. It calls `identity.services`,
`notifications.services` and `platform`, all existing edges. `curriculum` checks that the student
holds the lesson, then calls `content.services`, also an existing edge. `analytics` has no edge to
`content` or `messaging`, and none is added: each registers its open-report count with
`kaleem.platform.staff_queues` from its `AppConfig.ready()`, and `analytics` reads the number from
there (the pattern of `platform.teaching`). No import-linter change, no event, no ADR.

## Legal drafts

Added to the drafts in `docs/decisions/`, still marked as drafts: the wording and version in the
terms (section 9), RoPA row 10, two retention rows, one privacy-notice line, and these questions
in the index, at the next free numbers:

- **Resource rights and takedown.** Is the confirmation a sufficient licence and warranty? Is a
  tick covering one visit's files enough proof, and which language's text prevails? Do
  notice-and-action rules, such as the EU Digital Services Act, apply, and do they require telling
  the reporter the outcome, a formal statement of reasons, or an appeal route?
- **A reported teacher.** They are told of a removal but not of a report, reports are left out of
  their export (as is a file they deleted while it was reported), and account deletion is refused
  without a reason while one is open. Is each allowed here? (Extends question 14.)

## Out of scope

- Chat files (`msg-moderation`), profile photos, teacher applications, and lesson text.
- A staff list of all resources, or a screen for a complaint from someone outside kaleem.
- Telling a family the outcome or that a resource was removed. Any other change to
  `msg-moderation` than the alert and its count.
- An in-app appeal, limits on a teacher's uploads, automated scanning.
- Terms acceptance for the whole service (`rch-legal-terms-acceptance`); the general purge of
  uploads (`cur-content-retention`).

## Test plan

**Backend.** Rights: version stored, unknown refused, missing accepted this release. Reports: the
student and a linked parent through both routes; an unrelated user, an unheld resource and an
unknown id get equal 404s; repeat, throttle, CSRF, note length; the snapshot survives an edit.
Takedown: hidden from every read listed above, and from lessons; restored; the teacher's marked
row; one notice each; concurrent resolve is a 409; delete while reported holds the file, resolve
then deletes it. Staff: 403s, each `GET`'s audit row and subjects, a failed audit write returns no
data. Hooks contract, erase refusal and blanking, retention boundaries, Arabic catalogue.
Staff alerts, for both kinds of report: one per new report to each active staff user and nobody
else; none for a repeat or a refused report; no name, title, reason or note in the feed row or the
email; nothing on rollback; a send that raises still leaves the report filed. Counts: each follows
open reports only, the overview answers them to staff alone, and no `StaffRead` row is written.

**Dashboard.** The gate on the picker, the wording pinned to its version, the report dialog and
its errors, the removed row, both staff pages and their dialogs, no refetch on focus, the two new
Home tiles and their links, locale parity, axe and RTL renders.

**e2e** (`e2e/resource-moderation.spec.ts`, serial, budget 45 s; `teacher`, `booked`, `guardian`,
`staff`; no new account):

1. The picker is off until the box is ticked; an uploaded worksheet is assigned to the student.
2. The parent reports it and still sees "Reported" after a reload. The parent's session gets 403
   from the staff endpoints.
3. Staff see the open-report number on Home, follow it, open the report, fetch the file, and remove the resource. The review page is axe-clean in
   Arabic at 320 px in both themes.
4. **The student no longer sees it after a reload**, and its download address is refused. The
   teacher sees the reason and message after a reload, and the notice in the bell.
5. Staff restore it, the student sees it again after a reload, and the teacher deletes it.

`/staff/resource-reports` joins the Arabic, axe and reflow sweeps; the review route goes in
`NOT_SWEPT`, covered by flow 3. Four existing specs that upload a file tick the box first.
`home-staff.spec.ts` checks the two new numbers against the endpoint.
**Not covered by e2e:** the audit rows, the emails (the staff alerts included), the purge, reporting from a lesson (backend
and vitest), and the real bucket.

## Open questions

All answered on 2026-12-23: approved as written, with the staff alerts added. They were for the owner (`dec-spec-approval`: children's data, legal text, new product behaviour). The flows
above are written to these recommendations.

1. **Wording and scope.** The draft above; asked for files, not links; one tick per visit; not
   asked again for files already uploaded.
2. **Who may report:** the student, children included, and a linked parent, with the five reasons.
3. **Who is told.** The teacher only when something is removed, and never that a family reported
   it. The family sees "Reported" or "Closed", not the outcome. Staff are alerted and see the
   number on Home (the owner's addition, replacing "staff check the queue; no alert").
4. **The removal notice cannot be switched off.** This adds one kind to `D-ntf-mandatory-kinds`.
5. **Staff access:** a teacher's file opens to staff only while it is reported or removed, and
   every view is logged.
6. **A removed file is closed to its teacher too**, except to delete it, until it is restored.
7. **Keeping records:** 12 months; a reported file the teacher deletes is kept for staff until the
   report is resolved; a teacher cannot delete their account while such a report is open, and is
   not told why.
8. **Complaints from outside kaleem** (a publisher, for example) have no staff screen in this unit.
9. **The legal-draft additions are committed** to the public repository with the other drafts.
