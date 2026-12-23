---
spec: docs/superpowers/specs/2026-12-23-rch-owasp-walkthrough-b-design.md
status: draft
---

Branch `feat/rch-owasp-walkthrough-b` in backend and meta (dashboard, marketing or infra only if a
fix needs it). No migration, no dependency, no floor edit. The private record is
`_ops/private/rch-owasp-walkthrough-b.md` (mode 600): every candidate, reproduction and refutation
goes there and nowhere else. Commit messages and comments describe the control only.

## Steps

### Prepare

0. [ ] Create `backend-rch-owasp-walkthrough-b` (runbook section 1). Record the reviewed commits. If
   a trunk has moved, read what landed and review it too.
1. [ ] Expected access table: for each of the 59 non-staff routes with an id in the path, and each
   route that takes one in the query or body, write the expected answer per role from the specs,
   ADRs and `docs/architecture/*.md`. Do this before reading the services. List rules no document
   states.

### Access tests (backend)

2. [ ] **`tests/test_api_access_surface.py`.** Reuse the URLconf walk; build a URL per route by
   filling converters with an unused id. Tests:
   - `test_signed_out_is_refused_everywhere_but_the_public_list` (401 or 403, every method);
   - `test_the_public_list_is_exact` (11 views, each still public, each with a reason);
   - `test_api_docs_are_staff_only_when_the_setting_is_on`;
   - `test_a_person_without_is_staff_is_refused_on_every_staff_route` (student, parent, teacher;
     403 `permission_denied`, never 404 or 400: the refusal comes before the lookup);
   - `test_every_unsafe_method_needs_the_csrf_token` (`APIClient(enforce_csrf_checks=True)` with a
     real session; the refusal must be the CSRF one), with the two ADR-listed exemptions;
   - `test_the_walk_finds_the_routes` (known views per module, and at least 170 routes), so an empty
     walk cannot pass.
3. [ ] **`tests/test_object_access_matrix.py`, fixture.** One `world`: an adult student, a minor and
   the linked parent, an unrelated parent with a child, current, former and unrelated teachers,
   staff, and one object of each kind (lesson, report, rating, course, unit, lesson text, file and
   link resource, chat, group, notification, email address, weekly time, match offer, payout month),
   each holding a marker string. Build rows through the modules' services or existing test helpers.
4. [ ] **Matrix, part 1:** identity, engagement, notifications, billing (14 routes).
5. [ ] **Matrix, part 2:** scheduling and assessment (13 routes), plus the `student` query on
   availability, slot options, weekly times, sessions, quota and reports.
6. [ ] **Matrix, part 3:** curriculum and content (23 routes), including ids in the body (students to
   assign or withdraw, a resource on a lesson) and mixed ids (a resource of one owner under a
   student or lesson of another).
7. [ ] **Matrix, part 4:** messaging (9 routes): name `test_access_matrix.py` where it covers a
   route and add what it does not: a message id from another chat, members named by id, starting a
   chat with someone unlinked, own reports, a removed member.
8. [ ] `test_every_route_with_an_id_is_in_the_matrix_or_names_its_test` (the named file must exist),
   and the same for a stale entry.
9. [ ] Mutation-check steps 2 to 8: one staff permission opened, one CSRF exemption added, one
   ownership check removed per module. Each must go red; note the failure line.

A red case that is a real finding: record it privately, then follow "Fixes". Never edit the expected
value to match.

### Review by area (read, then a focused test for each doubt)

10. [ ] **Links and tokens:** entropy, expiry, single use and two uses at once, binding to one
    person and purpose, invalidation after use or password change, not in logs or `Referer`; that
    the account answers do not reveal whether an address exists.
11. [ ] **Session and CSRF:** session change at sign-in, end at sign-out, other sessions after a
    password change, reset and erasure; cookie flags; trusted and allowed origins; safe methods that
    write.
12. [ ] **Uploads and files:** type by content, size and pixel caps, names, disposition, signed
    address lifetime, access after unassign, takedown, removal from a group and account erasure;
    application documents.
13. [ ] **Payments:** signature over the raw body, replay and order, mapping of an event to a person,
    checkout settle with someone else's session id, payout state changes, teacher reads.
14. [ ] **Export, erasure, staff reads:** nothing about another person in an export, nothing left
    readable after erasure, sessions and pending links ended, staff writes recorded.
15. [ ] **Real-time:** room, signaling and inbox tickets: signature, expiry, audience, room and role
    binding, message size and shape, re-check when access ends.
16. [ ] **Injection and output:** raw SQL, `format_html` and `mark_safe`, email templates, header and
    file-name values, `href` schemes for shared links, log lines, PDF rendering of names.
17. [ ] **Configuration and supply chain:** production settings (`check --deploy` with dummy values),
    nginx and compose files, published ports, workflow permissions and pins, what each scanner
    covers and does not.
18. [ ] **Failure handling:** cache, storage, email and provider outages for each control that
    depends on one; error bodies with `DEBUG` off.

### Local stack

19. [ ] Start CI's topology in one e2e slot (runbook section 2, the `_shim` settings, `seed_e2e_all`,
    bound to loopback only), with the dashboard and marketing served by their real nginx images.
    Probe with scripts kept in the scratchpad: cookie scope and flags, CORS preflight and foreign
    origins, CSRF across the subdomains, headers on pages, assets, errors and files, WebSocket
    handshakes, and each confirmed finding end to end. Stop only the containers this unit started.

### Fixes

20. [ ] Per small finding: failing test, fix, green, mutation check, one commit
    (`fix(<module>): <the control as it now is>`). Re-read the diff for wording. A larger one:
    write it in the private record with severity, reproduction, proposed fix and size, and stop on
    it. A Critical or High one is reported to the conductor at once.

### Close

21. [ ] Full `backend-gate.sh`, then `gitleaks-range.sh`; the dashboard gate if it changed.
22. [ ] Write the ADR (number from the conductor) from the verified evidence only. Update
    `docs/architecture/platform.md` with the two test files and how to add a route to the matrix.
    **Two landings:** the backend pin first; the ADR and architecture text in a second meta PR after
    that deploy, so keep them in their own commit, marked "hold until deployed" in the hand-back.
23. [ ] Hand back: count per severity and one neutral line each; the private record's path; the D3
    row (e2e none, what the two files prove and do not); the journal line; the commits reviewed.

## Risks

- **The public record says too much.** The tests and the ADR are checked line by line: would this
  tell a reader where to look before a fix is live? If yes, it moves to the private record.
- **The matrix passes for the wrong reason** (a 404 because the fixture is wrong). Every refused
  case is paired with an allowed role on the same object, and the mutation checks cover each module.
- **Volume.** Tables, not a test per case. Target under 60 s locally for both files; CI splits the
  suite across shards. If time runs short, access, uploads, links and payments come before
  steps 16 to 18, and the ADR names what was not reached.
- **Undocumented rules.** The current behaviour is not assumed correct. A question that only the
  owner can answer is escalated through the private record.
- **Trunks move during the review.** The ADR names the commits; the launch pass covers the rest.

## Verification

Steps 2 to 8 by their mutation checks, steps 10 to 19 by a private entry per item (confirmed,
refuted with the reason, or not testable here), fixes by their red-then-green tests, and the whole
by the full gate and CI on the landing PR. Blue-green: tests and small fixes only, no schema, task
or API change, so both versions run side by side. D9: no screen changes, so there is no
click-through beyond CI's e2e run.
