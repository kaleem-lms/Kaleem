# notifications — architecture

One place that decides who is told what, on which channel, and records that it happened.
Producers call `notify()`; this module stores the in-app item, hands email and push to
channel adapters after the producer's transaction commits, respects the person's switches,
and forgets after 90 days.

**Describes backend `feat/ntf-core`** (unit `ntf-core`, written 2026-10-25), plus the in-app
feed (unit `ntf-inapp-feed`, 2026-11-22). A change to the module updates the section it
touches in the same PR.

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
| `register_kind(key, *, title, channels=DEFAULT_CHANNELS, mandatory=False, params=None)` | adds a kind. Called from the producer's `AppConfig.ready()`. An equal re-registration is a no-op; a conflicting one raises `ImproperlyConfigured` at startup |
| `list_kinds()`, `get_kind(key)` | the registry, as frozen `Kind` values |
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
- `platform`: `exceptions`, `personal_data`.

It imports no producer. Producers fill the registry from their own `ready()`.

### Depended on by

Six producers, by ADR-0059: scheduling, billing, assessment, curriculum, content and
messaging. None calls it yet. identity, platform, engagement and analytics may not. A
mirror contract per producer forbids `kaleem.notifications.models`.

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
| `email` | a `Protocol` and two services. `settings.NOTIFICATIONS_EMAIL_CHANNEL` is `None`; `ntf-email-foundation` implements it inside this module |
| `push` | the same shape, fixed now. `settings.NOTIFICATIONS_PUSH_CHANNEL` is `None` and **no sender ships**. v1 push is web push for the PWA, which needs VAPID keys (an owner step on the VPS) and `rch-pwa-service-worker`; a follow-up unit builds the adapter and owns the subscription table, its personal-data hooks and its erase |

`DEFAULT_CHANNELS` is `{"in_app", "email"}`. Push is opt-in per kind, so a kind that does not
list it produces no push delivery and, before the adapter exists, no unconfigured-channel
ERROR. A channel setting names an object with `dispatch(delivery_ids)`; a class is
instantiated with no arguments for each dispatch.

An adapter reads a delivery with `get_pending_*_delivery`, which returns `None` once the
delivery is no longer pending, is gone (purged or erased), or belongs to the other channel.
It reports with `record_*_delivery_result`, a conditional update: of two racing callers one
gets `True`, and a second call changes nothing.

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
- **The feed is empty in production until a producer calls `notify()`.**
- **Dashboard.** A topbar bell on every authed route, for every role: an unread badge polled
  every 30 s and a panel. It is loaded lazily by `features/shell/NotificationBellSlot.tsx`
  and its own `notifications` copy namespace, so the entry chunk grows by a wrapper only. At
  320px the language toggle shows its icon only (`LocaleToggle compact`) to make room.

## Retention

`purge_expired(now=None)` deletes notifications older than 90 days in batches of 1,000
(deliveries cascade) and returns how many it deleted. Idempotent. The Celery task
`kaleem.notifications.tasks.purge_expired_notifications` wraps it. **It has no beat entry**:
a task name is deployed one release before anything enqueues it. **The first producer unit to
merge adds `notifications-purge-expired` to `CELERY_BEAT_SCHEDULE`** in a slot the conductor
assigns. Until then nothing writes a row.

## Tests

`kaleem/notifications/tests/`: the registry, models, `notify()`, preferences, the delivery
services, personal data, retention, the feed (`test_feed.py`, `test_feed_api.py`), the sample
kind and its seed. `test_notify_concurrency.py` runs two real threads on a
barrier through `notify()` with one key and asserts one row, one delivery and one dispatch; it
goes red with the unique constraint removed. The root `tests/test_notifications_producer_edges.py`
pins the producer set. e2e: `dashboard/e2e/notifications.spec.ts` (four flows) covers the
bell; `ntf-core` itself has no user-facing behaviour.

## Not here

- The email layout, rendering, worker task and retries for deliveries left `pending`
  (`ntf-email-foundation`), and the push sender (a follow-up unit; `ISSUES.md`).
- The preferences UI and unsubscribe (`ntf-preferences`), reminder scheduling
  (`ntf-reminders`). Deleting, archiving or un-reading a notice, live (websocket) updates, and
  a full-page `/notifications` route are not in v1.
- Every concrete kind and its `notify()` call: the producer units.
- WhatsApp and SMS (`D-ntf-channels`: not in v1).
