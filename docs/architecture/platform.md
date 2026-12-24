# platform — architecture

The cross-cutting module. Every business module may import `kaleem.platform`; platform
imports none of them (the forbidden contract in `pyproject.toml`, which
`tests/test_import_contracts_cover_every_module.py` keeps in step with the installed
modules). Its only tables are the event bus's (`DomainEvent`, `HandledEvent`, below), the staff-read audit log's (`StaffRead`, below) and the background-job stamp (`Heartbeat`, below).

Spec for the personal-data registry: `docs/superpowers/specs/2026-10-18-plat-dsar-registry-design.md`.
Decision: `docs/adr/0048-export-erase-hook-contract.md`.

Spec for the event bus: `docs/superpowers/specs/2026-10-25-eng-event-bus-design.md`.
Decision: `docs/adr/0063-domain-event-bus.md`.

## What platform owns

| Piece | File | What it is |
| --- | --- | --- |
| Typed exceptions | `exceptions.py` | `KaleemError` and its subtypes (`NotFoundError`, `PermissionDeniedError`, `ConflictError`, `ValidationError`, `ExternalServiceError`, `StorageNotConfigured`, `EmailNotConfigured`, `RecipientSuppressed`) |
| DRF exception handler | `drf.py` | Maps those exceptions to HTTP statuses; an unmapped `KaleemError` falls back to 400. Adds a stable `error_code` to every dict body (below) |
| Pagination | `pagination.py` | `StandardPagination` |
| Permissions | `permissions.py` | `DocsPermission` for the API docs; `IsStaff`, the server control behind every staff endpoint (authenticated and `is_staff`; imports only DRF; ADR-0057) |
| Throttling | `throttling.py` | `EmailScopedThrottle`, `FailClosedScopedRateThrottle`, `FailClosedThrottleMixin`, `AttemptLimit` with `AttemptThrottle` and `AddressThrottle`, `client_network`; below |
| Cache | `cache.py` | `ResilientRedisCache` (the `default` alias), `StrictRedisCache` (`throttle-strict`), `CacheUnavailable`; below |
| Middleware | `middleware.py` | `RequestIDMiddleware` |
| Logging | `logging.py` | `JSONFormatter` for structured logs |
| Access-log policy | `access_log.py`, `gunicorn_logging.py` | paths only, credential paths masked; below |
| Health | `views.py`, `heartbeat.py`, `models.py` (`Heartbeat`) | `/health/live/` and `/health/ready/` (outside `/api/v1/`, on the closed allowlist), and `GET /api/v1/health/background/` (below) |
| Email task | `tasks.py` | `send_templated_email`, which renders and sends in the worker (notifications and identity both call it), and `send_email_message`, the Celery send of one already-rendered email, kept for one release for an old-colour web process and the CI worker probe |
| Email | `email.py`, `templates/platform/email/`, `management/commands/send_sample_email.py` | the bilingual layout, the renderer and the guarded send; below |
| Seed command | `management/commands/seed.py` | `manage.py seed [basic]`: runs the e2e manifest through `seed_e2e_all` by name; refuses unless `DEBUG` is on and the `FRONTEND_URL` host is loopback; takes no password |
| Staging pool | `staging_pool.py`, `management/commands/seed_staging_pool.py` | the pool address scheme, the staging check and the seed orchestrator; below |
| Personal-data registry | `personal_data.py`, `personal_data_contract.py` | below |
| Teaching-link port | `teaching.py` | below |
| Staff-queue count port | `staff_queues.py` | below |
| Domain event bus | `events.py`, `models.py`, `tasks.py`, `event_probe.py`, `events_personal_data.py`, `management/commands/replay_events.py`, `event_bus_probe.py` | below |
| Staff-read audit log | `staff_reads.py`, `staff_reads_personal_data.py`, `models.py` (`StaffRead`), `tasks.py` (`purge_expired_staff_reads`) | below |

## The domain event bus

Typed events, written in the producer's transaction and delivered after it commits, so a
module can react to another's facts without importing it (ADR-0063). The engagement and
analytics modules subscribe through platform; scheduling is the first producer.

### Publishing

1. Declare a frozen dataclass of `int`, `str`, `bool` and aware `datetime` fields (nothing
   else is accepted) and register it from your `AppConfig.ready()`:
   `events.register_type("scheduling.session_completed", SessionCompleted, version=1,
   user_fields=("student_id", "teacher_id"))`. `user_fields` names the `int` fields that
   hold user ids; they fill `DomainEvent.user_ids`, which export, erase and purge read.
2. Call `events.publish(SessionCompleted(...), occurred_at=now)` inside your own
   `transaction.atomic()` block, next to the writes it describes. It returns the row id. It
   raises `InvalidEventError` (a `ValueError`: a programming error, never an API response)
   outside an atomic block, for an unregistered class, for a value that does not match its
   annotation (`bool` is not an `int`, a naive datetime is refused) and for a conflicting
   re-registration.
3. Delivery is enqueued with `transaction.on_commit(robust=True)`. A rolled-back
   transaction leaves no row and no task. A broker failure after the commit is logged and
   the producer still succeeds; the sweep re-enqueues the row.

A payload change is a new `version`. Never edit a registered class in place.

### Subscribing

`events.subscribe("scheduling.session_completed", "engagement.points", fn)` from your own
`ready()`. The handler name is `<app_label>.<topic>`, unique per type. `fn(event)` receives
an `Event(id, type, version, occurred_at, payload)` whose `payload` is a read-only mapping
of JSON values (datetimes as ISO UTC strings), so the subscriber never imports the
producer's dataclass. Ignore a `version` you do not know.

- **Idempotency.** For each handler, `deliver()` opens its own `atomic()`, inserts the
  `HandledEvent` pair (unique on `(event, handler)`) and then calls `fn`. The pair and the
  handler's writes commit together, so the handler runs once in effect however many times
  the event is delivered (a retry, a double beat dispatch, two workers racing).
- **A raising handler** rolls back only its own writes and leaves its pair pending. The
  other handlers still run, an ERROR is logged with the event id, the handler name and the
  exception class, and `deliver_event` retries up to three times with backoff.
- **Keep handlers short.** The task has `CELERY_TASK_SOFT_TIME_LIMIT=60`; a heavy handler
  enqueues its own task.
- **No ordering** between events.

### Replay, retention and the two-release rule

| Job | What it does |
| --- | --- |
| `deliver_event(id)` | Runs the unhandled pairs of one event. An unknown type, no subscriber or a purged event is a no-op |
| `sweep_pending_events` | Every 10 minutes: re-enqueues events with an unhandled subscribed pair aged 5 minutes to 24 hours. Covers a lost enqueue, a crashed worker, an old-colour worker that did not know a handler, and a handler deployed in the last day. When it finishes it stamps the background heartbeat (below) |
| `purge_old_events` | Daily: deletes events older than `events.RETENTION` (90 days) in batches of 1000; `HandledEvent` rows cascade |
| `manage.py replay_events [--handler H] [--type T] [--since ISO] [--dry-run]` | Runs the missing pairs in-process, for anything the sweep's window no longer covers (a handler added later backfills this way). `--dry-run` only lists them |
| `manage.py event_bus_probe [--timeout N]` | Publishes `platform.bus_probe` and waits until a real worker records its handler. Runs in the CI e2e job after "Prove the worker executes a task", and works on any host |

All jobs are idempotent, so both blue-green colours' beats can dispatch them. **New task
names deploy one release before anything enqueues them**: the bus ships first with no
producer and no beat entry, and the first producer and the beat entries ship in the next
release.

### What the log holds

A student's and a teacher's user ids, linked to a lesson id, its start time and its outcome
or cancellation facts, for 90 days (`dec-retention-new-domains`, confirmed by the owner for
the event log on 2026-10-25). It is a delivery buffer, not a source of truth. No API and no
admin: server code reads it, and the user sees their own rows through the export. The
`platform.events` hooks (ADR-0048) export every event whose `user_ids` contains the user
(`{type, version, occurred_at, payload}`, any counterpart as an id only) and erase them,
cascading the `HandledEvent` rows.

## The staff-read audit log

Decision: `docs/adr/0069-one-shared-staff-read-audit-log.md`. Spec:
`docs/superpowers/specs/2026-11-22-adm-families-and-subscriptions-design.md`.

Every staff endpoint that returns a person's data records the read (ADR-0057 puts staff work
in the dashboard, behind `IsStaff`). One table, `platform.StaffRead`, written by one function:

```python
from kaleem.platform import staff_reads
staff_reads.record(request.user.pk, "identity.staff_family_viewed", [parent_id, *child_ids])
```

- **Row:** `actor_id`, `action` (`<app_label>.<name>`), `subject_user_ids` (GIN-indexed) and
  `occurred_at`. Ids only: never a name, an email or search text. No foreign keys, so
  platform imports no business module.
- **Same transaction as the read.** `ATOMIC_REQUESTS` is on, so a failing `record` fails the
  request and nothing is returned. `record` refuses a malformed action and an empty subject
  list; a read that returns nobody has nothing to record, so the view skips the call.
- **Retention:** 365 days (`staff_reads.RETENTION`). `purge_expired_staff_reads`
  (`tasks.py`) deletes in batches of 1,000 and is idempotent. It runs daily at 04:23 UTC
  (beat entry `platform-purge-staff-reads`), added one release after the task name per the
  blue-green rule (meta #366, 2026-12-15).
- **Personal-data registry:** `platform.staff_reads` (`staff_reads_personal_data.py`).
  Export lists a person's reads as `{action, occurred_at}` and never names the staff member.
  Erase deletes every row that names the person as subject or as actor.
- **Who reads it:** nobody in the app. There is no endpoint; the owner reads it through the
  Django shell on request.
- **The rule (ADR-0069 section 2):** every staff `GET` whose body holds a person's data
  writes one row, after the data is loaded and before the response is built. A staff write
  that answers with the same body as such a `GET` records the same read, so a failed audit
  write undoes the write too. The row names everyone whose data the body holds, once; a staff
  member who appears only as who did something is not named; a list of totals names the
  people behind them; a body about nobody, and a 400, 403 or 404, write nothing. A new staff
  unit adds an action name and a test, not a table.
- **CI checks it:** `backend/tests/test_staff_reads_cover_every_staff_get.py` walks the
  resolved URLconf. A staff `GET` is a DRF view that answers `GET` and either lists `IsStaff`
  or is mounted under a `staff/` path segment. It passes when its handler, or a helper in the
  same class or module, calls `staff_reads.record`; anything the test cannot follow counts as
  not recorded. It reads code, so it proves the call is there, not that it names the right
  people (each route's tests do), and it covers `GET` only.
- **Allowlist** (in that test, each with its reason): `analytics.StaffOverviewView` (counts
  only) and `curriculum.StaffQuestionsView` (the application form's questions). Only a route
  that returns nobody's data belongs there; a stale entry fails the test.

**Subjects with no account (amendment 2026-12-06).** `StaffRead` also holds `subject_refs`, an
array of `"<app_label>.<model>:<id>"` strings (a GIN index), for a read that names someone who
has no user yet: a teacher applicant (`curriculum.teacherapplication:42`).
`record(actor_id, action, subject_user_ids, *, subject_refs=())` needs at least one of the two
and refuses a malformed ref; `forget_refs(refs)` deletes every row naming one of them, which is
how whoever erases the person's data honours ADR-0069 section 5 for someone the user-keyed
erase hook cannot reach. Rows still hold ids, an action and a time only.

## The security check on public forms

`kaleem/platform/captcha.py` verifies a Cloudflare Turnstile token on the server. A public
form that stores an upload for someone with no account asks `is_configured()`; when it is
true, `verify(token, remote_ip)` posts the secret, the token and the address to the provider
with a 5-second timeout, before anything is kept. `widget_config()` is what the form
endpoint hands the browser (the public site key, the script address, the support address); the
secret never leaves the module. Not configured (`DJANGO_TURNSTILE_SITE_KEY` or
`DJANGO_TURNSTILE_SECRET_KEY` missing) is a supported state, and the owning module warns once at
startup. Failures are typed: `CaptchaFailed` (400, a field error on `captcha` with the stable
code in `field_codes`: `captcha_required` or `captcha_failed`) and `CaptchaUnavailable` (503
`captcha_unavailable`, for an unreachable provider, an unreadable reply, a provider fault or a
wrong secret). A configured check is never skipped because the provider is down.

The API's exception handler gained one general feature with it: a `KaleemError` may carry
`field_errors` (several fields at once) and `field_codes` (a stable name per field, such as an
upload code). The body keeps `error_code: "validation_error"` and adds `field_codes`.
## Email

Spec: `docs/superpowers/specs/2026-11-22-ntf-email-foundation-design.md`.
Decision: the 2026-11-22 amendment to `docs/adr/0018-transactional-email-via-celery.md`.

Platform owns how a message looks and the only way one leaves. It sends nothing by itself:
`notifications` is the first caller (`docs/architecture/notifications.md`), and identity's
account mail is the second (`docs/architecture/identity.md`, "Account mail").

- **`render_email(template, context, *, language, timezone, list_unsubscribe=None)`** returns
  a frozen `RenderedEmail(subject, text, html, headers)`. It renders `<template>.subject.txt`,
  `.txt` and `.html` under `translation.override(language)` and `timezone.override(zone)`,
  so lazy strings resolve in the recipient's language and an aware datetime prints in their
  zone. A language outside `LANGUAGES` falls back to English. The HTML part is autoescaped;
  the text and subject are not, and the subject is collapsed to one line. A body template
  extends `platform/email/layout.txt` and `layout.html`, and may set `action_url` and
  `action_label` in the context for the one button. The label sits in
  `{% block action_label %}` in both layouts, so a body template can override it and
  translate it in the worker, in the recipient's language, instead of shipping a
  pre-translated string through the broker (identity does; the notice does not).
- **The layout** is one table at most 600px wide with `role="presentation"`, all styles
  inline, and `lang` / `dir` set per language. The header block holds the wordmark as text
  (`pgettext("brand", "kaleem")`, `كَلِيم` in Arabic): no image, font or stylesheet is loaded.
  The footer gives `SUPPORT_EMAIL`. The button is an `<a>` 44px high. Colours come from
  `EMAIL_COLOURS`, a copy of the light-theme `@kaleem/tokens` values because a mail client
  cannot read CSS variables; a test holds every text pair at 4.5:1 and every painted colour
  to that mapping.
- **`send_email(to, email)`** sends one multipart message from `DEFAULT_FROM_EMAIL` with
  `Reply-To: SUPPORT_EMAIL`. It raises `EmailNotConfigured` before any connection when
  `EMAIL_DELIVERY_CONFIGURED` is false, and `RecipientSuppressed` when the address's domain
  (exact match, case-insensitive) is in `EMAIL_SUPPRESSED_DOMAINS`. Any other failure is
  Django's own SMTP or connection exception, for the caller to retry or record.
- **Configured** is a setting: base is `True` (locmem and mailpit count), production derives
  it from the three SMTP variables being non-blank and lists the missing ones in
  `EMAIL_DELIVERY_MISSING`. `PlatformConfig.ready()` logs one WARNING per process naming
  them. Some-but-not-all does not refuse to start: a process that cannot start rolls a
  deploy back.
- **`send_templated_email`** is the task: it parses the `datetimes` keys from ISO strings,
  renders, sends, retries transient SMTP and connection errors three times with backoff, and
  logs (never retries) a not-configured, suppressed or refused recipient. It is
  `ignore_result=True`, and no log line names the address. Its base class,
  `AddressFreeTask`, fixes the queued message's `argsrepr` to `()` and its `kwargsrepr` to
  the template name and the language, whatever the call site passes: Celery's worker
  writes those two headers into its log lines, events and error-tool context, and the real
  arguments hold the address and a link with a credential in it. The message body still
  carries the real arguments. `apply_async` is the override point, so `delay`, a retry and
  a signature are all covered, and a future caller cannot forget it.
- **`manage.py send_sample_email <address> [--language en|ar]`** renders the fixed
  `platform/email/sample` template through `send_email`, so the not-configured check and the
  denylist apply. It exits non-zero naming the error code. It is the tool for
  `hg-mail-client-render` and the setup step's credential check.

**Covered by tests, in both locales:** MIME structure and part order, the headers, `lang` and
`dir`, Arabic copy in both parts, escaping, no remote resource, the contrast of the defined
pairs, the absolute link, no address or name in a body. **Not covered, and cannot be without
real clients and SES out of its sandbox:** layout in Gmail, Outlook and Android mail, dark-mode
inversion, Arabic font fallback, clipping, how `List-Unsubscribe` shows, and deliverability.

## The cache

The Django cache is its own bounded Redis instance (`redis-cache`: 64 MB, LRU, no persistence,
no port), separate from the Celery broker (ADR-0067). It holds short-lived security state
only (rate-limit counts and locks, a one-time-code replay marker); nothing caches a response
or a query. Production requires `DJANGO_CACHE_URL`, which the compose file sets; elsewhere it defaults to DB 1 of the
broker's Redis.

Two aliases reach the one instance, with the same 0.25 s socket timeouts, and differ in what
an outage means:

| Alias | Backend | During an outage |
| --- | --- | --- |
| `default` | `ResilientRedisCache` | a read is a miss, a write is skipped, `add` reports "not added", `incr` reads as a missing key |
| `throttle-strict` | `StrictRedisCache` | raises `CacheUnavailable` |

Only `ConnectionError` and `TimeoutError` count as an outage; any other Redis error raises. The
first failure in a process logs one ERROR (`cache_unavailable op=... error=...`) and the next
success one INFO (`cache_recovered`); a log line never carries a key. The throttles that guard
a password re-ask or an outbound email use `throttle-strict` (through `FailClosedThrottleMixin`)
and answer **503 `rate_limit_unavailable`** during an outage; every other throttle uses
`default` and keeps serving, uncounted. A new throttle is open unless it takes the mixin, so
adding one is a decision to make on purpose. A new cached read follows the rule in ADR-0067.

## Attempt limits

Decision: `docs/adr/0080-rate-limiting.md`, which holds the table of limits.

- `client_network(request)` is the ident of a per-network count: DRF's `get_ident`, with an IPv6
  address reduced to its /64 and an IPv4-mapped address to IPv4.
- `AttemptLimit(scope, ident, strict=False)` counts at most N attempts per window. `reserve()`
  counts one and returns `None`, or the seconds to wait; a refused attempt takes up no place and
  does not move the end. `release()` gives a reserved attempt back. One instance is one attempt.
  Rates are read from `DEFAULT_THROTTLE_RATES` at call time, and may name a span (`10/5m`).
- `AttemptThrottle` puts it in front of a DRF view; `AddressThrottle` does so by client network
  and does nothing until `ADDRESS_LIMITS_ENABLED`. Startup logs one INFO line while it is off.
- `strict=True` raises `RateLimitUnavailable` (503) during a cache outage; the default counts
  nothing and lets the attempt through. Releasing is best effort in both.
- The first refusal in a window logs `rate_limited scope=<scope>`, with no ident.

## API access tests

Two files in `backend/tests/` hold the access rules for the whole API (ADR-0082).

- `test_api_access_surface.py` walks the URLconf and needs no entry per route: signed out is
  refused everywhere but a closed list of public views, a person without `is_staff` is refused
  on every staff route, a signed-in write needs the CSRF token (the webhook and the one-click
  unsubscribe apart, ADR-0025 and ADR-0075), and a signed-out write from an untrusted origin is
  refused. A new public view goes on `PUBLIC` there with its reason.
- `test_object_access_matrix.py` is role by route for every non-staff route that names an
  object. **To add a route:** add a `Case` to the list of its module: the route pattern, the
  method, the path built from the world, `allowed` (role to status), `refused` for everyone
  else and `also` for the exceptions. Take the expected answers from the spec, not the code. A
  refused role must read no string holding `ZZ` and change no row; mark a read with
  `shows=True` so an allowed answer must hold the owners' text. A route with an id in its path
  and no case fails `test_every_route_with_an_id_is_covered`.

**Signed-out writes.** `platform.permissions.TrustedOrigin` applies the CSRF middleware's
origin rule (this host or `CSRF_TRUSTED_ORIGINS`) to the views a signed-out person posts to,
which carry no CSRF token. A request without `Origin` passes.

**Request body limit.** `platform.middleware.RequestBodyLimitMiddleware` answers 413
`{"error_code": "request_too_large"}` to a body over `DATA_UPLOAD_MAX_MEMORY_SIZE` that is not
`multipart/form-data`, before any view reads it. Uploads keep their own size caps.

## Access-log policy

Decision: `docs/adr/0053-access-log-policy.md`.

No log records a credential. `access_log.py` holds the pure helpers (`redact_path`,
`redact_uri`) and `RedactCredentialPaths`, a `logging.Filter` attached to `django.request`
in `LOGGING`. `gunicorn_logging.py` holds `RedactingLogger`, which `backend/gunicorn.conf.py`
names as the `logger_class`: it builds the access-log atoms from an allowlist (time, method,
path, status, size, duration), so no format string can bring back a query string, `Referer`,
header or client address, and it redacts the error log's request URI. The production image
and both compose colours start gunicorn with `-c gunicorn.conf.py`. The nginx images log the
path only through their own `log_format`.

## Error reports

`error_events.py`. With `SENTRY_DSN` set, `init_error_tracking` starts the Sentry SDK for error
reports only, sent to the self-hosted tracker (ADR-0006, amendment). Without it nothing is
imported or sent. `SENTRY_RELEASE` and `SENTRY_ENVIRONMENT` label the reports and are optional.

Many users are children, so `before_send` (`build_event`) does not clean the SDK's event: it
builds a new one from an allowlist, and a field an SDK upgrade adds is not copied.

| Sent | Never sent |
| --- | --- |
| event id, time, level, platform, SDK, release, environment | the exception's message text |
| exception type, module, mechanism; each frame's file, function, line, column and `in_app`; source lines of our own frames | frame variables, module list, server name |
| the route pattern or task name, the request method, the logger, and a `kaleem.*` logger's message template | URL, query string, body, headers, cookies, log arguments, task arguments, breadcrumbs, `extra`, any user identifier |

Events are grouped by the exception's type and our last frame. If building an event fails it is
dropped. Tracing, profiling, sessions, logs, metrics and client reports are off.

A `logger.error`, `exception` or `critical` call in `kaleem/` must use a literal template: it is
sent as the message. A test reads the source. The full message is in the application host's
journal, at the event's time.

The dashboard applies the same rule in `dashboard/src/lib/errors/` with its own lazily loaded
SDK. The signaling and inbox relays report nothing.

## Per-environment settings

Decision: the 2026-10-26 amendment to `docs/adr/0019-frontend-delivery-and-same-site-auth.md`.

Everything that differs between staging and production comes from the environment, so the
same images run in both. `config/settings/production.py` has no default for the cookie names,
`DJANGO_COOKIE_DOMAIN`, `CORS_ALLOWED_ORIGINS` or `CSRF_TRUSTED_ORIGINS`, and the process
refuses to import without them (the error names the variable, never its value).
`tests/settings/test_check_deploy.py` pins `manage.py check --deploy` clean under production
settings (only `security.W021`, HSTS preload, is silenced, because an API host cannot be
preloaded), and `ship.sh` step 6c runs the same command against the real environment.

The client address is not per environment: `REST_FRAMEWORK["NUM_PROXIES"]` is `2` everywhere,
and every per-address control takes the address from DRF's `get_ident`. Which peers may state a
forwarded address is the gateway's `TRUSTED_PROXY_IPS` (ADR-0080).

## The API text contract

Spec: `docs/superpowers/specs/2026-10-18-rch-i18n-server-strings-design.md`.
Decision: `docs/adr/0058-api-text-contract.md`.

| Piece | What it is |
| --- | --- |
| `error_code` | Stable, untranslated name of the failure, in every dict error body. `KaleemError.code` for our exceptions (`not_found`, `permission_denied`, `conflict`, `validation_error`, `external_service_error`), `default_code` for DRF's, with `invalid` renamed `validation_error`. A list body is left as it is. Reserved key: no serializer field may use the name |
| Message templates | `exceptions.py` builds each message from a gettext template with named placeholders. The noun, action or service fragment is passed in by the caller, translated with `pgettext_lazy` under the context `error resource`, `error action` or `error service`. `KaleemError.message` is resolved to a plain `str` when the error is built, in the language of that request |
| Language | `Accept-Language` through Django's `LocaleMiddleware` (`en`, `ar`; anything else is `en`). The dashboard sends its own locale |
| Catalogs | One per app, `kaleem/<app>/locale/ar/LC_MESSAGES/django.po`, compiled at image build. `platform`'s holds only the four templates |

Two identity bodies are written by hand and set their own code (`email_not_verified`,
`invalid_verification_key`); the handler never overwrites a code already present.

## The registry pattern

A module that needs a cross-module extension point without being imported by platform
gets a registry in platform, and **fills it from its own `AppConfig.ready()`**. Platform
holds only the interface and the runner; the modules supply the behaviour. This keeps the
dependency pointing one way. The personal-data registry is the first user; the teaching-link
port is the second.

## The teaching-link port

Decision: `docs/adr/0049-teaching-link-port-and-content-curriculum-edges.md`.

`content` and `curriculum` need "does this teacher teach this student?" but may not import
`scheduling`, which owns `TeacherAssignment`. `scheduling` registers a provider from
`SchedulingConfig.ready()` and the two callers use `kaleem.platform.teaching`:

- `teaches(teacher_id, student_id) -> bool`: an ACTIVE assignment in any subject. The caller
  authorizes.
- `student_ids_taught_by(teacher_id) -> frozenset[int]`: one read for pickers and bulk checks.
- No provider registered: both raise `ImproperlyConfigured`, never False.
- The same provider pair registered twice is a no-op; a different pair raises.

Parents are not part of it (`identity.services.is_parent_of`). import-linter cannot see this
runtime dependency, so `scheduling/tests/test_read_api.py` proves the real registration
against the database. No caller exists yet.

**The end of teaching** (ADR-0086). The same module announces it, to the modules that must act
in the transaction that ends the link:

- `register_link_ended(name, fn, *, order)` from a consumer's `ready()`;
  `fn(teacher_id, student_id, *, ended_at) -> int` (how many things it froze).
- `link_ended(teacher_id, student_id, *, ended_at)`: scheduling calls it when the pair's last
  active assignment ends. It refuses to run outside a transaction, runs the handlers in `order`,
  lets an exception reach the caller (so nothing ends), and returns each handler's count.
- Registered: `curriculum.lessons` (100), `content.resources` (200), `messaging.groups` (300).
  The order is also the lock order: courses, then resources, then chats.

It is not the domain event bus, which delivers after the commit: a handler here keeps what a
student holds as it is at that moment.

## The staff-queue count port

`kaleem/platform/staff_queues.py` answers "how many of these wait for staff?" for `analytics`,
which has no import edge to some of the modules that hold a queue (ADR-0070). A module calls
`staff_queues.register(name, count)` from `AppConfig.ready()`; `count(name)` calls it. A count
is one number that names nobody. An unregistered name raises, never answers 0. Registered:
`resource_reports` (`content`) and `message_reports` (`messaging`), both open reports only
(`cur-content-moderation`).

## The background-job heartbeat

Says whether scheduled work is still getting done. `sweep_pending_events`, the most frequent
job beat schedules, stamps one `Heartbeat` row (`background`) when it finishes, so a fresh
stamp needs beat, the broker, a worker and the database. A sweep that fails leaves no stamp.
The row holds a name and a time, no personal data.

`GET /api/v1/health/background/` is public and signed out: `200 {"status": "alive"}` while the
stamp is at most `heartbeat.MAX_AGE` (25 minutes) old, else `503 {"status": "stale"}`, with
`Cache-Control: no-store` and nothing else in the body. It reads that one row and is not
throttled. A test holds the limit against the beat schedule. The monitor polls it
(`docs/runbook/monitoring.md`, `staging/background`). `/health/ready/` never reads it: a
stopped beat must not fail a deploy or take the site out of rotation. Both blue-green colours
share the row, so while both run, a healthy colour hides a broken one.

## The personal-data registry

Every module that stores personal data joins it, in that module's own PR. Contract:

- `register_export(name, fn, *, models)`: `fn(user) -> JSON value`. Read-only,
  deterministic, serializable by `json.dumps` with no `default=` (dates go out as ISO
  strings). A user with no data in the module yields an empty value, never an error.
- `register_erase(name, fn, *, models, order=500)`: `fn(user) -> None`. Removes or
  anonymizes this one user's data, following lb-dec-erasure-semantics ("anonymize in
  place"). Idempotent. Whether erasing a parent touches a child account is caller policy
  (lb-gdpr-erasure): the caller leaves a child's account alone and unlinks it, and no hook
  touches another person's account. A hook may also **refuse** an erasure by raising a
  `KaleemError`: the transaction rolls back and the error reaches the client through the
  usual handler (billing refuses while a subscription is live).
- `name` is `"<app_label>.<topic>"`. `models` lists model labels as strings
  (`"curriculum.TeacherSubject"`), so platform imports no model.
- `export_user(user)` runs the export hooks in name order and returns a dict keyed by hook
  name. `erase_user(user)` runs the erase hooks in ascending `order` (ties by name) inside
  one `transaction.atomic()`: if any hook raises, every database change rolls back. Work
  on outside systems (storage, Stripe) is deferred with `transaction.on_commit`.
- Identity's hooks use `order=900`, so they run last and other modules can still resolve
  relationships through identity's services while they erase. Billing's uses `order=100`,
  so a refusal happens before any other hook has changed anything.
- Retention periods are not part of the interface.

### Joining a module: four steps

1. Write `kaleem/<m>/personal_data.py` with the module's export and erase functions. It
   reads the module's own models only.
2. Add `ready()` to `kaleem/<m>/apps.py`. It imports that file and calls
   `register_export` / `register_erase`.
3. In the module's tests, call `assert_hooks_honour_contract(name, seed=..., make_user=...,
   assert_erased=...)` from `kaleem.platform.personal_data_contract`. `seed(user)` creates
   the module's data for one user with no links to anyone else (a row that always involves
   two people seeds its own counterpart inside `seed`). `assert_erased(user)` is where the
   module checks its own anonymization. A failure names the broken rule. A module that
   joins with an export hook only (its erase hook is a later unit's) calls
   `assert_export_honours_contract(name, seed=..., make_user=...)` instead: the export-side
   rules (`registered`, `export-json`, `export-deterministic`, `export-read-only`,
   `unseeded-user`) and nothing loosened. The pair helper runs it first.
4. In `tests/test_personal_data_hooks_cover_every_model.py`, delete the module's entry from
   `PENDING_EXPORT` / `PENDING_ERASE`, or add a model that holds no personal data to
   `NOT_PERSONAL` with a one-line reason. A new model in a module that has not joined fails
   this guard.

### The coverage guard

`tests/test_personal_data_hooks_cover_every_model.py` walks every concrete model in every
installed `kaleem.*` app. Each must be named by at least one export hook and one erase
hook, be listed in `NOT_PERSONAL`, or sit in an app on a pending list. It also checks that
a hook declares only models of the app its name starts with, that every `NOT_PERSONAL`
label names a real model, and that no pending entry is stale: a pending app whose models
are all covered fails until its entry is removed, so the lists only shrink. Today both
`PENDING_EXPORT` and `PENDING_ERASE` are empty: every module that stores personal data has
an export hook and an erase hook (identity, billing, scheduling and curriculum joined the
erase side in lb-gdpr-erasure). A new module's models fail the guard until it joins.
`NOT_PERSONAL` holds the reference models: `billing.SubscriptionPlan`,
`billing.StripeEventLog` and `curriculum.Subject`.

### Allauth

allauth's `EmailAddress` rows hold personal data, but allauth is a third-party app and the
guard only walks `kaleem.*`. **Identity's hooks own them.**

### Not covered

`erase_user`'s one caller is identity's `delete_account` (`POST /api/v1/identity/me/delete/`,
below). Not part of the registry: the endpoints, re-authentication, the dashboard, retention
periods and purge jobs (lb-gdpr-retention-jobs), a parent or staff erasing someone else,
sessions, logs and backups. Admin `LogEntry` rows are scrubbed by identity's erase hook.
The export file's envelope belongs to identity's endpoint, below.

### What the erase hooks do (lb-gdpr-erasure)

Anonymize in place (lb-dec-erasure-semantics): the `User` row and its profiles stay as empty
anchors for records other people keep, and everything that identifies the person goes.

- `billing.subscriptions` (order 100): refuses with `subscription_active` (409) while a
  subscription is `active`, `past_due`, `unpaid` or `incomplete`; otherwise blanks incident
  `detail`. Subscription and customer rows stay for 12 months (lb-dec-retention).
- `curriculum.subjects`: deletes the person's taught subjects and subject interests.
- `scheduling.lessons`: deletes availability, declines and call diagnostics, cancels open
  requests, ends every active assignment the person is in (either side) with its weekly
  times, and cancels their upcoming sessions with the quota unit returned. Past sessions
  stay. Video rooms of cancelled sessions end after commit.
- `identity.account` (order 900): see `identity.md`.

Records the other person also holds are kept: sessions, chats (messaging blanks the
messages) and ended assignments.

### What the export hooks hold, and the file built from them

`identity.account`, `billing.subscriptions`, `scheduling.lessons` and `curriculum.subjects`
join assessment's `assessment.records` (lb-gdpr-data-export). Three rules every export hook
follows:

- **Other people appear by role and user id only**, never name, email or their own fields.
  Students are often children, and a teacher's file must not carry their identities out.
- **No secrets or provider handles**: no password hash, invite code, Stripe id or video-room
  id.
- **Staff-only fields are withheld** (`StudentProfile.notes`, `TeacherProfile.internal_notes`,
  a billing incident's detail, severity, occurrences and resolver, a call diagnostic's
  free-form `stats`). A person asks staff for these in writing.

`POST /api/v1/identity/me/export/` (identity owns it) returns
`{format: "kaleem.data-export", version: 1, generated_at, user_id, sections}` where
`sections` is `export_user(user)` verbatim. A module that joins later appears with no change
there; `version` changes only if the envelope does. Nothing is stored: the file is built per
request and returned `Cache-Control: no-store`.

## The staging account pool

Spec: `docs/superpowers/specs/2026-10-25-ci-staging-pool-seed-design.md`. Runbook:
`docs/runbook/staging-pool.md`.

Programme step 11 verifies each unit on staging with that unit's own accounts, and the
lessons those accounts need are time-bound, so one idempotent command keeps them fresh:
`manage.py seed_staging_pool --unit <slug> [--unit ...]`, with the pool password on
**standard input** only (never argv, environment, output or repo).

`staging_pool.py` is pure and imports no business module:

- `is_staging()` reads the host of `FRONTEND_URL` and is true only when a whole `staging`
  label is present (`app-staging.kaleem.academy`). No new setting or env var; production and
  local development are refused. `require_staging(name)` is the `CommandError` form.
- `pool_email(unit, role)`, `is_pool_email(email)` and `validate_unit(slug)` define the one
  address scheme, `pool.<unit>.<role>@pool.kaleem.test`; the match is exact and case-sensitive.
- `MIN_PASSWORD_LENGTH = 16`.

The work splits by owner, because platform may not import a business module. The
orchestrator checks staging, the password and the slugs, hashes the password once, then calls
by command name, one `transaction.atomic()` per unit: `seed_staging_pool_accounts` (identity:
three verified accounts, profiles, the parent link; never staff) then
`seed_staging_pool_lessons` (scheduling: subjects, availability, the fixture subscription,
the match, the slot and four lessons in time-bound states). Module commands re-check
staging, take the password only as a Django hash through a stealth option with no flag, and
touch only the named units' pool addresses. Billing carries the one widened guard
(`grant_dev_subscription`, see `billing.md`).

Not covered: scheduled runs (a `ship.sh` flag is deferred), staff accounts, pruning a
finished unit's accounts, and mail suppression for `.test` recipients (`ISSUES.md`).
