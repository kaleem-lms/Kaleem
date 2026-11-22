# notifications — architecture

One place that decides who is told what, on which channel, and records that it happened.
Producers call `notify()`; this module stores the in-app item, hands email and push to
channel adapters after the producer's transaction commits, respects the person's switches,
and forgets after 90 days.

**Describes backend `feat/ntf-core`** (unit `ntf-core`, written 2026-10-25). A change to the
module updates the section it touches in the same PR.

Spec: `2026-10-25-ntf-core-design.md` · ADRs: 0023 (personal data), 0046 §5 (email copy lives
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
  unit, not here.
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
| `in_app` | the `Notification` row. The feed API and the bell are `ntf-inapp-feed` |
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
- **Who sees it:** the recipient, through the feed (later). No staff surface.

## Retention

`purge_expired(now=None)` deletes notifications older than 90 days in batches of 1,000
(deliveries cascade) and returns how many it deleted. Idempotent. The Celery task
`kaleem.notifications.tasks.purge_expired_notifications` wraps it. **It has no beat entry**:
a task name is deployed one release before anything enqueues it. **The first producer unit to
merge adds `notifications-purge-expired` to `CELERY_BEAT_SCHEDULE`** in a slot the conductor
assigns. Until then nothing writes a row.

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
drops (ADR-0053). `kaleem.platform.access_log.scrub_sentry_event` is wired as Sentry's
`before_send` and `before_send_transaction` and removes `request.query_string` and any `?...`
from `request.url`, because the SDK copies the query string into events regardless of
`send_default_pii`. No log line in this code names the token or the person.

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
services, personal data and retention. `test_notify_concurrency.py` runs two real threads on a
barrier through `notify()` with one key and asserts one row, one delivery and one dispatch; it
goes red with the unique constraint removed. The root `tests/test_notifications_producer_edges.py`
pins the producer set. e2e: none for `ntf-core` itself, because it has no user-facing behaviour;
`ntf-preferences` adds `notification-preferences.spec.ts` (see the D3 table in `CLAUDE.md`).

## Not here

- The email layout, rendering, worker task and retries for deliveries left `pending`
  (`ntf-email-foundation`), and the push sender (a follow-up unit; `ISSUES.md`).
- The feed API and bell (`ntf-inapp-feed`), reminder scheduling (`ntf-reminders`).
- A parent controlling a child's switches (`ntf-preferences` Q2, decided: not in v1), a
  public token-based unsubscribe page, digests and quiet hours, `mailto:` unsubscribe.
- Every concrete kind and its `notify()` call: the producer units.
- WhatsApp and SMS (`D-ntf-channels`: not in v1).
