# notifications — architecture

One place that decides who is told what, on which channel, and records that it happened.
Producers call `notify()`; this module stores the in-app item, hands email and push to
channel adapters after the producer's transaction commits, respects the person's switches,
and forgets after 90 days.

Written with `ntf-core` (2026-10-25) and extended by the units that followed. A change to the
module updates the section it touches in the same PR.

Specs: `2026-10-25-ntf-core-design.md`, `2026-11-22-ntf-inapp-feed-design.md` · ADRs: 0023 (personal data), 0046 §5 (email copy lives
in code), 0048 (export and erase hooks), 0059 (who may call this module). Product decisions
applied: `D-ntf-channels` (email, in-app and push), `D-ntf-mandatory-kinds`,
`dec-retention-new-domains`.

## The four fixed fields

### Owns

Three tables in `kaleem/notifications/models.py`, migration `0001_initial`, which only
creates them. No other module reads or writes them. None is registered in the Django admin.

- **Notification**: `recipient`, `kind`, `link`, `params`, `dedupe_key`, `in_app`,
  `created_at`, `read_at`. Unique on `(recipient, kind, dedupe_key)`: that is the idempotency
  key. Index `(recipient, -created_at)` for the feed. `read_at` is written by the in-app feed
  (`feed.py`).
- **Delivery**: `notification`, `channel`, `status` (`pending`, `sent`, `failed`,
  `suppressed`), `error_code`, `updated_at`. Unique on `(notification, channel)`. The in-app
  channel is the `Notification` row itself and has no delivery row.
- **NotificationPreference**: `user`, `kind`, `channel`, `enabled`. Unique on `(user, kind,
  channel)`. No row means the channel is on.

`kind` and `channel` have **no `choices`**. Kinds live in a Python registry (`kinds.py`) and
the channel set is `CHANNELS = {"in_app", "email", "push"}`, so a producer that adds a kind, or
a unit that adds a channel, adds no migration here.

### Public API

`kaleem.notifications.services`. Frozen dataclasses and ids, never models.

| Function | Does |
| --- | --- |
| `register_kind(key, *, title, channels=DEFAULT_CHANNELS, mandatory=False, params=None, still_due=None)` | adds a kind. Called from the producer's `AppConfig.ready()`. An equal re-registration is a no-op; a conflicting one raises `ImproperlyConfigured` at startup |
| `list_kinds()`, `get_kind(key)` | the registry, as frozen `Kind` values |
| `notified_keys(kind, keys, *, since) -> set[str]` | which dedupe keys this kind has used since `since`, in one query. Saves a sweep its work; the unique key is still the guarantee |
| `notify(kind, *, recipient_ids, link, dedupe_key, params=None) -> int` | the one call a producer makes; returns how many new notifications were written |
| `get_preferences(user_id)` | one `Preference` per registered kind and per channel the kind lists |
| `set_preference(user_id, kind, channel, *, enabled)` | `ValidationError` on `kind`, `channel`, or (for a mandatory kind) `enabled` |
| `get_pending_email_delivery(id)`, `record_delivery_result(id, *, sent, error_code="")` | what an email adapter builds on |
| `get_pending_push_delivery(id)`, `record_push_delivery_result(id, *, sent, error_code="")` | the same for push |
| `purge_expired(*, now=None)` | the 90-day retention, in batches |
| `list_feed(user_id)`, `feed_item(row) -> FeedItem`, `unread_count(user_id)` | the in-app feed's reads: see "The in-app feed" |
| `mark_read(user_id, notification_id)`, `mark_all_read(user_id, *, up_to_id) -> int` | the feed's two writes. `mark_read` raises `NotFoundError` |

`UnknownKindError` and `InvalidNotificationError` are programming errors raised to the
producer; no client ever sees them.

### Depends on

- `identity.services.get_recipient_locale`: the recipient's language and time zone, read at
  send time so a change made after `notify()` is honoured.
- `identity.services.get_user`: the address and whether the account is active, for the email
  adapter and unsubscribe.
- `platform`: `exceptions`, `personal_data`.

It imports no producer. Producers fill the registry from their own `ready()`.

### Depended on by

Six producers, by ADR-0059: scheduling, billing, assessment, curriculum, content and
messaging. billing, scheduling, assessment, curriculum and content (all below) and messaging
(`messaging.new_message`, see `messaging.md`) call it; identity, platform, engagement and
analytics may not. A mirror contract per producer forbids `kaleem.notifications.models`;
scheduling's lets its own tests through, so the close-out matrix can read the rows.

## How `notify()` works

1. The kind is looked up (`UnknownKindError`), the link and dedupe key are checked, and the
   params are encoded against the kind's declared names and types (`InvalidNotificationError`).
2. In one `transaction.atomic()` (the producer's, when it has one), for each distinct
   recipient: switches are read in **one** query, the `Notification` is `get_or_create`d on
   the idempotency key, and a key that exists already is skipped (no new row, no second
   message). A new row gets one `Delivery` for each of `email` and `push` that the kind lists.
3. A delivery is `pending` when its channel is on, `suppressed` when the person switched it
   off, and `failed` with `error_code="channel_unconfigured"` when no adapter is configured.
   If every channel is off the row is still written, with `in_app=False`, so the log shows
   why nothing arrived. A **mandatory** kind ignores switches on every channel.
4. The pending ids go to each channel through `transaction.on_commit(..., robust=True)`:
   nothing is sent if the producer rolls back, and a raising adapter is logged without
   failing the producer's request after its commit; those deliveries stay `pending`.
5. A channel with no adapter logs at ERROR on commit. A configured-nowhere channel is never
   silent.

**`params` is not a free-form blob.** A kind declares each parameter's name and type, and
only `int` and `datetime` exist, so a name, an address or message text cannot be stored.
Datetimes are stored as ISO-8601 UTC and decoded back when an adapter reads them. A link
is an app-relative path matching `^/[A-Za-z0-9/_-]*$`, with no `//`, scheme or query string.

## Channels

| Channel | State in `ntf-core` |
| --- | --- |
| `in_app` | the `Notification` row, read by the feed API and the topbar bell (below) |
| `email` | a `Protocol` and two services, implemented by `EmailChannelAdapter` (`ntf-email-foundation`, below). `settings.NOTIFICATIONS_EMAIL_CHANNEL` names it, and is `None` in production until the SMTP variables are set |
| `push` | the same shape, fixed now. `settings.NOTIFICATIONS_PUSH_CHANNEL` is `None` and **no sender ships**. v1 push is web push for the PWA, which needs VAPID keys (an owner step on the VPS) and `rch-pwa-service-worker`; a follow-up unit builds the adapter and owns the subscription table, its personal-data hooks and its erase |

`DEFAULT_CHANNELS` is `{"in_app", "email"}`. Push is opt-in per kind, so a kind that does not
list it produces no push delivery and, before the adapter exists, no unconfigured-channel
ERROR. A channel setting names an object with `dispatch(delivery_ids)`; a class is
instantiated with no arguments for each dispatch.

An adapter reads a delivery with `get_pending_*_delivery`, which returns `None` once the
delivery is no longer pending, is gone (purged or erased), or belongs to the other channel.
It reports with `record_*_delivery_result`, a conditional update: of two racing callers one
gets `True`, and a second call changes nothing.

## The email adapter

Spec: `docs/superpowers/specs/2026-11-22-ntf-email-foundation-design.md`. Platform's layout
and guarded send are in `docs/architecture/platform.md`.

`kaleem.notifications.email.EmailChannelAdapter.dispatch(ids)` enqueues
`send_email_delivery(delivery_id)` once per id; the only argument through the broker is the id.
`send_delivery` runs in the worker:

1. takes a per-delivery cache lock (`cache.add`, 10 minutes, released on every ending), so a
   sweep and a slow worker never send together;
2. reads the pending delivery, which carries the recipient's CURRENT language and zone, and
   the address through `identity.services.get_user`;
3. renders `notifications/email/notice` (subject and heading are the kind's lazy `title`; the
   link is `FRONTEND_URL` plus the stored path). A producer adds
   `notifications/email/kinds/<app>.<name>.{txt,html}` in its own app for the body, and a
   generic line is used when it does not;
4. sends, and records the result.

Every ending is a terminal row with an `error_code`:

| `error_code` | When |
| --- | --- |
| `channel_unconfigured` | no adapter set (`notify()`'s own path) |
| `email_not_configured` | the adapter ran but delivery is not configured |
| `recipient_inactive` | the account is inactive or gone (erased) |
| `recipient_suppressed` | the address's domain is on `EMAIL_SUPPRESSED_DOMAINS` |
| `recipient_refused` | the provider refused the recipient |
| `send_failed` | a transient error survived three retries |
| `delivery_expired` | still pending after 24 hours; a day-old notice is never sent |
| `unknown_kind` | the kind was retired after `notify()` wrote the delivery |
| `no_longer_due` | the kind's `still_due` said no just before sending (session and report reminders) |

**`still_due`.** A kind whose notice goes stale while it waits registers a module-level function of
the decoded params. The email adapter asks it immediately before sending; a kind without one is
sent as before. The in-app row is not affected. The push adapter must ask it too when it is built.

`sweep_pending_email_deliveries()` re-enqueues email deliveries pending for more than 15
minutes (500 per run, oldest first) and expires those older than 24 hours. Idempotent. It runs as
`notifications-sweep-pending-email` (see Retention). Delivery is
at-least-once: a worker killed after the provider accepted a message but before the result
was recorded can send one duplicate after the lock expires. No log line, task argument or
error carries an address.

## Producers

Kinds are registered from the producer's `AppConfig.ready()`. scheduling's matching, teacher
no-show, teacher-change and clock-change kinds are not listed here: see `scheduling.md`. The
email body of each kind is a
template in the producer's own app at `templates/notifications/email/kinds/<kind>.{txt,html}`.
Without one the email says only "Open kaleem to see the details."

**billing** registers three mandatory kinds from `BillingConfig.ready()`, each on the
default channels (in-app and email) and linking to `/billing`. Its email bodies are the
`billing.<name>.{txt,html}` templates under `kaleem/billing/templates/notifications/email/kinds/`.

| Kind | When | Params |
| --- | --- | --- |
| `billing.payment_failed` | a subscription goes `active` → `past_due` | none |
| `billing.access_paused` | `active` or `past_due` → `unpaid` | none |
| `billing.subscription_ended` | `active`, `past_due` or `unpaid` → `canceled` | `access_until: datetime` |

The recipient is the payer only, and the dedupe key is
`subscription:<id>:<status>:<period end timestamp>`. The transition rules are in
`docs/architecture/billing.md`.

**scheduling** (`ntf-booking-notifications`).

Spec `2026-11-22-ntf-booking-notifications-design.md`. `kaleem/scheduling/notices.py` holds the
registrations and one helper per trigger; `booking.py` calls them inside the booking's
transaction. The recipients are the PARTIES to the session (its teacher, its student and every
parent linked to the student) except the person who acted. No body carries a name, and every
link is `/schedule`.

| Kind | Sent by | Mandatory | Param | Dedupe key |
| --- | --- | --- | --- | --- |
| `scheduling.weekly_time_booked` | `claim_slot` | no | `weekly_at` | `slot:{id}:booked` |
| `scheduling.session_cancelled` | `cancel_session` | **yes** | `starts_at` | `session:{id}:cancelled` |
| `scheduling.weekly_time_ended` | `end_slot` (and `end_slot_as_family`) | **yes** | `weekly_at` | `slot:{id}:ended` |
| `scheduling.session_rebooked` | `reschedule_session` | no | `starts_at` | `session:{new id}:rebooked` |
| `scheduling.session_missed` | `_close_out`, step 9, `student_absent` only | no | `starts_at` | `session:{id}:missed` |

`session_missed` goes to the student and their parents only. A session closed as held sends
nothing. Ending a weekly time sends ONE `weekly_time_ended`: the cancellation notice is sent
from `cancel_session`, not from `_apply_cancellation`, which `end_slot` calls once per future
session. `weekly_at` is the slot's next occurrence, one instant that each recipient sees as a
weekday and time in their own zone.

**scheduling, session reminders** (`ntf-reminders`, ADR-0085). `kaleem/scheduling/reminders.py`, run
by a ten-minute sweep and not by a booking. Both go to the teacher, the student and every linked
parent, are switchable, link to `/schedule`, take `session_id` and `starts_at`, and share the
dedupe key `session:{id}:{start to the minute}`. Details in `scheduling.md`.

| Kind | When |
| --- | --- |
| `scheduling.session_in_a_day` | 24 hours before, if the session was booked at least that far ahead (for a weekly session, when its weekly time was claimed) |
| `scheduling.session_in_an_hour` | 1 hour before |

**assessment** (`asm-report-notices`). `kaleem/assessment/notices.py` holds the two kinds,
both switchable and linking to `/assessments/reports/<session id>`. The first is sent by
`save_report` when it creates a report, the second by a sweep of its own in the shape of the
session reminders (`kaleem/assessment/reminders.py`, hourly), and it carries a `still_due`.
Details in `assessment.md`.

| Kind | Recipient | When | Dedupe key |
| --- | --- | --- | --- |
| `assessment.report_ready` | the student and every linked parent, never the writer | a report is created; an edit or a staff correction sends nothing | `report:{report id}` |
| `assessment.report_reminder` | the session's teacher | a held session has no report a day after it was recorded, once | `session:{session id}` |

**curriculum** and **content** (`cur-assignment-notifications`).

Spec `2026-12-15-cur-assignment-notifications-design.md`. `kaleem/curriculum/notices.py` and
`kaleem/content/notices.py` hold the registrations and one helper each; `assign_lessons` and
`assign_resource` call them inside their transaction, under the course or resource lock. A
notice goes to each student who gained at least one row in that call, and to each of their
linked parents, once per call however many lessons or students it holds. The assigning
teacher is never told. No notice carries a title, a count or a name, and the generic email
body is used (no per-kind template). A parent's email does not say which child; the page it
opens has the child picker. Withdrawing sends nothing.

| Kind | Recipient | Channels | Link | Dedupe key |
| --- | --- | --- | --- | --- |
| `curriculum.lessons_assigned` | the student | in-app, email | `/curriculum` | `lesson-assignment:{lowest new id}` |
| `curriculum.child_lessons_assigned` | each linked parent | email | `/curriculum` | `lesson-assignment:{lowest new id}` |
| `content.resource_assigned` | the student | in-app, email | `/resources` | `resource-assignment:{lowest new id}` |
| `content.child_resource_assigned` | each linked parent | email | `/resources` | `resource-assignment:{lowest new id}` |

All four are switchable and take no params.

**Moderation** (`cur-content-moderation`). Spec `2026-12-23-cur-content-moderation-design.md`.
The removal notice is mandatory, the one addition to `D-ntf-mandatory-kinds`. No kind takes a
param, so none can carry a name, a title or a reason.

| Kind | Sent by | Recipient | Mandatory | Link | Dedupe key |
| --- | --- | --- | --- | --- | --- |
| `content.resource_removed` | `moderation.staff_resolve` | the teacher | **yes** | `/resources` | `resource-takedown:{id}` |
| `content.resource_restored` | `moderation.staff_restore` | the teacher | no | `/resources` | `resource-takedown:{id}` |
| `content.resource_reported` | filing a resource report | every active staff user | no | `/staff/resource-reports/{id}` | `resource-report:{id}` |
| `messaging.chat_reported` | `messaging.services.report` | every active staff user | no | `/staff/reports/{id}` | `message-report:{id}` |

Both staff alerts are in-app and email, one per new report (a repeat of an open report sends
nothing), written in the report's transaction and emailed after the commit, so a send that
fails never loses or refuses the report. The new rows are read under the lock (the ids of
the target pairs before the insert, then the target rows not in that set), because
`bulk_create(ignore_conflicts=True)` returns no ids. The key is the lowest new id because that
row belongs to exactly one call, so a repeat of a call finds nothing new and writes nothing,
and no later call can collide with it. Do not "simplify" this to the lowest id among all the
target rows: an older row's id is then a key an earlier call already used, and a student with
a new lesson goes silent.

## Personal data (ADR-0023)

- **What:** who received which kind of notice and when, a link holding at most numeric ids,
  numeric or time parameters, whether it was read, the email and push outcome, and the person's
  per-kind switches. No address is copied. Some recipients are students, and some are children.
- **Why:** to show the feed, to deliver and audit messages, and to respect the person's choices.
- **How long:** notifications and their deliveries are deleted 90 days after `created_at`,
  read or not. **An unread item can disappear.** Preferences live as long as the account.
- **Export and erase** (`notifications.records`, `personal_data.py`): export is the person's
  notifications with their deliveries, and their switches. Erase deletes all of it.
- **Who sees it:** the recipient, through the feed, and only the recipient. A child's account
  sees its own rows; a parent's bell never shows a child's. No staff surface, no admin
  registration. The feed sets `read_at` (already listed above); nothing new is collected.

## The in-app feed

`kaleem/notifications/feed.py`, served by `api/` (mounted at `/api/v1/notifications/`, ADR-0029).
Every route is `IsAuthenticated`, scoped to `request.user`, with CSRF on POST.

| Method | Path | Answer |
| --- | --- | --- |
| GET | `notifications/` | cursor page (`-id`, 20, `page_size` up to 100) of `{id, kind, title, link, created_at, read_at}` |
| GET | `notifications/unread-count/` | `{"count": n}` |
| POST | `notifications/<id>/read/` | 204, idempotent: the first `read_at` stays |
| POST | `notifications/read-all/` `{"up_to_id": n}` | 204; marks the caller's unread feed rows with `id <= n` |

- **One queryset** (`_feed_rows`) backs the list, the count and both writes: the caller's rows
  with `in_app=True` and a kind that is still registered. A row outside it (another person's,
  switched off, or of a retired kind) gives the same 404 as a missing id, with an identical
  body. Each write is one conditional `UPDATE ... WHERE read_at IS NULL`, so racing callers
  keep the first timestamp.
- `title` is `str(kind.title)` in the request's language (`Accept-Language`). `params` are
  not exposed.
- A bad `up_to_id` (missing, `0`, negative, text, `true`, a non-object body) is a 400
  `validation_error` with `field="up_to_id"`. No throttle: the poll is one indexed count
  every 30 s per open tab.
- **Sample kind.** `notifications.sample` (in-app only, no params) is registered by
  `NotificationsConfig.ready()` only when `settings.DEBUG` is true, so local development and
  the CI e2e job have it and staging and production never do. `seed_e2e_notifications`
  (DEBUG-guarded, in `config/e2e_seeds.txt`) gives the two accounts `seed_e2e` makes for it
  three sample notices each, the oldest read.
- **Dashboard.** A topbar bell on every authed route, for every role: an unread badge polled
  every 30 s and a panel. It is loaded lazily by `features/shell/NotificationBellSlot.tsx`
  and its own `notifications` copy namespace, so the entry chunk grows by a wrapper only. At
  320px the language toggle shows its icon only (`LocaleToggle compact`) to make room.

## Retention

`purge_expired(now=None)` deletes notifications older than 90 days in batches of 1,000
(deliveries cascade) and returns how many it deleted. Idempotent. The Celery task
`kaleem.notifications.tasks.purge_expired_notifications` wraps it. It runs daily at 04:53
UTC as `notifications-purge-expired`, and `notifications-sweep-pending-email`
(`crontab(minute="5-59/10")`) re-sends stuck email deliveries. The first producer unit to
merge (`ntf-billing-notifications`) added both entries, in the slots the conductor assigned
for every producer, after the task names had deployed a release earlier.

## Preferences and one-click unsubscribe (`ntf-preferences`)

Spec `2026-11-22-ntf-preferences-design.md` · ADR-0075. No table and no migration: the
switches are `NotificationPreference`, and `notify()` already honours them.

**Settings API** (`/api/v1/notifications/preferences/`, session and CSRF):

- `GET` returns `{"results": [{kind, title, mandatory, channels: [{channel, enabled}]}]}`,
  one row per kind in key order, with the title in the request's language. A mandatory kind
  shows every channel as enabled.
- `PUT {"changes": [{kind, channel, enabled}]}` takes 1 to 100 items, applies them in one
  `transaction.atomic()` through `services.set_preferences`, and returns the full list.
  The first refused item (unknown kind or channel, a mandatory kind, a non-boolean
  `enabled`) raises `validation_error` with its `field` and saves nothing. A person reads
  and changes only their own switches; a parent has no control over a child's (Q2).

**Unsubscribe** (`unsubscribe.py`, re-exported from `services`):

| Function | Does |
| --- | --- |
| `unsubscribe_url(user_id, kind)` | the RFC 8058 link, or `None` for a mandatory, unregistered or email-less kind, or when `API_ORIGIN` is blank. The token is `signing.dumps({"u", "k"})` under its own salt, valid for 90 days |
| `unsubscribe(token, *, now=None)` | switches off that kind's **email** for that person. `InvalidUnsubscribeLink` (`unsubscribe_link_invalid`, 400) for a forged, malformed or expired token. A retired or now-mandatory kind, or an erased or inactive account, is a quiet `False` |
| `set_preferences(user_id, changes)` | the settings card's atomic batch |

`/api/v1/notifications/unsubscribe/?token=...` is the **second unauthenticated callback**
(ADR-0075; the first is the Stripe webhook). POST answers 204 whatever the outcome except a bad
token, never reads the body, and is idempotent. GET answers `303` to `FRONTEND_URL/account`
with no token and never changes anything. The route is a published contract: mail already sent
carries it for 90 days, so it is never renamed without a deprecation release.

**The token stays out of logs.** It rides the query string, which every access log already
drops (ADR-0053). An error report holds no URL, query string, header or body: it is built from an
allowlist (`platform.md`, "Error reports"). No log line in this code names the token or the
person.

**In the mail.** `email.py` passes `ListUnsubscribe(url, one_click=True)` to `render_email`
when `unsubscribe_url` returns one, and a footer line linking `FRONTEND_URL/account` (no
token) for every switchable kind. A mandatory notice gets neither. The header is written on
one line by `platform/email.py`'s `_UnfoldedHeader`: Python's own folding RFC 2047-encodes an
over-long unstructured header, which a mail provider cannot read as a URL (the e2e found
this, reading the raw header out of mailpit).

**`API_ORIGIN`** (`DJANGO_API_ORIGIN`, the API's public origin, no path): blank by default,
`http://api.kaleem.localhost` in `local.py`, and in production anything that is not
`https://` counts as unset. Unset means notices carry no headers, and
`NotificationsConfig.ready()` logs one WARNING per process naming the variable and never a
value. The deploy is not stopped: setting it is part of the final setup step.

**Sample kinds** (DEBUG only, with `notifications.sample`): `sample_email` (in-app and email,
switchable) and `sample_locked` (the same, mandatory), so the card and the link can be tested
before a producer exists. `seed_e2e_notification_preferences` resets two accounts and sends the
unsubscribe account one email of each.

**Dashboard.** `NotificationPreferencesCard` on `/account` for every role (a `<fieldset>` per
kind, a checkbox per channel, "Always on" and no control for a mandatory kind). Unsaved edits
are overrides of the server's rows, so a refetch cannot overwrite them. It lives in the
`/account` route chunk; the initial JS grew by 58 bytes.

## Tests

`kaleem/notifications/tests/`: the registry, models, `notify()`, preferences, the delivery
services, personal data, retention, the feed (`test_feed.py`, `test_feed_api.py`), the sample
kind and its seed, and `test_email_adapter.py` and `test_email_tasks.py` for the email adapter,
its tasks and the sweep, each in both locales where language matters. `test_notify_concurrency.py` runs two real threads on a
barrier through `notify()` with one key and asserts one row, one delivery and one dispatch; it
goes red with the unique constraint removed. The root `tests/test_notifications_producer_edges.py`
pins the producer set. `test_beat_schedule.py` pins the two beat entries. e2e:
`dashboard/e2e/notifications.spec.ts` (four flows) covers the bell, `booking-notices.spec.ts`
the booking notices, and `ntf-preferences` adds `notification-preferences.spec.ts` (see the D3
table in `CLAUDE.md`); `ntf-core` itself has no user-facing behaviour.

## Not here

- The push sender (a follow-up unit; `ISSUES.md`). The email adapter is above, and the
  layout it renders through is platform's.
- A stored reminder schedule (ADR-0085: what is due is worked out from the producer's own rows).
  Deleting, archiving or un-reading a notice, live
  (websocket) updates, and a full-page `/notifications` route are not in v1.
- A parent controlling a child's switches (`ntf-preferences` Q2, decided: not in v1), a
  public token-based unsubscribe page, digests and quiet hours, `mailto:` unsubscribe.
- Every concrete kind and its `notify()` call: the producer units.
- WhatsApp and SMS (`D-ntf-channels`: not in v1).
