---
name: ntf-matching-notifications
phase: v1 (wave 4, notifications stream)
modules: [scheduling, notifications]
status: approved
approved: 2026-11-22
created: 2026-11-22
closed: null
---

## Goal

Matching (C1) delivers offers in-app only, so first-to-accept rewards whichever teacher checks
the inbox most often, and nothing tells staff that a request has been waiting for days (C1 spec,
"Risks"). The product spec says the student is told when matched (Flow 1, step 5), the parent is
told when each child is matched (Flow 2, step 7), and staff are alerted about unmatched students
(BR-09). This unit makes `scheduling` a producer of four notification kinds through
`kaleem.notifications.services.notify()` (ntf-core). Email goes out through the channel that
ntf-email-foundation builds. Producer edges are already open (ADR-0059).

**Decisions this spec rests on.** The owner approved this spec on 2026-11-22 with every
recommendation, which settles all three before-spec decisions and the threshold:

| Decision | Answer (settled 2026-11-22) |
| --- | --- |
| `D-ntf-teacher-fanout` | Every eligible teacher hears about a waiting student, in-app and by email |
| `D-ntf-parent-recipients` | The student gets "You have a teacher" and each linked parent gets "Your child has a teacher"; both can be switched off |
| `D-ntf-pii-in-emails` | No names and no subject in any notice |
| `STALE_AFTER` | 72 hours: staff are alerted once about any request still open after that |

The spec relies on two decisions that are already answered: `D-ntf-mandatory-kinds` (none of
these kinds is security, payment or cancellation, so all four can be switched off) and
`D-ntf-template-ownership` (the copy lives in code, with gettext).

One threshold is new product behaviour, approved with the spec: **a request counts as
waiting too long after 72 hours** (`STALE_AFTER`). By then a paying family has lost most of a
week, and a daily check means staff hear about it at 72 to 96 hours.

## User flow

1. **A student starts waiting (to teachers).** `sync_match_requests()` opens a `MatchRequest`.
   It runs on every matching read, in the new daily sweep, and from the staff command. In the
   same transaction, every teacher eligible for that request gets `scheduling.match_offered`:
   "A student is waiting for a teacher". The body says a student who fits the teacher's subjects
   and availability is waiting, and the link goes to `/match-requests`. The email names no
   student and no subject. It goes out only after the transaction commits.
   - No eligible teacher means no notice and no error. The stale alert in step 3 covers that
     request.
   - A teacher who becomes eligible later (a new subject, new availability) gets no email. The
     inbox still shows the request, because offers are computed when read.
2. **A teacher accepts (to the family).** When `accept_offer` commits, the student gets
   `scheduling.match_made`: "You have a teacher". The link goes to `/account`, where
   `MyTeacherCard` shows the teacher. Every parent linked to the student gets
   `scheduling.child_match_made`: "Your child has a teacher", with the same link, where
   `ChildrensTeachersCard` shows it. The accepting teacher gets nothing. A refused accept (409,
   403 or 404) rolls back and writes no notice. Teachers who were also offered the request get
   no "withdrawn" notice, because their inbox simply drops the row.
3. **A request waits too long (to staff).** A daily task finds every `OPEN` request older than
   `STALE_AFTER`. For each one it sends `scheduling.match_request_waiting` to every active
   `is_staff` user, with the link `/staff` and `waiting_since` as a parameter. Each request is
   announced once. If there are no staff users, the task logs a WARNING, so the alert is never
   dropped silently.

Every kind is idempotent through its dedupe key, so a repeated sweep or reconcile sends nothing
twice. The keys are `match-request:<id>:offered`, `:matched` and `:waiting`. Each recipient's
language and time zone are read when the email is sent (ntf-recipient-locale-tz).

## Data model delta

There is **no migration and no new table**. The rows are ntf-core's `Notification` and
`Delivery`.

| Kind | Recipient | Link | Params | Mandatory |
| --- | --- | --- | --- | --- |
| `scheduling.match_offered` | each eligible teacher | `/match-requests` | none | no |
| `scheduling.match_made` | the student | `/account` | none | no |
| `scheduling.child_match_made` | each linked parent | `/account` | none | no |
| `scheduling.match_request_waiting` | each active staff user | `/staff` | `waiting_since: datetime` | no |

All four use ntf-core's default channels (in-app and email) and are registered in
`SchedulingConfig.ready()`.

**Personal data (ADR-0023).**

- **What:** which user was told which of these four things, and when. The notice holds no name,
  no email address and no subject. The staff notice also holds when the request was opened.
  Some recipients (`match_made`) are children.
- **Why:** to tell the people who need to act, as the product spec's flows and BR-09 require.
- **How long:** ntf-core's 90-day purge (`dec-retention-new-domains`).
- **Who sees it:** the recipient only, through the email and the in-app feed (ntf-inapp-feed).
- The existing `notifications.records` hooks already cover export and erase, so no new
  registry entry is needed.

**Expand/contract.** This unit adds no schema. It adds one task, `sweep_match_requests`, and its
name ships **without a beat entry**. The blue-green rule deploys a task name one release before
anything enqueues it, and the existing entries in `base.py` follow that rule. The
`scheduling-sweep-match-requests` entry lands in a follow-up pin bump, in a slot the conductor
assigns. Until then, requests still open on read, and the staff alert can be run by hand.
ntf-core and ntf-email-foundation also left two beat entries to the first producer to merge:
`notifications-purge-expired` and `notifications-sweep-pending-email`. If this unit merges first
among the producers, the conductor adds them at freshness. The purge name is deployed with ntf-core; the sweep
name arrives with ntf-email-foundation, so that pin bump must be live first (or the sweep entry
moves to the later follow-up bump).

## API delta

There is no HTTP change. The new and changed Python services are:

- `scheduling.matching.eligible_teacher_ids(request, reference_date) -> list[int]` (new). It is
  the inverse of `list_offers_for` and uses the same `_passes_hard_filters` rule, so who is told
  and who is shown can never disagree. It fetches everything in bulk, so its query count does
  not grow with the number of teachers.
- `scheduling.matching.sync_match_requests(reference_date=None)` (changed). After each savepoint
  that opens a request, it calls `notify()` for that request. A pair whose savepoint rolls back
  sends nothing. The return value is unchanged.
- `scheduling.matching.accept_offer` (changed). After the assignment row is created, it notifies
  the student and the parents, inside the existing atomic block.
- `scheduling.matching.alert_stale_match_requests(*, now=None) -> int` (new). It returns how
  many requests were announced.
- `scheduling.tasks.sweep_match_requests` (new). It calls `sync_match_requests()` and then
  `alert_stale_match_requests()`. It has no autoretry, because it is idempotent and runs again
  the next day.
- `identity.services.get_teacher_genders(user_ids) -> dict[int, str]` (new). It is the bulk form
  of `get_teacher_profile().gender`. An id is absent when the user has no teacher profile, as in
  `get_student_preferences`.
- `identity.services.get_staff_user_ids() -> list[int]` (new). It returns active `is_staff`
  users.
- `curriculum.services.teacher_ids_for_subject(subject_id) -> list[int]` (new). It is the
  inverse of `teacher_subject_ids`.

The copy (English msgids, with Arabic entries in `scheduling/locale/ar`):

- **Titles** are the heading and the email subject. Each uses `pgettext_lazy("notification", …)`.
- **Bodies** are templates at
  `kaleem/scheduling/templates/notifications/email/kinds/<kind>.{txt,html}`. The adapter looks
  bodies up by kind key, and falls back to its generic line when a body is missing.
- No body names a person.

## Frontend

No dashboard code changes. The links point at existing routes: `/match-requests` (teacher),
`/account` (student and parent) and `/staff` (staff shell). The in-app rows show up once
ntf-inapp-feed's bell lands; until then email is the visible channel. The only dashboard change
is one e2e spec (see the test plan).

## Module boundaries

`scheduling` owns this. It calls `notifications.services` (the ADR-0059 producer edge),
`identity.services` and `curriculum.services`, and every one of those edges exists already. No
contract changes and no new events.

## Out of scope

- Notifying teachers who become eligible after a request opens, and any "offer withdrawn" notice.
- A teacher capacity cap or a rank-weighted release (C1 OQ-C1-1).
- Staff tooling for acting on a stale request (`adm-manual-match`).
- Booking, reminder and cancellation notices (their own units), and the push channel.
- Setting up mail credentials. With none configured, deliveries are recorded as
  `channel_unconfigured`, which ntf-email-foundation already handles.

## Test plan

- **Kinds:** all four are registered with the link, parameters and `mandatory=False` above. Each
  can be switched off through `set_preference`.
- **Fan-out:** opening a request notifies exactly the eligible teachers. A teacher is left out
  when they teach a different subject, when their gender is excluded or undeclared, when their
  overlap is zero, or when they have no teacher profile. A second reconcile adds no notice. A
  request with no eligible teacher writes no notice and raises nothing.
- **Agreement:** a matrix of teachers and requests checks that `eligible_teacher_ids` equals
  every teacher whose `list_offers_for` contains the request. The test is mutation-checked by
  removing one filter from one path.
- **Query bound:** `eligible_teacher_ids` uses the same number of queries with 2 teachers and
  with 20.
- **Accept:** the student and every linked parent are notified, and the teacher is not. Each
  refused accept (409, 403, 404) writes nothing. Nothing is dispatched before commit
  (`django_capture_on_commit_callbacks`).
- **Stale:** an open request older than 72 hours is announced once to active staff. Each of the
  following is not announced: a younger request, a matched or cancelled request, and a request
  already announced. Inactive staff and non-staff users are never recipients. With no staff,
  WARNING is logged and the count is 0.
- **Task:** `sweep_match_requests` calls both services, and it is not in
  `CELERY_BEAT_SCHEDULE` yet.
- **Rendered mail:** delivered with eager Celery and locmem, in `en` and `ar`. Each mail has the
  translated subject, the kind's own body (not the generic line), and the action link. No mail
  contains a user's name or email address.
- **New identity and curriculum services:** each has its own unit tests.
- **Catalogs:** `tests/test_translation_catalogs.py` passes.
- **e2e** (`dashboard/e2e/matching-notices.spec.ts`, serial, about 30 s), built on the mail
  harness's `e2e/support/inbox.ts`:
  1. *Offer email.* A seeded child, entitled through their parent's family plan, gains a subject
     interest through the curriculum API. A matching read then opens the request. The seeded
     teacher's inbox receives "A student is waiting for a teacher", and its link opens the
     teacher's match-requests page, which shows the offer.
  2. *Matched notice.* That teacher clicks Accept. The child receives "You have a teacher", the
     parent receives "Your child has a teacher", and the parent's link opens `/account`.
  - The staff alert is time-based. Unit tests cover it, not e2e.
  - A new `seed_e2e_match_notices` keeps these accounts away from every other flow (see the
    plan).

## Open questions

None. The owner's approval on 2026-11-22 answered the three decisions in the Goal table and
the 72-hour `STALE_AFTER`. The Arabic copy goes to `hg-arabic-review`, which holds spec closure
and not the merge.
