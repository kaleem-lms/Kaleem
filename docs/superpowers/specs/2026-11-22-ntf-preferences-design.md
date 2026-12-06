---
name: ntf-preferences
phase: v1 (wave 4, notifications stream)
modules: [notifications, account (dashboard)]
status: approved
approved: 2026-11-22
created: 2026-11-22
closed: null
---

## Goal

`ntf-core` stores a person's per-kind, per-channel switches (`NotificationPreference`, with
`get_preferences` and `set_preference` in `kaleem/notifications/preferences.py`), but
nothing exposes them. `ntf-email-foundation` can put `List-Unsubscribe` headers on a notice
(`render_email(..., list_unsubscribe=ListUnsubscribe(url, one_click=...))`), but no caller
passes one. This unit adds:

- a **notification settings card on `/account`**: one row per kind, one switch per
  channel the kind uses, with mandatory kinds shown as locked on;
- **RFC 8058 one-click unsubscribe** under `/api/v1/`: a signed, expiring link in the
  `List-Unsubscribe` header of every non-mandatory email notice. A POST to it switches off
  that kind's email for that person. It is idempotent, and the token never reaches a log.

**Decisions it rests on, all answered:**

- `D-ntf-channels`: email, in-app and push (owner, 2026-10-25).
- `D-ntf-mandatory-kinds`: security, payment and cancellation notices are locked on, on
  every channel. A producer marks its kind `mandatory=True`.
- The owner's instruction for this unit: `List-Unsubscribe` headers use this unit's signed
  URL, and a mandatory kind never gets one.
- `dec-retention-new-domains`: the notification log is kept for 90 days. The link's
  lifetime is set to match it (see API delta).

**Two questions for the owner** (children's data, `dec-spec-approval`). **Answered 2026-11-22,
both with the recommendation:** Q1 (a) and Q2 (a). The spec is built for those answers.
"Open questions" records what the other options would have changed.

- **Q1. What can a child switch off?** Recommended: exactly what anyone can. Mandatory kinds
  are locked for everyone, and a child's other switches work like an adult's.
- **Q2. Does a parent control a child's switches?** Recommended: not in v1. Each person
  sees and changes only their own switches. A parent who receives copies of a child's
  notices (`D-ntf-parent-recipients`, decided per producer) controls those copies with the
  parent's own switches.

## User flow

**Settings card (every signed-in role, staff included, on `/account`):**

1. The card "Notifications" lists every registered kind by its title, in the reader's
   language. Under each title there is one checkbox per channel the kind uses: "In the
   app", "Email" and, only for a kind that lists push, "Push".
2. A mandatory kind has no checkboxes. Each of its channels shows the text "Always on", and
   the card explains once: "Security, payment and cancellation notices can't be turned
   off."
3. The person changes checkboxes, then presses "Save". The change is sent in one request
   and applied all together or not at all. A success toast confirms it. On failure an
   inline error stays on the card, and the edits are kept so the person can try again.
4. A background refetch never overwrites unsaved edits (the C6 availability lesson).
5. States: loading (a spinner), error ("Couldn't load your notification settings." with
   "Try again"), empty ("There are no notifications to set up yet."), and success.

**The production card is empty until a producer lands.** No producer registers a kind on
`origin/main`. Local development and the e2e job see the DEBUG-only sample kinds (see Data
model delta).

**One-click unsubscribe (from a mail client):**

1. A non-mandatory email notice carries:
   - `List-Unsubscribe: <https://<api origin>/api/v1/notifications/unsubscribe/?token=…>`
   - `List-Unsubscribe-Post: List-Unsubscribe=One-Click`

   A mandatory notice carries neither header.
2. The mail client (Gmail, Yahoo, Outlook.com, Apple Mail) shows its own "Unsubscribe"
   control. When the person uses it, the provider POSTs to that URL.
3. The server checks the signature and the age, and switches that kind's **email** channel
   off for that person. It answers 204. The person's in-app channel and other kinds are
   unchanged.
4. A repeated POST changes nothing and answers 204.
5. A client that cannot POST opens the URL with GET. RFC 8058 forbids a GET from changing
   anything, because link scanners fetch every URL. So a GET answers `303 See Other` to
   `FRONTEND_URL/account`, with no token in the new location. There the person can sign in
   and use the card.

**The notice body** also gets one footer line for a non-mandatory kind: "To stop these
emails, change your notification settings:" followed by `FRONTEND_URL/account`. This link
carries no token. A mandatory notice gets no such line.

**Error cases:**

| Case | Response | State |
| --- | --- | --- |
| Token missing, malformed or forged | 400 `unsubscribe_link_invalid` | unchanged; INFO log, without the token |
| Token older than its lifetime | 400 `unsubscribe_link_invalid` | unchanged; INFO log says "expired" |
| Kind retired, or now mandatory, since the email was sent | 204 | unchanged; INFO log |
| Account erased or inactive | 204 | unchanged (the response does not reveal whether the account exists) |
| Card: a kind, channel or value refused by `set_preference` | 400 `validation_error` with `field` | nothing in the batch is saved |

## Data model delta

**None. No migration.** `NotificationPreference` (`ntf-core`'s `0001_initial`) already holds
the switches, and `notify()` already honours them. The token is stateless (signed), so no
table stores it.

**Sample kinds (DEBUG only).** `ntf-inapp-feed` registers `notifications.sample`
(in-app only) under `settings.DEBUG`. This unit adds two more, in the same place and under
the same rule, so the card and the unsubscribe flow can be tested before a producer exists:

- `notifications.sample_email`: channels in-app and email, switchable;
- `notifications.sample_locked`: channels in-app and email, `mandatory=True`.

Both have Arabic titles. Staging and production run with `DEBUG=False` and never register
them.

**Personal data (ADR-0023):**

- **What:** the person's own per-kind, per-channel switches. These are already declared and
  already covered by `notifications.records` export and erase (ADR-0048). Nothing new is
  stored. The token holds the user id and the kind key. It is signed, not encrypted, and it
  is sent only to that person's own mailbox.
- **Why:** to respect the person's choice of what reaches them, and to meet RFC 8058 for
  bulk-mail delivery.
- **How long:** switches last as long as the account and are removed by the erase hook. A
  token expires 90 days after it is minted.
- **Who sees it:** the person. The mail provider sees the token as part of the message it
  delivers. No staff view. A parent does not see a child's switches (Q2).

**Expand/contract.** No schema change. All endpoints are new and additive. The previous
dashboard bundle never calls them. If the new bundle meets the previous backend during the
blue-green window, the card gets a 404 and shows its error state. Once a token-bearing
email has been sent, the unsubscribe route must keep working, so it is never removed or
renamed without a deprecation release.

## API delta

All routes are mounted in `kaleem/notifications/api/urls.py`, which is already under
`/api/v1/notifications/` (ADR-0029).

| Method | Path | Auth | Body | Response |
| --- | --- | --- | --- | --- |
| GET | `notifications/preferences/` | session | (none) | `{"results": [Row]}`, ordered by kind key |
| PUT | `notifications/preferences/` | session + CSRF | `{"changes": [{kind, channel, enabled}]}`, 1–100 items | 200, the full `{"results": [Row]}` after the change |
| POST | `notifications/unsubscribe/?token=…` | the token (no session, no CSRF) | ignored (RFC 8058 sends `List-Unsubscribe=One-Click`) | 204 |
| GET | `notifications/unsubscribe/?token=…` | none | (none) | 303 to `FRONTEND_URL/account`; never changes state |

`Row` is `{kind, title, mandatory, channels: [{channel, enabled}]}`. It is grouped from
`get_preferences(user_id)`. `title` is `str(kind.title)` in the request's language (the API
text contract, ADR-0058). Channels are sorted.

**PUT errors**, each with `error_code`:

- 400 `validation_error`, `field="changes"`: the body is not an object, `changes` is
  missing or not a list, it is empty or holds more than 100 items, or an item is not an
  object.
- 400 `validation_error`, `field="kind"`, `"channel"` or `"enabled"`: whatever
  `set_preference` raises, including a mandatory kind (`enabled`), plus a non-boolean
  `enabled`.

The batch runs in one `transaction.atomic()`, so the first refusal saves nothing.

**New services**, in `kaleem/notifications/unsubscribe.py` and re-exported from
`services.py`:

- `unsubscribe_url(user_id, kind) -> str | None` mints the link. It returns `None` when the
  kind is mandatory or unregistered, or when `settings.API_ORIGIN` is blank. The token is
  `django.core.signing.dumps({"u": user_id, "k": kind}, salt="kaleem.notifications.unsubscribe")`
  (HMAC-SHA256 under `SECRET_KEY`, timestamped). `SECRET_KEY_FALLBACKS` keeps working
  across a key rotation.
- `unsubscribe(token, *, now=None) -> bool` checks `max_age = UNSUBSCRIBE_MAX_AGE`
  (90 days). It raises `InvalidUnsubscribeLink`, a `KaleemError` with code
  `unsubscribe_link_invalid` (mapped to 400 by the shared handler), for a bad or expired
  token. Otherwise it calls `set_preference(user_id, kind, "email", enabled=False)` for an
  active user and a registered, switchable kind. It returns whether a switch was written.
  `update_or_create` makes it idempotent.
- `set_preferences(user_id, changes)` applies the card's batch atomically.

**The unauthenticated callback** (ADR-0025 requires an ADR per callback; this unit writes
it, number from the conductor). `UnsubscribeView` has `authentication_classes = []`,
`permission_classes = [AllowAny]` and `csrf_exempt`, with the same inline warning as
`StripeWebhookView`. The signed token authenticates the request. It can do one thing only:
switch off one switchable kind's email for one person, the person the email was sent to.
The view never reads `request.data`, so any body is accepted. No throttle: a request
without a valid signature reads and writes nothing, and checking a signature costs one HMAC.

**Keeping the token out of logs.** RFC 8058 fixes the POST body, so the credential has to
ride in the URI. That is a recorded exception to ADR-0053 §1, made by the new ADR. The
token goes in the **query string**:

- gunicorn's access and error logs and the `django.request` logger record the path only
  (ADR-0053 §2). The path `/api/v1/notifications/unsubscribe/` holds no credential.
- Traefik keeps no request path (ADR-0053 §5).
- Error reports and sampled traces drop the query string: a Sentry `before_send` and
  `before_send_transaction` hook in `kaleem.platform.access_log` removes
  `request.query_string` and any `?…` from `request.url`. It ships in the same release as
  the first token.
- No log line in this unit prints the token, and a test asserts that.

**Settings:**

- `API_ORIGIN = env("DJANGO_API_ORIGIN", default="")`. This is the API's public origin,
  such as `https://api.kaleem.academy`, with no path.
  - `local.py` defaults it to `http://api.kaleem.localhost`.
  - The CI e2e job sets `DJANGO_API_ORIGIN: http://api.kaleem.localhost:8000`.
  - In production, a blank value, or one that is not `https://`, means "not configured".
    Notices then go out without the two headers, and `NotificationsConfig.ready()` logs one
    WARNING per process. That WARNING names the variable, never a value. The deploy is not
    stopped. This is the owner's rule that setup comes in one final step (`hg-vps-env`).
- `send_delivery` (from `ntf-email-foundation`) passes
  `list_unsubscribe=ListUnsubscribe(url, one_click=True)` when `unsubscribe_url(...)`
  returns a URL. The footer line follows the same condition.

## Frontend

- **Route:** `/_authed/account`, every role. There is no new route. The route loader adds
  `loadNamespace("notifications")`. That namespace is lazy and comes from `ntf-inapp-feed`.
- **`src/features/notifications/`:**
  - `api.ts` gains `preferences()` and `savePreferences(changes)`;
  - `schemas.ts` gains the `PreferenceRow` type (types only, like the rest of this feature:
    the API is the contract and the bell's lazy chunk carries no zod);
  - `queries.ts` gains `usePreferences()` (key `["notifications","preferences"]`) and
    `useSavePreferences()`, which writes the PUT's response into the cache;
  - `components/NotificationPreferencesCard.tsx`.
- **Card:** one `<fieldset>` per kind. The `<legend>` is the kind's title. Inside it is one
  `Checkbox` with a visible `Label` per channel. A mandatory kind renders its channels as
  plain text with "Always on" instead of controls, so no disabled control has to meet
  contrast or be explained to a screen reader.
  - The save button is `SubmitButton`, enabled only when something changed.
  - The layout uses logical properties only and is one column below `sm`, so it fits 320px.
  - All targets are at least 24×24 (the checkbox's pseudo-element), as the target-size
    gate requires.
- **Copy:** `locales/{en,ar}/notifications.json` gains a `preferences.*` block and the
  channel names. The Arabic is reviewed under `hg-arabic-review`.
- **Bundle:** the card lives in the `/account` route chunk, which is lazy. The allowance is
  at most **3,000 bytes** of initial JS. The build's `initial JS:` line is recorded before
  and after.
- "Done" means it is built, deployed to staging and verified in the browser (the protocol's
  step 11).

## Module boundaries

- `notifications` owns everything here. It calls `identity.services.get_user`, an edge it
  already has, and `kaleem.platform`. No new import-linter edge, no producer import, no
  event.
- `platform` gains only the Sentry scrub function in `access_log.py`. It still imports no
  business module.
- In the dashboard, `/account` imports `features/notifications`. That is the same direction
  as the other feature cards it already shows.

## Out of scope

- Any concrete kind and its producer (the producer units). The push sender
  (`ISSUES.md` follow-up). A push switch is shown only for a kind that lists push.
- A public, token-based unsubscribe page in the dashboard. A GET sends the person to the
  card instead.
- A parent editing a child's switches (Q2, recommended answer).
- Digest or quiet-hours settings, and a per-channel "switch off everything" control.
- DKIM signing of the two headers, which RFC 8058 requires of the sender's domain. That is
  the mail provider's configuration in the final setup step (`lb-prod-*`). The unit's
  staging check reports whether the headers survive delivery.
- `mailto:` unsubscribe.

## Test plan

**Backend:**

- **Token:** a minted link round-trips; a tampered token, a token under another salt and a
  payload of the wrong shape each raise `InvalidUnsubscribeLink`; a token older than 90
  days is refused (fixed `now`); no link is minted for a mandatory kind, an unregistered
  kind or a blank `API_ORIGIN`.
- **Unsubscribe service:** it switches off email only (in-app is untouched); a second call
  writes no second row; a retired, now-mandatory or erased-account case is a no-op that
  returns `False`.
- **Unsubscribe view:**
  - a POST with no session and `enforce_csrf_checks=True` gives 204 and the switch is off;
  - a POST with a form body `List-Unsubscribe=One-Click`, with a JSON body and with an
    empty body each give 204;
  - a bad token gives 400 `unsubscribe_link_invalid`;
  - a GET gives 303 to `FRONTEND_URL/account` with no `token` in `Location`, and the
    switch stays on.
- **Logs:** capture the `gunicorn` access line (through the real `gunicorn.conf.py`), the
  `django.request` 400 line and this module's INFO line for a bad-token POST. None contains
  the token.
- **Sentry scrub:** an event and a transaction with `query_string` and `?token=` in `url`
  come back with neither; an event without `request` is unchanged.
- **Preferences API:**
  - GET groups rows by kind and shows a mandatory kind as enabled;
  - PUT applies a batch, and the GET after it shows the change;
  - a mandatory item, an unknown kind or channel, a non-boolean `enabled`, an empty
    list and 101 items are each refused with the correct `field`, and **nothing** in the
    batch is saved;
  - PUT without CSRF is refused (403), and without a session gives 403
    `not_authenticated`.
- **Email adapter:** a non-mandatory notice has both headers and the footer line; a
  mandatory one has neither; a blank `API_ORIGIN` gives neither header but keeps the footer
  line; the header URL, POSTed back, switches the kind off.
- **Settings:** production with a blank or `http://` `API_ORIGIN` counts as not
  configured, and `ready()` logs the WARNING once without the value.
- **Sample kinds:** registered only under DEBUG; titles have Arabic entries
  (`test_translation_catalogs.py`).

**Dashboard (vitest):** the four states; a mandatory kind renders no checkbox; Save is
disabled until something changes; a save sends only the changed items; a failed save keeps
the edits and shows the error; a refetch with **different** data does not overwrite an
unsaved edit (mutation-checked, the C6 lesson); RTL rendering.

**e2e** (`dashboard/e2e/notification-preferences.spec.ts`), with two new accounts seeded by
`seed_e2e` and a new `seed_e2e_notification_preferences` (appended to
`config/e2e_seeds.txt`). Time budget: ≤ 25 s.

1. **An opt-out persists.** Sign in as the preferences account, untick "Email" under the
   sample notice, Save, reload: it is still unticked. The locked kind shows "Always on" and
   has no checkbox.
2. **The mailpit unsubscribe link works.** The seed sends `sample_email` and `sample_locked`
   to the unsubscribe account (through the real worker and SMTP into mailpit).
   - The spec reads the `sample_email` message's headers from mailpit: both headers are
     present.
   - It POSTs `List-Unsubscribe=One-Click` to the URL with a cookie-less request context,
     as a mail provider would, and gets 204.
   - Then it signs in, and the card shows that kind's email unticked and its in-app box
     still ticked.
   - The `sample_locked` message has no `List-Unsubscribe` header.

`e2e/support/inbox.ts` gains `waitForMailHeaders`, which reads
`GET /api/v1/message/{ID}/headers`. That endpoint is checked against the pinned mailpit
v1.30.1. The existing `reflow`, `touch-targets` and `arabic-sweep` sweeps already visit
`/account`. Under DEBUG they now see a populated card.

**Not covered, and why:**

- The real providers' unsubscribe UI (Gmail, Yahoo, Outlook.com, Apple Mail) and DKIM.
  That is a staging check with a real inbox, owed at the final setup step.
- Safari and iOS, which this project cannot test.

## Open questions

None open. The owner approved this spec on 2026-11-22 and chose **Q1 (a)** and **Q2 (a)**.
The two questions and the options not taken, for the record:

- **Q1. What can a child switch off?**
  - **(a) The same as anyone** (recommended, and what this spec builds).
  - (b) A child cannot switch off lesson kinds (booking, reminders). Each producer would
    then mark those kinds "locked for students who have a parent". That means one new
    `Kind` flag and an `identity.services.get_parent_user_ids` check in `notify()` and
    `set_preference`. It adds about half a day.
- **Q2. Does a parent control a child's switches?**
  - **(a) No, in v1** (recommended, and what this spec builds).
  - (b) Yes, read and change. BR-06 says a parent "can fully manage any child's account".
    Under (b), `GET/PUT notifications/preferences/?student=<user id>` would be authorised
    by `identity.services.is_parent_of`, and `ChildrenCard` would gain a "Notifications"
    action opening the same card in a dialog. That is one more e2e flow and about one day.
    The unit stays size M.

The ADR for the unauthenticated callback is ADR-0075 (allocated by the conductor).

## Implementation notes

What the build found, for the record (2026-11-22):

- **The header was being RFC 2047-encoded.** Python folds an unstructured header over 78
  columns, and a URL has no whitespace to fold at, so the whole value came out as
  `=?utf-8?q?=3Chttp...`, which no mail provider reads as a URL. The unit tests read the
  header before serialisation and could not see it; the e2e read it out of mailpit and did.
  `kaleem/platform/email.py` now writes `List-Unsubscribe` verbatim on one line
  (`_UnfoldedHeader`), and `ListUnsubscribe` refuses a URL over 900 characters, which is
  inside RFC 5322's limit with room to spare. Small and platform-side, so it is in this unit
  rather than a follow-up.
- **The card holds edits as overrides of the server's rows**, not a copy an effect must
  remember not to reset. A refetch with different data therefore cannot overwrite an unsaved
  edit; the unit test mutation-checks it by adding the reset effect.
- **Initial JS grew by 58 bytes** (551,308 to 551,366 raw), against the 3,000-byte allowance.

