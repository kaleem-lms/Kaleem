---
name: rch-owasp-walkthrough-b
phase: B (exit criterion, roadmap line 607), run in the v1 programme (wave 5, sec stream)
modules: [identity, billing, scheduling, assessment, curriculum, content, messaging, notifications, engagement, analytics, platform]
status: draft
created: 2026-12-23
closed: null
---

## Goal

Review what is on the trunks today against the OWASP Top 10 (2025 edition), and leave behind two
things: a public ADR that records the scope, the method and the controls that were verified, and
tests that keep the access rules true for every route added later. The roadmap asks for this pass
at the Phase B exit (R10); this unit is that pass.

This is the owner's own application and the review is defensive. It reads code and tests only
throwaway stacks started on this machine. It never contacts staging, production or a third party,
and no code or data is sent to an outside scanner.

**Disclosure** (`rch-d-security-disclosure`): this repository is public. This spec, the plan, the
ADR, commit messages and code comments describe controls only. Every finding, open or fixed, goes
to the private record, and the hand-back gives a count per severity and one neutral line each.

Grounded in backend `93622c5`, dashboard `652363f`, marketing `53bf499`, infra `1273c42`.

## Scope

The unit was named for Phase B; the owner widened it to everything on the trunks.

| Area | What is reviewed |
| --- | --- |
| Object-level access | 181 module routes under `/api/v1/`: 49 behind `IsStaff`, 11 public, the rest behind a session. 59 of the non-staff routes carry an id in the path; others take one in the query (`student`) or the body |
| Roles | adult student, minor, linked parent, unrelated parent, current teacher, former teacher, unrelated teacher, staff, signed out |
| Chats | direct and group chats, attachments, reports, suspensions, the inbox relay's ticket |
| Resources | library, assignment, signed downloads, reports and takedown, profile photo, application documents |
| Links and tokens | parent invite, set-password and reset, email verification, unsubscribe, room and signaling tokens |
| Session and CSRF | cookies, CORS and CSRF across the `app-` and `api-` subdomains, sign-in, sign-out, password change |
| Payments | the webhook, checkout settle, payout runs |
| Personal data | export and erasure in every module, the staff-read trail |
| Configuration | production settings, response headers on the three surfaces, compose and nginx files, the CI scanners |

### Categories

| 2025 category | Main evidence |
| --- | --- |
| A01 Broken Access Control | the two test files below, plus a read of every id-taking service; server-side requests to a caller-chosen address |
| A02 Security Misconfiguration | production settings, headers from the real nginx images, compose files |
| A03 Software Supply Chain Failures | the `security`, `image-scan` and `sast` CI jobs, lockfiles, image and action pins |
| A04 Cryptographic Failures | password hashing, token generation and expiry, transport settings, signed file addresses |
| A05 Injection | raw SQL, templates and email, headers and file names, rendered user text, `href` schemes, log lines |
| A06 Insecure Design | the rules for minors and parents, limits (ADR-0080), races on one-time actions |
| A07 Authentication Failures | sign-in, sessions, reset and invite links, account enumeration |
| A08 Software or Data Integrity Failures | webhook signature and replay, event-bus payloads, deserialisation |
| A09 Security Logging and Alerting Failures | the staff-read trail (ADR-0069), access logs (ADR-0053), account alerts |
| A10 Mishandling of Exceptional Conditions | cache outage, storage and email not configured, error bodies |

## Method

1. **Expected first.** For each route the expected answer per role is taken from the specs, ADRs
   and architecture docs, not from the code. A difference is a finding, never a changed expectation.
   Where no document states a rule, that is recorded too.
2. **Read** each id-taking path from the view to the query.
3. **Test** in the isolated backend gate, then probe a local stack in CI's topology (sibling
   subdomains, built dashboard, real nginx images, both WebSocket services) for what a unit test
   cannot see.
4. **Classify** each candidate as confirmed (reproduced), refuted (with the reason) or not
   testable here. Only a reproduced one gets a severity:

| Severity | Meaning |
| --- | --- |
| Critical | anyone can take over accounts, or read or change many people's data or money |
| High | a signed-in person reaches another person's private data or a child's, or gains a role |
| Medium | a control fails under a condition, or limited data is exposed |
| Low | hardening, with no direct effect alone |

## Fixes

- Fixed in this unit: a finding whose fix is small and changes no product behaviour. Failing test
  first, mutation-checked, neutral commit message, one commit per fix.
- Not fixed here: anything that needs a migration, an API change the dashboard notices, a new
  dependency, an infra or environment change, or a product decision. It is written up in the
  private record with a proposed fix, and the conductor decides.
- A Critical or High finding is reported to the conductor when it is confirmed, not at the end.
- No existing control, test, limit or floor is weakened or removed.

## What stays in the code

**`backend/tests/test_api_access_surface.py`** walks the resolved URLconf (the pattern of
`test_staff_reads_cover_every_staff_get.py`) and needs no per-route entry, so a new route is
covered the day it is added:

- signed out, every method of every route is refused, except a closed list of the 11 public views,
  each with its reason; the API docs views are checked with `API_DOCS_ADMIN_ONLY` on;
- signed in without `is_staff`, every method of every staff route is refused;
- with a session and no CSRF token, every unsafe method is refused, except the two callbacks
  recorded in ADR-0025 and ADR-0075.

**`backend/tests/test_object_access_matrix.py`** is a table of role by route for every non-staff
route that takes an id. Each refused write also asserts that nothing changed, and each refused read
that the body holds none of the owner's data. A completeness test fails when a route with an id in
its path is neither in the table nor named with the module test that covers it (for example
`messaging/tests/test_access_matrix.py`, which already covers the direct and group chats).

If a finding stays open, the tests that would show it are kept in the private record and no skipped,
expected-to-fail or missing case is committed that points at it. The completeness test then names
the route as covered by its module test only if that is true; otherwise the matrix waits for the fix.

## User flow, data model, API, frontend

None. No new screen, route, model or migration. A fix must not change what an allowed person sees.

## Module boundaries

Both test files live in the top-level `backend/tests/`, which already holds the cross-module tests.
No import contract changes.

## ADR

One, "OWASP Top 10 review" (0082 is the next free number; the conductor allocates it). It holds the
date, the commits reviewed, scope, method, the verified controls per category with the test or file
that proves each, and what was not covered. It also says that findings are handled privately, and
that a control's absence from the list says nothing either way. It never says "no findings" or
"complete" unless that is true. **It lands only after the fixes it relies on have deployed.**

## Out of scope

- Staging, production, DNS, cloud and payment accounts, and testing of any third party.
- The pre-launch pass (`rch-owasp-walkthrough-launch`): the deployed environment and whatever lands
  after the commits above.
- Load and denial-of-service testing. Limits are checked by their own tests.
- Social engineering, physical and device security; Safari and iOS (no Apple device).

## Test plan

- The two test files above, each mutation-checked: opening one staff view, removing one ownership
  check per module and exempting one view from CSRF must each turn them red.
- A regression test per fix, red with the fix reverted.
- Full `backend-gate.sh`; `dashboard-gate.sh` only if the dashboard changes.
- **e2e: none new.** The unit adds no user-facing behaviour; the existing suite covers the session
  and CSRF boundary, the headers and the role guards, and CI runs it on the landing PR. A fix in the
  dashboard adds its own check.

## Open questions

None. The owner answered the scope, the local-only rule, disclosure and the fix boundary. The
conductor approves this spec.
