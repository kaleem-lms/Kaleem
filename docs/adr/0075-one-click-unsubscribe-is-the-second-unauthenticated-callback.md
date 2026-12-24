---
number: 0075
title: One-click unsubscribe is the second unauthenticated callback
status: accepted
date: 2026-11-22
---

## Context

Gmail, Yahoo, Outlook.com and Apple Mail show their own "Unsubscribe" control for a
message that carries `List-Unsubscribe` and `List-Unsubscribe-Post: List-Unsubscribe=One-Click`
(RFC 8058). When a person uses it, the **provider's server** POSTs to the URL. There is no
browser, no session cookie and no CSRF token behind that request, and the POST body is fixed
by the RFC, so it cannot carry a credential. The URL itself has to.

`ntf-preferences` adds that URL for the notice emails. ADR-0025 says every unauthenticated
callback needs its own threat model and its own ADR, and that "CSRF exemption" is not a
general pattern. The Stripe webhook was the first. This is the second, and it is deliberately
much smaller: the credential can do one thing only.

It also puts a credential in a URL a server sees, which ADR-0053 §1 forbids for the
single-use links it covered. RFC 8058 leaves no alternative, so this ADR records a scoped
exception rather than an oversight.

## Decision

**1. One route, one view, nothing else exempt.**
`/api/v1/notifications/unsubscribe/` (mounted under `/api/v1/`, ADR-0029) is served by
`UnsubscribeView`, which carries `@method_decorator(csrf_exempt, name="dispatch")`,
`authentication_classes = []` and `permission_classes = [AllowAny]`. Its docstring says it is
exempt by design and must never be copied to a session-authenticated endpoint. The settings
endpoints in the same module keep session authentication and CSRF.

**2. The token is the credential, and it is narrow.** It is
`django.core.signing.dumps({"u": <user id>, "k": <kind key>}, salt="kaleem.notifications.unsubscribe")`:

- HMAC-SHA256 under `SECRET_KEY` and timestamped. `SECRET_KEY_FALLBACKS` keeps links working
  across a key rotation. A token minted for another purpose (another salt) is refused.
- It expires **90 days** after it is minted, matching the notification log's retention
  (`dec-retention-new-domains`): a link never outlives the record of having sent it.
- It can switch off **one kind's email channel for the one person it was minted for.** It
  cannot read anything, switch a channel back on, touch another kind or another person, or
  act on a mandatory kind. A link is never minted for a mandatory kind, and a link for a kind
  that has since become mandatory or been retired is a quiet no-op.
- It is signed, not encrypted. The user id and kind key are readable by whoever holds the
  email. The id is numeric and the email goes only to that person's own mailbox.
- Nothing stores it, so no table and no migration. Idempotence comes from
  `update_or_create` on the existing `NotificationPreference` row.

**3. Responses reveal nothing.** A bad, forged or expired token is 400
`unsubscribe_link_invalid`. Every other outcome (success, repeat, a retired kind, an erased or
inactive account) is 204 with the same empty body, so the endpoint does not say whether an
account exists. The view never reads `request.data`: whatever body a provider sends is
accepted and ignored. No throttle is added, because a request without a valid signature reads
and writes nothing, and checking a signature costs one HMAC.

**4. A GET never changes state.** Link scanners and mail previews fetch every URL in a message
(RFC 8058 §3.1). A GET answers `303 See Other` to `FRONTEND_URL/account`, with no token in the
new address, where the person can sign in and use the settings card.

**5. The token stays out of logs.** Because it rides in the URI (as the **query string**, which
keeps the path stable and loggable):

- gunicorn's access and error logs and the `django.request` logger record the path only
  (ADR-0053 §2), and the path holds no credential.
- Traefik keeps no request path (ADR-0053 §5).
- Error reports and sampled traces drop the query string. The Sentry Django integration copies
  a request's query string into events whatever `send_default_pii` says, so a `before_send` and
  a `before_send_transaction` hook in `kaleem.platform.access_log` remove `request.query_string`
  and any `?...` from `request.url`. The hooks ship in the same release as the first token.
- No log line in the unsubscribe code prints the token or the person, and tests assert both
  for a bad-token POST across all three loggers.

**6. The route is a published contract.** Mail already sent carries this path for 90 days. It
is never renamed or removed without a deprecation release that keeps the old path answering.

**7. Not configured is a safe state.** The link is built from `DJANGO_API_ORIGIN` (the API's
public origin, with `https://` required in production). Unset, notices go out **without** the
two headers, the footer link to the settings page (which carries no token) still works, and
the app logs one WARNING per process naming the variable and never a value. Setting it is part
of the final setup step.

**8. DKIM.** RFC 8058 requires the two headers to be covered by the sender's DKIM signature.
That is the mail provider's configuration, not code, and is checked with a real inbox at the
final setup step.

## Alternatives considered

- **An opaque random token stored in a table.** It can be revoked individually and carries no
  readable payload. It costs a migration and a table, a lookup on a route anyone can call, and
  retention and erasure work for the table. The signed token has the same narrow power and
  needs none of that. If the readable payload becomes a concern, this is the fallback.
- **The token in the path** (`/unsubscribe/<token>/`). Every access log and error line records
  the path, so the credential would be logged at every layer ADR-0053 made path-only. The
  query string is the one part those layers already drop.
- **The token in the POST body.** RFC 8058 fixes the body to `List-Unsubscribe=One-Click`; a
  provider will not send anything else.
- **Requiring a session and sending a GET to a sign-in page only.** That is not one-click, and
  Gmail and Yahoo require one-click for bulk senders.
- **A throttle on the route.** A forged request does nothing and costs one HMAC. A throttle
  would only let one noisy source make real providers' POSTs fail.

## Consequences

**Positive:**
- A person can leave a kind from their mail client in one action, which the large providers
  require of bulk senders.
- The exemption is one route and one view, and the credential can only do a small, reversible
  thing: the person turns the email back on from the settings card.

**Costs and risks:**
- Anyone holding the email can unsubscribe that person from that kind's email. That is
  inherent to one-click unsubscribe, is reversible, and cannot touch mandatory notices.
- A leaked `SECRET_KEY` forges these tokens along with everything else it signs. The key is
  already treated as the most sensitive setting.
- A Sentry SDK upgrade could rename the event keys the scrub reads. A test builds events
  through the real SDK to catch that.
- Reviewers treat `csrf_exempt` anywhere outside this view and the Stripe webhook as a red
  flag.

## Note, 2026-12-24

`lb-error-tracking` replaced the query-string scrub with an allowlist: an error report is a new
event that holds no URL, query string, header or body at all, and no transaction is sent
(`kaleem/platform/error_events.py`, tested in `test_error_events.py`). The control this ADR asks
for holds by construction.
