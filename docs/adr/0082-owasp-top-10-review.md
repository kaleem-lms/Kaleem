---
number: 0082
title: OWASP Top 10 review
status: accepted
date: 2026-12-23
approval: spec approval by the conductor (dec-spec-approval)
related: ADR-0025 and ADR-0075 (the two CSRF exemptions), ADR-0030 (scanning gates), ADR-0053 (access logs), ADR-0067 (cache outage), ADR-0069 (staff reads), ADR-0080 (rate limits), and the decision `rch-d-security-disclosure`
---

## Context

The roadmap asks for an OWASP Top 10 pass at the Phase B exit (R10). The owner widened it to
everything on the trunks. This ADR is the public record: what was reviewed, how, and which
controls were verified, each with the test or file that shows it.

Findings are handled privately. This record lists controls that were checked and hold. A control
that is not listed here is neither confirmed nor denied by its absence.

The review is defensive and of the project's own application. Spec:
`docs/superpowers/specs/2026-12-23-rch-owasp-walkthrough-b-design.md`.

## What was reviewed

Trunks on 2026-12-23: backend `93622c5`, dashboard `652363f`, marketing `53bf499`, infra
`1273c42`. The OWASP Top 10, 2025 edition.

## Method

1. For every route under `/api/v1/` that names an object, the expected answer for each role was
   taken from the specs, ADRs and architecture docs before the code was trusted.
2. Each such path was read from the view to the query, and the other areas (sign-in and links,
   uploads, payments, personal data, real-time, output, configuration, failure handling) by
   reading and by focused tests.
3. Tests ran in the isolated backend gate. A throwaway stack on one machine, bound to loopback,
   with production settings, both WebSocket services and both nginx images, was probed for what
   a unit test cannot see.
4. No staging or production system, no third party and no outside scanner was used.

Roles: an under-18 student, their sibling, their parent, an unrelated adult student and that
student's parent, the current teacher, a former teacher, an unrelated teacher, staff, and a
signed-out caller.

## Verified controls

Test paths are in the backend repository unless another repository is named.

### A01 Broken Access Control

- Signed out, every method of every route is refused apart from a closed list of public views;
  without `is_staff`, every staff route is refused before anything is looked up; a signed-in
  write needs the CSRF token, apart from the two signed server callbacks. These walk the
  URLconf, so a new route is covered the day it is mounted
  (`tests/test_api_access_surface.py`).
- Role by role, for every non-staff route with an id in its path and the routes that name a
  student or a person in the query or body: the refusal, that no owner text is returned and that
  no row changes (`tests/test_object_access_matrix.py`). A new route with an id fails the suite
  until it has a case.
- Chats and groups, including the age boundary
  (`kaleem/messaging/tests/test_access_matrix.py`, `test_policy.py`).

### A02 Security Misconfiguration

- `manage.py check --deploy` is clean under production settings, one documented silence
  (`tests/settings/test_check_deploy.py`).
- Response headers on the API (`tests/settings/test_security_headers.py`) and on the dashboard
  (`dashboard/e2e/security-headers.spec.ts`).
- Cookies are `Secure`, `SameSite=Lax`, the session one `HttpOnly`, on the parent domain
  (`tests/settings/test_cookie_domain.py`).
- The API docs are staff-only when the setting is on (`tests/test_api_access_surface.py`).
- The production compose publishes only the listed ports
  (`.github/scripts/check-published-ports.sh`).

### A03 Software Supply Chain Failures

- Secret, dependency, image and static-analysis jobs gate merges (`.github/workflows/ci.yml`:
  `security`, `image-scan`, `sast`); dependencies are locked.

### A04 Cryptographic Failures

- Argon2 password hashing (`config/settings/base.py`).
- Room and inbox tickets are signed, expire and are bound to one room or purpose
  (`signaling/tests/test_tokens.py`, `inbox/tests/test_tokens.py`).
- Uploaded files are read through short-lived signed addresses
  (`kaleem/content/tests/test_storage.py`).

### A05 Injection

- A file's type is read from its bytes, images are re-encoded and download names cleaned
  (`kaleem/content/tests/test_sniff.py`, `test_images.py`, `test_naming.py`).
- Shared links are `http` or `https` only (`kaleem/content/tests/test_resource_services.py`).
- Email bodies are escaped in the HTML part (`kaleem/platform/tests/test_email_render.py`).
- A statement PDF can load its two bundled fonts and nothing else
  (`kaleem/billing/tests/test_statement_pdf.py`).

### A06 Insecure Design

- Sign-in, account and mail limits (ADR-0080; `kaleem/identity/tests/test_login_throttle.py`,
  `test_account_throttles.py`).
- An invite code makes one link, also under concurrent use
  (`tests/test_invite_accept_race.py`).
- A parent manages the sign-in only of a child they added, until the child is 18
  (`tests/test_object_access_matrix.py`, the sign-in rows; #421, after this review).
- One size limit for request bodies that are not uploads
  (`kaleem/platform/tests/test_request_body_limit.py`).

### A07 Authentication Failures

- The views a signed-out person posts to answer only a trusted origin
  (`tests/test_api_access_surface.py`).
- One password policy wherever a password is set
  (`kaleem/identity/tests/test_password_policy.py`).
- A confirmation key confirms only the address it was sent to
  (`kaleem/identity/tests/test_account_links.py`).
- Asking for a verification link again does not say whether the account exists
  (`kaleem/identity/tests/test_api_resend_verification.py`).

### A08 Software or Data Integrity Failures

- The payment webhook verifies the provider's signature over the raw body and applies an event
  once (`kaleem/billing/tests/test_stripe_provider.py`, `test_services_webhook.py`; ADR-0025).
- Tasks accept JSON only (`config/settings/base.py`).

### A09 Security Logging and Alerting Failures

- Every staff GET route under the API records who was read, or is listed with the reason it holds
  no personal data (`tests/test_staff_reads_cover_every_staff_get.py`; each route's own tests
  check whom it names).
- Logs hold no query string, credential path, address or header
  (`kaleem/platform/tests/test_access_log.py`, `test_gunicorn_logging.py`,
  `test_error_events.py`).

### A10 Mishandling of Exceptional Conditions

- During a cache outage the limits that guard a password or an email refuse
  (`kaleem/identity/tests/test_cache_outage.py`; ADR-0067).
- A configured form check is never skipped because its provider is down
  (`kaleem/platform/tests/test_captcha.py`).
- Domain errors map to fixed status codes with a stable `error_code`
  (`kaleem/platform/tests/test_drf.py`).

## Not covered

- Staging, production, DNS, cloud and payment accounts, and any third party.
- What lands after the commits above, and the deployed environment: both belong to the
  pre-launch pass (`rch-owasp-walkthrough-launch`).
- Load and denial-of-service testing, social engineering, physical and device security.
- Safari and iOS (no Apple device in this project).

## Consequences

- A new route is covered by the surface test with no entry; a new route with an id needs a case
  in the matrix.
- A new signed-out write view takes `TrustedOrigin` with `AllowAny`, or the surface test fails.
- A client must send an `Origin` the API trusts, or none, to sign in or use the other public
  account actions.
