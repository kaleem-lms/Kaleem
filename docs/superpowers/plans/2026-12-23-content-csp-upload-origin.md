---
spec: ../specs/2026-12-23-content-csp-upload-origin-design.md
status: draft
---

Branch `feat/content-csp-upload-origin` in dashboard, infra and meta. No backend change, no
migration, no dependency change. Steps 1 to 5 are independent of each other.

## Steps

### Dashboard

1. [x] **The hook.** In `docker/test-runtime-config.sh`, after the inbox block, with
   `UPLOADS=https://kaleem-test-uploads.s3.eu-central-1.amazonaws.com`:
   - `expect_csp`: an empty `KALEEM_UPLOADS_ORIGIN` gives `POLICY` unchanged. The existing cases,
     which do not set it, cover "unset"; do not edit their expected lines.
   - `expect_csp`: a value gives `POLICY` with `${UPLOADS}` once, after the API origin in
     `img-src`. The helper derives and checks the `/apply` line from the same expectation.
   - `refuses_env`: `http://`, a path, a trailing slash, a wildcard host (`https://*.example.test`),
     a semicolon, a comma, a space, a double quote, a dollar sign, a second line.

   See red, then edit `docker/40-kaleem-runtime-config.sh`: the header table, the variable,
   `check_optional`, one `img_origins` value used by both policies (built the way `socket_origins`
   is), and the `img-src` comment that says the store's origin is not known yet.
   Mutations, each red: drop the origin from `policy`; drop it from `apply_policy`; drop the
   `check_optional` line; add it to `connect-src`.
2. [x] **The comment guard.** `RateSessionDialog.test.tsx`, "keeps the stars but never fills in a
   comment somebody else wrote": give the fixture `comment: "Too fast"`; assert the box is empty
   and the text is nowhere in the document. No production change.
   Mutation: `row.rating?.comment ?? ""` turns it red (it is green today).
3. [x] **Focus.** Tests first:
   - `page-header.test.tsx`: with `headingRef` the `<h1>` can be focused from code; without it the
     `<h1>` has no `tabindex`.
   - `RateSessions.test.tsx`, "keeps the server's refusal on screen when the row it was about
     leaves the list": wait until the row's button is gone **before** pressing Cancel, or the
     opener takes the focus and the test proves nothing; then assert `fallbackFocus` has focus.
   - `RateSessions.test.tsx`, new: the same refusal with another row left puts focus on the
     section heading, which pins the order of the targets.
   - `ReportsSection.test.tsx`, new: the same path puts focus on the "Session reports" heading.

   Then `src/ui/page-header.tsx` (`headingRef`), `RateSessions.tsx` (required `fallbackFocus`, last
   in `returnFocusTo`; update the file's other render calls in tests), `ReportsSection.tsx`.
   Prototyped while planning: focus moved from `<body>` to the `<h1>`.
   Mutations, each red: remove the fallback in `RateSessions`; do not pass the ref in
   `ReportsSection`; put the fallback before the section heading.
4. [x] **The late refusal.** `realtime.test.tsx`, no production change:
   - "when it tries again", for a late 500 and a late 401: the first ticket hangs past
     `CONNECT_TIMEOUT_MS`, the second connects and is ready, then the first rejects. After a
     further minute the live socket is not closed, one socket was made and two tickets were asked.
   - "leaving the signed-in shell": a ticket that rejects with 500 after unmount asks for nothing.

   Mutation: remove the check in `catch` only; all three go red.

### Infra

5. [x] `scripts/test-deploy-lib.sh`: `compose_uploads_origin_is_optional_and_dashboard_only`, added
   to the `for c in` list (a case missing from that list never runs). It asserts that the
   `dashboard` block has `- KALEEM_UPLOADS_ORIGIN=${UPLOADS_ORIGIN:-}`, that no other service names
   it, that `UPLOADS_ORIGIN:?` appears nowhere, and that `.env.production.example` has it commented
   out only. See red, then edit `docker-compose.production.yml` and `.env.production.example`
   (format, "set it together with the four values above", and the signaling warning).
   Mutations, each red: `:?` in place of `:-`; the line moved to `marketing`.

### Meta

6. [x] Docs:
   - `docs/architecture/content.md` (the profile photo's policy paragraph and the "not covered"
     list), `docs/architecture/messaging.md` (the photo paragraph) and
     `docs/architecture/assessment.md` (where focus goes).
   - `docs/runbook/deploy.md`: a row for `UPLOADS_ORIGIN`. Unset means bucket photos do not draw
     once the policy is enforced; malformed means the dashboard does not start.
   - `ISSUES.md`: delete the "uploads bucket origin" entry; delete items (3) and (4) of
     "asm-ratings leftovers" and keep (1) and (2); add one line for the failed re-read (spec,
     "Out of scope"). The `connect()` guard has no entry.
7. [ ] For the conductor at landing: pin dashboard and infra together; setup checklist row 11 gets
   the name `UPLOADS_ORIGIN`; the D3 row "`content` — profile photo" changes "the bucket's origin in
   `img-src` (owed ...)" to "the live value of `UPLOADS_ORIGIN`".

## Risks

| Risk | Answer |
| --- | --- |
| The policy changes for a deploy that sets nothing | The existing exact-line cases stay unedited, plus the byte comparison below |
| A malformed value stops the dashboard | Deliberate, as for its neighbours. The example file gives the exact format, and nothing sets it in this unit |
| Either repo ships first | Harmless: an old image ignores the variable, and a new image treats it as unset |
| `PageHeader` is shared by every page | The prop is optional and additive; the test pins the unchanged markup. The conductor confirms no brand unit has it open |
| `ISSUES.md` conflict | `feat/phase-d-exit-review` edits the same bucket entry and adds one above it. Whoever lands second drops the bucket entry and keeps the other |

## Verification

- `sh docker/test-runtime-config.sh` in the dashboard worktree, with Docker available so the
  real-nginx cases run and are not skipped.
- **Byte-identical when unset:** run `origin/main`'s hook and the new one with the same variables
  (once with a report URI and an inbox URL, once without) and `cmp` both policy files.
- `_tools/dashboard-gate.sh <worktree>`, focused on each file during the loop, then the full gate.
- `infra/scripts/test-deploy-lib.sh` and the `check-shipsh-services.sh` step from `ci.yml`.
- `docker compose config --hash '*'` before and after the compose edit, on scratch copies with the
  example env file: only `dashboard` differs.
- No local e2e run. In CI the whole suite runs under the enforced policy with the variable unset,
  which also proves the unset case in a browser.
- After deploy: the dashboard's policy header on staging is the same as before the deploy.
- No coverage floor is edited here (dec-floor-ownership).
