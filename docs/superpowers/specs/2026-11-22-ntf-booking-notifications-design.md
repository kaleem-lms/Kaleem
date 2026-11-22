---
name: ntf-booking-notifications
phase: v1 (wave 4, notifications stream)
modules: [scheduling, notifications]
status: approved
created: 2026-11-22
approved: 2026-11-22
closed: null
---

## Goal

Booking a weekly time, cancelling a lesson, ending a weekly time, rebooking a refunded
lesson and a teacher marking a student absent all change someone else's calendar. Today
none of them tells that person. `kaleem/scheduling/booking.py` on backend `origin/main`
(86140c5) calls `notify()` nowhere. `_close_out` step 8 says "RESERVED for the
notification units: the notices". This unit is the first producer of `ntf-core`
(ADR-0059). It registers five scheduling kinds and calls `notify()` from the five
booking paths, inside their transactions. Delivery happens on commit, in-app and by email,
in each recipient's language and time zone. No body carries a name.

**Decisions it rests on:**

- `D-ntf-mandatory-kinds` is answered (owner, 2026-10-25; ADR-0059 §6). Cancellation
  notices are mandatory, and the owner has said again that they are locked on.
- `D-ntf-template-ownership` is answered: the copy is code with gettext.
- `dec-retention-new-domains` is answered: the log is kept for 90 days.
- `dec-lesson-outcomes` is answered: a teacher records `student_absent`.

**Two before-spec decisions, settled by the owner's approval of this spec
(2026-11-22).** Both were approved as recommended:

- `D-ntf-pii-in-emails`: **no names**. The rule is structural: `ntf-core`'s params accept only
  `int` and `datetime`, so a name cannot reach the row or the template.
- `D-ntf-parent-recipients`: **yes, switchable**. Every linked parent gets a child's
  notice. A parent can switch off a non-mandatory kind once `ntf-preferences` ships. Until
  then every kind is on, the `ntf-core` default.

## User flow

The **parties** to a lesson are its teacher, its student and every parent linked to that
student (`identity.services.get_parent_user_ids`). The person who acted is never told about
their own action, because the screen already confirmed it.

| Trigger (booking.py) | Kind | Recipients | Mandatory | Param |
| --- | --- | --- | --- | --- |
| `claim_slot` | `scheduling.weekly_time_booked` | parties except the actor | no | `weekly_at`: the slot's next occurrence |
| `cancel_session` | `scheduling.session_cancelled` | parties except the actor | **yes** | `starts_at` |
| `end_slot` (and `end_slot_as_family`) | `scheduling.weekly_time_ended` | parties except the actor | **yes** | `weekly_at`: the slot's next occurrence |
| `reschedule_session` | `scheduling.session_rebooked` | parties except the actor | no | `starts_at` (the new one-off) |
| `_close_out` with `student_absent` | `scheduling.session_missed` | the student and their parents | no | `starts_at` |

- **One notice for a slot ending.** `end_slot` cancels every future session through
  `_apply_cancellation`. If each of those sent a notice, the family would get four emails
  for one action. So the cancellation notice is sent from `cancel_session`, not from
  `_apply_cancellation`, and `end_slot` sends a single `weekly_time_ended`.
- **`held` sends nothing.** The family hears about a held lesson from the report notice
  (`asm-report-notices`). `teacher_absent` belongs to `sched-teacher-no-show`.
- **Every link is `/schedule`.** Every role has that route.
- **The weekly time is shown as one instant.** `weekly_at` is the slot's next occurrence
  after `now` (`_occurrences`, within 7 days). Each recipient renders it in their own zone
  as a weekday and a time, for example "Mondays at 14:00 (EET)". It is a moment in time,
  not a wall-clock time: `RecurringSlot.start_time` is UTC. How that moves across DST is
  `lb-recurring-dst-anchoring`'s concern, not this unit's.

**Copy.** These are English drafts. The Arabic entries go to `hg-arabic-review`, which
holds spec closure, not the merge. **The wording says "session", not "lesson"**:
`dec-cur-terminology` settled that a live, booked occurrence is a session everywhere a user
meets one, and the first draft of this table said "lesson". The title is the subject line and
the in-app item. The body sits in the email only, because `ntf-inapp-feed` exposes no params.

| Kind | Title | Email body |
| --- | --- | --- |
| `weekly_time_booked` | A weekly time was booked | Your weekly session is on {weekday} at {time} ({zone}). |
| `session_cancelled` | A session was cancelled | The session on {date} at {time} ({zone}) was cancelled. |
| `weekly_time_ended` | A weekly time was ended | The weekly session on {weekday} at {time} ({zone}) has ended, and its upcoming sessions were cancelled. |
| `session_rebooked` | A session was booked | A one-off session was booked for {date} at {time} ({zone}). |
| `session_missed` | A session was marked as missed | The session on {date} at {time} ({zone}) was marked as missed. It still counts toward this cycle. |

**Failure cases.** Each is decided by `ntf-core` or `ntf-email-foundation`, and none of
them fails the booking request:

- **The booking rolls back.** No row is written and no email is sent, because `notify()`
  runs inside the producer's transaction.
- **A retry or a double submit.** The dedupe key (below) gives one notice per recipient.
- **The recipient is inactive** (for example a child account with no activated address).
  The in-app row is still written. The email delivery fails as `recipient_inactive`.
- **Email is not configured.** On staging until `hg-ses-production`, the email delivery
  fails as `channel_unconfigured` and logs at ERROR. The in-app row is still written.

## Data model delta

None. This unit adds no migration. Kinds live in the Python registry. The rows are
`ntf-core`'s `Notification` and `Delivery`.

Dedupe keys are `slot:{id}:booked`, `session:{id}:cancelled`, `slot:{id}:ended`,
`session:{id}:rebooked` (the new session's id) and `session:{id}:missed`.

**Personal data (ADR-0023):**

- **What:** this unit adds no new field. For each notice, `ntf-core`'s tables record who
  received which kind, at what lesson time and when. Some recipients are children.
- **Why:** to tell each party that their calendar changed.
- **How long:** 90 days (`dec-retention-new-domains`). This unit adds the
  `notifications-purge-expired` beat entry, because it is the first producer.
- **Who sees it:** the recipient only. The email carries no name, no address and no
  subject name.

**Expand/contract.** No schema change. Two beat entries are added, and they ride ntf-billing-notifications, not this unit:
`notifications-purge-expired` (daily) and `notifications-sweep-pending-email` (every ten
minutes, at minutes 5, 15 ... 55). Their task names ship in `ntf-email-foundation`, which must have **deployed** a
release before this unit merges. The previous colour has no kinds registered and never
calls `notify()`. Both tasks are idempotent under double dispatch.

## API delta

None. No endpoint changes, and no response shape changes. The notices are a side effect of
the existing booking endpoints.

## Frontend

No dashboard code. The in-app item appears in `ntf-inapp-feed`'s bell. The email links to
`/schedule`. The dashboard repo gains one e2e spec, its account entries and nothing else.

## Module boundaries

`scheduling` owns the kinds and the calls. A new `kaleem/scheduling/notices.py` holds the
five registrations and one helper per trigger. `SchedulingConfig.ready()` registers them,
and `booking.py` calls the helpers. The kinds' email bodies are templates in scheduling,
at `templates/notifications/email/kinds/<kind>.{txt,html}`. That is the lookup path
`ntf-email-foundation` uses. Their gettext strings go in scheduling's `ar` catalog.

Edges, all of them existing:

- `scheduling` → `notifications.services` (ADR-0059);
- `scheduling` → `identity.services` (to find the parents).

The only `pyproject.toml` change is the one ADR-0059 §2 pre-approves:
`kaleem.scheduling.tests.* -> kaleem.notifications.models` in scheduling's mirror
contract, so the close-out matrix can read the rows. No new event is added, and the bus is
not used. ADR-0059 chose direct calls so that the notice commits with the booking.

## Out of scope

- Reminders (`ntf-reminders`), matching notices (`ntf-matching-notifications`), report
  notices, teacher no-show and staff notices (`sched-teacher-no-show`), and billing notices.
- Saying who cancelled, or whether the unit was refunded. The schedule page already shows
  both, and putting them in the email would add copy variants for a fact one click away.
- Notices about sessions that `generate_sessions` creates overnight.
- Push. The kinds do not list it.
- The preferences card and one-click unsubscribe (`ntf-preferences`).
- Production mail (`hg-ses-production`).

## Test plan

- **Registry:** the five kinds are registered with the right `mandatory`, channels and
  param types. A second `ready()` is a no-op.
- **Per trigger** (`django_capture_on_commit_callbacks`): the exact recipients for each
  actor (teacher, student, parent, and a second linked parent). The actor is never a
  recipient. The kind, link, params and dedupe key are correct. A refused call (403, 409 or
  400) writes nothing. A retry under the same key adds nothing.
- **`end_slot` with four future sessions:** one `weekly_time_ended` per recipient, and
  zero `session_cancelled`.
- **Close-out matrix:** `test_close_out_matrix.py` gains a `notices` column, holding
  `(kind, recipient roles)` per lesson. Every refusal leaves it empty. `no_show` gives
  `session_missed` to the student and the parent. `complete` gives nothing. `cancel` gives
  `session_cancelled` to the parties except the actor. The rule goes in `_expect()`, not in
  216 hand-written cells.
- **Rendering**, in both locales, through `ntf-email-foundation`'s adapter with locmem:
  - the subject is the title;
  - the time is in the recipient's zone (Africa/Cairo in one case and UTC in the other);
  - the Arabic version has `dir="rtl"` and an Arabic month name;
  - **neither part contains the other party's name or email address.** `{{ user }}` is not
    in the email's template context, so a template that printed it would print nothing and
    this rendered check would stay green. The guard that can go red is a second test: no
    kind body may read anything from the template context but `params`. It goes red if a body
    reaches for `{{ user.full_name }}`.
- **Catalogs:** `tests/test_translation_catalogs.py` passes with the new scheduling msgids.
- **Beat:** both entries are present, name the existing tasks and sit in the slots the
  conductor assigned (`notifications-purge-expired` daily at 04:53 UTC;
  `notifications-sweep-pending-email` at minutes 5, 15, ... 55).
- **Gates:** `lint-imports` with the one pre-approved ignore, `mypy .`, ruff, and the
  coverage floor (set by the conductor).

**Seeds that now send mail.** The e2e seeds, `seed_staging_pool_lessons` and
`seed_load_scheduling` all call `claim_slot`. The pool domain is suppressed. The load harness
runs only in a private local stack (its seed refuses any database whose name lacks
`loadtest`, and its accounts are on `.test`), so it needs no suppression.

**e2e (D3)** is one flow in `dashboard/e2e/booking-notices.spec.ts`. Its time budget is
about 15 s. It has its own pair of accounts, seeded by `seed_e2e_booking_notices`:

1. Clear the teacher's mailpit inbox. The student cancels their farthest lesson on
   `/schedule`.
2. Mail to the teacher arrives with the subject "A session was cancelled". Its text names
   neither the student nor the teacher and contains no address. It contains the
   `/schedule` link.
3. The teacher logs in and reloads. The bell shows "A session was cancelled", which proves
   the in-app row persisted.

Each half is mutation-checked:

- remove the `notify()` call, and step 2 goes red;
- write the row in a rolled-back transaction, and step 3 goes red.

**What the e2e flow does not prove:** the production provider, spam placement, how the
HTML renders in a real client, and Arabic in the inbox. The unit tests cover Arabic.

## Owner answers

The owner approved this spec on 2026-11-22 with every recommendation:

1. `D-ntf-parent-recipients`: yes, switchable. Every linked parent receives their child's
   lesson notices and can switch off the optional ones.
2. `D-ntf-pii-in-emails`: no names. Emails never include names. The cost, that a teacher
   with many students or a parent with several children opens `/schedule` to see which
   lesson a notice is about, is accepted.
3. The recipient matrix is right: the five kinds, the actor never notified, and a lesson
   closed as held sends nothing. The five kinds are weekly time booked (optional), lesson
   cancelled (always sent), weekly time ended (always sent, one notice and not one per
   lesson), one-off rebooked (optional) and student marked absent (to the family,
   optional).
4. `session_missed` is switchable: it is not one of the mandatory classes (security,
   payment, cancellation).
