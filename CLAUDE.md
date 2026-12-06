# CLAUDE.md — kaleem operating manual for AI agents

This file is auto-loaded at the start of every Claude Code session. It is the single source of truth for how to work on kaleem. Keep it short, factual, and up to date. For the full roadmap, see `docs/superpowers/specs/2026-04-11-rebuild-roadmap-design.md`.

## What kaleem is

An LMS for teaching non-Arabic speakers Islamic sciences (Quran, Tafsir, Arabic language). Users are students, parents, teachers, and admins. Parents pay monthly subscriptions, teachers deliver 1-on-1 and group sessions via video (Zoom in v1, custom WebRTC in v2), and both sides rate each other and exchange session reports.

**Status:** currently in a controlled rebuild. An older MVP exists under `kaleem/` (the Django project inside this repo) as a **read-only reference**. All new work goes into a fresh modular-monolith structure. Do not extend the old code; only read it to understand what a feature needs to do.

## The one document you must read

`docs/superpowers/specs/2026-04-11-rebuild-roadmap-design.md` is the full rebuild roadmap. It covers decisions, module map, phases, process, risks, and escape hatches. If anything in this file contradicts that spec, the spec wins.

## Current phase

See `STATE.md` for the current phase and active spec. At the time of this file's creation, the project is in **Phase 0 — Bootstrap**. Features do not exist yet. The work is infrastructure, CI, documentation, and the agent-friendly setup. Resist the urge to skip to feature work.

## The architecture in 30 seconds

- **Modular monolith** — Django project split into business modules (`identity`, `billing`, `scheduling`, `assessment`, `curriculum`, `content`, `messaging`, `notifications`, `engagement`, `analytics`) plus a cross-cutting `platform` module.
- **Module boundaries are enforced** by `import-linter`. No module may import another module's models. All inter-module calls go through `<module>/services.py`. Breaking this fails CI.
- **Identity:** single `User` from django-allauth, plus optional `StudentProfile` / `TeacherProfile` / `ParentProfile` tables as `OneToOne`. A person may have multiple profiles. `Admin` is `User.is_staff=True`.
- **Auth:** session cookies + real CSRF. Frontend (`app-`) and API (`api-`) are same-site subdomains sharing cookies via `Domain=.kaleem.academy; SameSite=Lax` (see ADR-0019). No JWT, no CSRF-exempt hacks.
- **Frontend:** React 19 + TanStack Router + TanStack Query + Tailwind + shadcn (authenticated dashboard). Astro for the marketing site (separate submodule).
- **Infra:** self-hosted VPSes, Docker Compose.
- **Repo:** meta repo with git submodules (`backend`, `dashboard`, `marketing`, `infra`). `docs/` lives in the meta repo.

## The process (D1–D11) — non-negotiable

1. **D1 Spec-before-code.** Every feature starts with a spec in `docs/superpowers/specs/YYYY-MM-DD-<name>.md`. No code without a committed spec.
2. **D2 Plan-before-code.** Anything > 1 day gets an implementation plan in `docs/superpowers/plans/` before coding.
3. **D3 Test-driven development.** Failing test first, then the code. Coverage is a
   **ratchet floor, enforced in CI today** — not the aspirational 100% (ADR-0026 amends
   ADR-0021). The floor may only go up; **lowering it requires an ADR**, so a
   coverage-dropping PR goes red rather than being quietly waved through.

   | Repo | Floor (line/branch) | Where it lives | Enforced |
   | --- | --- | --- | --- |
   | `backend` | 97.7 | `pyproject.toml` `[tool.coverage.report]` | ✅ |
   | `dashboard` | 96.73 lines / 93.28 branches / 88.84 functions | `vitest.config.ts` | ✅ |
   | `marketing` | 100 lines / 100 branches / 100 functions | `vitest.config.ts` | ✅ |

   100% line+branch remains the target; exclusions are per-line and justified, never
   blanket file/directory exclusions of business logic. Raising a floor is a normal part
   of any PR that lifts coverage — do it.

   **End-to-end tests: in force for every user-facing area that has shipped.** A Playwright
   harness exists as of 2026-09-03 (`dashboard/e2e/`, ADR-0027) and blocks merge in CI. It
   runs against a real build and a real Django server on sibling subdomains, so it proves
   the ADR-0019 cross-subdomain session cookie — the thing no unit test can reach — and,
   since 2026-09-04, CSRF on real mutations across that same boundary.

   | Area | e2e | Notes |
   | --- | --- | --- |
   | `identity` — auth | ✅ 6 flows | login gate, session, sign-out, `_authed` guard, verify-email, RTL |
   | `identity` — account/email | ✅ 3 flows | add/remove an alias, wrong-password refusal, role-conditional panels |
   | `identity` — account deletion | ✅ 1 flow | a wrong password changes nothing (the field error shows and a reload still shows `/account`); the right one ends the account, lands on `/login` with the "Your account was deleted." toast, and signing in again with the same credentials is refused by the real login endpoint ("Invalid credentials."). Runs on `e2e.erase@kaleem.test`, owned by `account-delete.spec.ts` alone and re-created by the next seed. **Not covered:** the alert email's delivery (CI has no inbox), the 409 `subscription_active` path (unit-tested, because a bug in an e2e flow there would erase a shared account), and what a teacher's or parent's erasure does to other people (unit-tested) |
   | `identity` — password policy | ✅ 2 flows | `e2e/password-policy.spec.ts`: `/register` with a common password is refused under the field (`aria-invalid`, the URL stays) in English, and in Arabic with Arabic script and no Latin letters, against the real server's validators. `validation-i18n` also asserts the 10-character minimum now. **Not covered by e2e:** only the register form is driven end to end; the other four new-password forms (add-child, set-child-password, change-password, reset and activation) are covered by backend per-endpoint tests only. Exact Arabic wording is Django's own (`hg-arabic-review`) |
   | `identity` — family | ✅ 3 flows | add a child, invite code, the non-parent empty state |
   | `scheduling` — availability | ✅ 8 flows | add/remove a range with a reload, end-before-start refused, a parent saving a child's range, and since 2026-11-08 **edit-before-load**: the child's availability read is held open and the card must show its loading status with no Add time/Save until it lands (the card used to render an empty, editable grid, and a quick edit on a slow network saved only the new range and wiped the saved hours). Mutation-checked: on the unfixed build it got 7 Add time buttons where 0 were expected, but only once it was anchored on the card's heading first; without the anchor the count passed on a page that had not drawn the card yet. Since C6: an unsaved edit surviving a refetch that brings back **different** data (identical data proves nothing — React Query structurally shares it, so the sync effect never re-runs either way), the navigation guard both ways, and copy-to-all's confirmation. The unsaved-edit flow needs a deliberate settle before asserting: `await refetch` only proves the response landed, and asserting immediately passed on a build with both guards reverted |
   | `curriculum` — subjects | ✅ 4 flows | teacher subjects, student interests, teacher gender, the parent empty state |
   | `content` — profile photo (cur-profile-photo) | ✅ 3 flows | as `e2e.photo.teacher`, which no other flow uses and which deletes a leftover photo first. **Upload:** a PNG through the card; the card's and the top bar's image both reach `naturalWidth > 0` and survive a reload. That proves the API-signed `/media/` address renders on a sibling subdomain **under the CSP CI enforces**: with the `img-src` change reverted it measured 0. **Remove:** initials, not an empty circle, in both places and after a reload (mutation-checked against the avatar defect it found). **Refuse:** an 11 MB file is refused by the browser with no `PUT` sent, and a PDF named `photo.png` is refused by the server (400) with its own message shown. **Not covered:** S3. CI stores on local disk, so the provider's signed URL, the bucket's origin in `img-src` (owed at the setup-and-deployment step) and the live bucket's emptiness after Remove are one staging check once the credentials exist; and no phone or Safari, which this project has no device for |
   | `curriculum` — course builder | ✅ 3 flows | `e2e/curriculum.spec.ts` as the seeded `teacher`, run serially: build a course (a unit and two lessons), see it after a reload, delete it; reorder a unit and a lesson with the move buttons, the order surviving a reload with the first item's Move up disabled, and the builder in Arabic at 320px with `dir=rtl`, no overflow and no axe violations; a whitespace-only title refused with no course created. The builder's text is the lazily loaded `curriculum` catalogue, so the flows also prove the route loader runs before render. `/curriculum` as teacher joins the Arabic and reflow sweeps; `/curriculum/$courseId` is not swept (flow 2 covers it). **Not covered:** the student view (later units) |
   | `content` — storage | ❌ by design | no user-facing behaviour: no endpoint and no page until the consumer units. Backend tests cover both modes (the S3 options and a signed URL built offline, the filesystem, and the not-configured backend answering 503 `storage_not_configured`), each mutation-checked. **Not verified against a real bucket:** credentials are deferred to the setup-and-deployment step, where `check_upload_storage --keep` and then `--existing <key>` across a real colour flip is the check |
   | `content` — resource library | ✅ 3 flows | an uploaded PDF is still listed after a reload and its signed download address serves the same bytes (read with `page.request`, not a browser download event, which is unreliable for a PDF in headless Chromium); a file whose contents are HTML but is named `.pdf`, and a PDF one byte over its 20 MB cap, are each refused with the server's own message and leave nothing listed after a reload; a link is added, renamed and filed under a category, then deleted, each read back after a reload, and focus lands on the list heading after the delete. Also the Resources link both ways in `shell.spec.ts` (teacher yes, parent no) and `/resources` in the Arabic and reflow sweeps. The first run caught a real defect no unit test could: the add-link dialog sent `category: null`, which the API refuses on create, and the unit test mocked the API. **Not proven:** that the real bucket's `attachment` disposition makes a browser save rather than show a file (CI stores on the local filesystem, and staging has no bucket until the credentials step, so a file upload there answers 503 and link create, edit and delete are the staging check), and the file picker on a phone (`hg-phone-pass`, deferred). The sweeps read the empty library (the seed empties it); a populated list in Arabic is a unit render only |
   | `scheduling` — matching | ✅ 3 flows | the student's searching state, a teacher accepting, and the offer gone after a reload |
   | `scheduling` — booking | ✅ 3 flows | generated sessions + quota, a refund visible after a reload, the teacher's view. The refund flow also asserts (C6) that a cancelled lesson **moves** to the past disclosure rather than ceasing to exist, and carries no controls there |
   | `scheduling` — booking for a child, two subjects | ✅ 3 flows | on accounts seeded by `seed_e2e_family_booking`: a parent claims a weekly time for their linked child; a student with two subjects books both on one shared quota; a parent saves an availability range for the child and still has it after a reload. Server-side only: a student cannot hold two subjects at the same weekly time (409), and only the student or their own parent can end a weekly time. **Not covered:** a parent setting a child's subject interests (a later unit) |
   | `scheduling`/`identity` — teacher no-show | ✅ 2 flows | (e2e/teacher-absence.spec.ts) flow 1: a family reports a missed lesson, staff uphold it with the credit remedy, and the teacher's pay is reversed, visible after a reload; flow 2: the rebook remedy puts the lesson under "Sessions to rebook". Each was mutation-checked against a build with its backend effect reverted (the pay reversal call removed; the rebook remedy leaving consumes_quota on). Covers the staff queue and decide dialog and the student/parent missed-lesson card in Chromium, plus the /staff and /staff/absence-reports Arabic and reflow sweeps. Not covered: a credit later spent in a renewed cycle (the renewal needs a billing clock, covered by backend tests and the nightly stripe-clock harness only), and the e2e was run locally before the final merge of origin/main and not re-run after it, so CI is the authority |
   | `scheduling` — parent schedule | ✅ 1 flow | a parent sees no Join control, in three ordered steps so it cannot pass vacuously: the booked student sees Join on these sessions, the guardian (`e2e.guardian`, linked by `seed_e2e` to `e2e.booked` only) sees that child's session rows, then the guardian sees zero Join controls. The control follows the server's `may_join`, not the viewer's role. **Not covered:** a parent opening `/sessions/<id>/room` directly (refused at service and API level only) |
   | `scheduling` — cross-zone display | ✅ 1 flow | a Cairo teacher and a London student load `/schedule` in contexts with different `timezoneId`s; for each shared upcoming lesson both the date in the Join/Cancel accessible name AND the card's own time block must equal what the same Chromium computes in-page for that viewer's zone (they use separate formatters, so both are asserted). Proves rendering of the API's UTC instant per browser zone. Does **not** prove a per-user profile zone (display follows the browser today) or how recurring slots are anchored across a DST change. Mutation-checked five ways; the no-`timezoneId` case only goes red on a UTC host |
   | `messaging` — core backend | ❌ by design | API only, with no client until the messaging dashboard unit, so there is no user-facing flow to drive. Covered by backend unit tests, a parametrized access matrix (every role x relation x age x assignment state) and mutation checks; the e2e row belongs to the dashboard unit that builds the UI |
   | `notifications` — core | ❌ by design | no user-facing behaviour: no endpoint, no UI and no producer yet. A `transaction=True` test runs two real threads through `notify()` with one dedupe key and asserts one notification, one delivery and one dispatch (red with the unique constraint removed); it stands in for a flow. Push is a channel with no sender yet, so push deliveries are recorded as failed, "not configured" (setup step). First user-facing coverage arrives with the in-app feed and preferences units |
   | `messaging` — direct messages | ✅ 5 flows | send, answer and reload: the unread badge appears for the recipient and is gone after reading AND after a reload (anchored `/^Messages$/`, because a string role name is a substring match and would pass with the badge still showing); a parent reads a child's chat with no composer; a stranger is told the chat is not available; an unlinked student cannot be messaged; the thread reads right to left without sideways scroll at 320px in both themes. **Not covered:** the polling interval itself (a unit test with fake timers), a second tab, Safari |
   | `signaling` (C3b) | ❌ by design | no user-facing behaviour — a relay with no client until C3d, so there is no flow to drive |
   | `messaging` — new-message notice (msg-notifications) | ✅ 1 flow | after the teacher sends two messages, the booked student's bell has exactly one "New message" item linking to `/messages/<chatId>`, and clicking it opens the thread; the guardian's bell has no link to that chat. Matches by title and href, never by the bell's total. **Does not cover the email**: it carries no content and is proved by backend tests against `mail.outbox`, and CI has no mail-catcher. The Arabic title is unreviewed (`hg-arabic-review`). The flow's mutation check (removing the `notify_new_message` call) has not been run locally; CI is the authority |   | `signaling` (C3b) | ❌ by design | no user-facing behaviour — a relay with no client until C3d, so there is no flow to drive |
   | TURN + handshake (C3c) | ❌ by design | no user-facing behaviour, and CI has no coturn and no media. **Verified live on staging 2026-09-06 instead:** a relay-only `RTCPeerConnection` pair connected through coturn (2.3 KB each way, candidate `46.225.151.255:49195`), and the `Sec-WebSocket-Protocol` handshake accepted a valid token, refused a tampered one, a token-less offer and a no-subprotocol connection — each 4401. Both mutation-checked by breaking the secret (`401 Unauthorized`, 0 relay candidates) |
   | `scheduling` — call leave (C6) | ✅ 1 flow | the first tap on Leave does not leave and the URL does not move; cancelling keeps the room up; confirming returns to the schedule |
   | `scheduling` — connect timeout | ✅ 1 flow | a signaling socket held in CONNECTING by `page.routeWebSocket` (a handler that never settles) shows the room for 2 s with no failure (positive control), then the "Couldn't reach the session server" heading within 20 s, and **Try again** returns to the room. Mutation-checked: built with the four production files restored from `origin/main`, the heading never appears. The attempt count is NOT the evidence for Try again, because the hook keeps reconnecting behind the failure screen. Chromium only: proves the client's 10 s deadline and the screen it lands on, not a real blocked network, and nothing here runs on Safari/iOS (no Apple device; the C3e deviation stands) |
   | `scheduling` — partial media (per-kind gUM) | ✅ 1 flow | a machine with a working microphone and **no camera** still gets its microphone. Exists because a combined `getUserMedia({video, audio})` is all-or-nothing, so one missing device used to cost both — staging's own diagnostics table found it (session 7: one user failing `gum-not-found` on three separate days while the other in the same session never failed once). ⚠ **Stubs the DEVICE, not the code under test**: CI has no camera and Chromium's fake-media flags are all-or-nothing too, so an `addInitScript` rejects any video request with a real `NotFoundError` — which is exactly what a camera-less machine does. The load-bearing assertion is the mic level meter, which `MicLevelMeter` renders ONLY when a genuine audio track exists; and the preview's `toHaveCount(0)` is what would catch the override silently failing to apply. Could not be run locally — this stack cannot drive the call suite at all (the seeded lesson is not live), which is why the pre-existing `call-hardening.spec.ts` fails here too |
   | `scheduling` — video room | ✅ 3 flows | a student joins the lesson happening now (the grant *body* asserted, not just a 200), the teacher's control, a future lesson counting down |
   | `scheduling` — call client (C3d) | ✅ 2 flows | a real two-peer call with fake media: both sides assert a remote track is producing frames, and one leaving abruptly is seen by the other. **Proves host-candidate P2P only — CI has no coturn.** The relay path was verified live on staging 2026-09-07 instead: a relay-only call carried 443 KB/455 KB of real media through coturn (candidate `46.225.151.255:49553`). Fake media proves plumbing, never that audio is audible or video watchable — that stays a human check |
   | `scheduling`/`dashboard` — call diagnostics (C3e-a) | ✅ 2 flows | a contract test POSTs every failure code the client knows through the real `POST /sessions/<id>/diagnostics/` endpoint and asserts each is accepted, plus a check that an unknown code is refused with a 400 (that no row is written for it is a backend unit test — Playwright cannot see the table). Runs on Chromium. **The guard is directional**: it catches the client knowing a code the backend doesn't, not the reverse — a backend-only code is just an unused enum value, not a production failure. **What this does not and cannot prove: that Safari emits anything.** This project has no Apple device — no Mac, no iPhone, no iPad — and Playwright's WebKit on Linux is not iOS Safari and has no fake-media equivalent. The pipeline is verified; the reporter on the browser C3e exists for is not, and cannot be, here. **D9 deviation:** no manual click-through on the target browser is possible in this project; recorded in `journal/2026-W36.md` rather than skipped |
   | `scheduling`/`dashboard` — call fixes (C5) | ✅ 3 new flows, 4 updated | a phone held **upright** at 430×932 (the 360px flow is landscape-shaped and passed the whole time these were broken): no sideways scroll, every control ≥44px fully on screen, the settings sheet and every item inside it on screen, the self view clear of both header and control bar. A share that **stops** leaving the other side's layout — the one C5 defect no unit test can reach, because it is about what a real second browser does with a track that ended. A lobby that does not re-ask when the browser already holds a grant. Each was mutation-checked against a build with its fix reverted: the stale screen tile measured **921,600px²** thirty seconds after the share stopped, and the trigger-anchored panel measured 224px wide with **189px visible**. ⚠ **Measured, and load-bearing:** under `--use-fake-ui-for-media-stream` Chromium reports `prompt`, not `granted`, so the gesture gate is untouched and the lobby flow must build its own granted context to reach that branch |
| `dashboard` — browser hardening (C3e-b) | ✅ 2 flows | two ordinary browser mechanisms Chromium can honestly prove: **the gesture gate** — the Lobby shows no preview and calls no `getUserMedia` before a real tap — and **the tap-to-play control** — when the browser refuses to `play()` an unmuted remote tile, `VideoTile` shows a "Tap to turn on sound" control, and a real tap clears it. **The autoplay flow's limitation, stated rather than implied:** Chromium's `--autoplay-policy=user-gesture-required` could not be made to refuse inside the real join flow — the app's own Join tap permanently satisfies Chromium's (sticky, not transient) activation check for the rest of that page's life, confirmed by holding a session past any transient-activation window and watching `play()` still succeed regardless. The test instead overrides `play()` to reject only the FIRST call on an unmuted element and lets the retry run native `play()`; it proves the control and its click handler work, **not** that a real, unmodified browser would have refused first. **Nothing here is verified on Safari or iOS and cannot be, in this project.** This project has no Apple device — no Mac, no iPhone, no iPad — and Playwright's WebKit on Linux is not iOS Safari and has no fake-media equivalent. **D9 deviation:** no manual click-through on the target browser is possible in this project; recorded in `journal/2026-W36.md` rather than skipped |
   | `marketing` — locale (rch-mkt-foundation) | ✅ 11 flows | English at `/` and Arabic at `/ar/` in a real browser against `astro preview` of the BUILT site: no cookie after loading either locale without a tap; a tap on the switch lands on `/ar/` and writes one host-only, `SameSite=Lax`, one-year `kaleem_locale` cookie, and a later `/?utm=x#h` ends on `/ar/?utm=x#h`; switching back deletes it and `/` stays `/`; only the bare `/` is ever redirected (a direct `/ar/` with the cookie is one navigation, no loop); the switch navigates with JavaScript off and remembers nothing; `/ar/` renders in a loaded IBM Plex Sans Arabic `FontFace` while `/` requests no Arabic font file; header links are at least 24x24 and the wordmark sits at the inline start in both locales; Sign in leaves for the app's `/login`. `/ar/` also joins `e2e/routes.ts`, so lang/dir, axe (WCAG 2.2 A/AA, contrast must run), reflow at 320/360/430 and the link crawl cover both locales. **Not covered:** dark theme (the site cannot reach it); the Arabic copy itself (drafts, `hg-arabic-review`); Safari and iOS (no Apple device in this project); the server-side redirect (nginx, a later option in `ISSUES.md`); staging, where the cookie and fonts are checked by hand after deploy |
   | `engagement` — points, streaks | ❌ by design | API only (`GET /api/v1/engagement/me/`); no user-facing surface ships, so there is no flow to drive. The worker path from a commit to a handler is proven in CI by `event_bus_probe`, the close-out-to-points path by `tests/test_engagement_points_wiring.py`, and the close-out and late-cancellation-to-streak path by `tests/test_engagement_streak_wiring.py`. The streak rules are proven by frozen-time backend tests (week maths swept across 2020 to 2035 and the 2026 DST days in eight zones). The points card, the streak tile and their flows belong to `eng-dashboard-ui` |
   | `engagement` — points | ❌ by design | API only (`GET /api/v1/engagement/me/`); no user-facing surface ships, so there is no flow to drive. The worker path from a commit to a handler is proven in CI by `event_bus_probe`, and the close-out-to-points path by `tests/test_engagement_points_wiring.py`. The points card and its flow belong to `eng-dashboard-ui` |
   | app shell | ✅ 5 flows | role-aware nav both ways (the teacher's nav asserts Insights is **absent**: the route is gone), `aria-current`, mobile drawer, Escape + focus restore |
   | app shell | ✅ 5 flows | role-aware nav both ways, `aria-current`, mobile drawer, Escape + focus restore |
   | `notifications` — in-app feed (ntf-inapp-feed) | ✅ 4 flows | the topbar bell and its panel for a seeded student: the badge and its accessible name ("Notifications, 2 unread") with the panel listing three notices newest first, the unread two marked as text; the keyboard path (Tab reaches the bell, Enter opens it, focus moves inside, Tab walks the items, Escape closes and returns focus); Arabic RTL at 320px with the panel closed and open (the row does not overflow, and every panel part is inside the viewport edge by edge) plus real-browser axe in both themes after the panel settles; and read state held by the SERVER: choosing a notice and "Mark all as read" each survive a reload, across the app./api. CSRF boundary. The notices are `notifications.sample`, a kind registered only under `DEBUG`, seeded onto two dedicated accounts by `seed_e2e_notifications`. Mutation-checked: a panel with a fixed 22rem width measured right edge 368px in a 320px viewport (flow 3 red), and a mark-read that wrote nothing left the badge at 2 after the reload (flow 4 red). ⚠ Flow 4 ends with nothing unread on its account and needs a fresh seed to run a second time. **Not covered:** the 30 s poll (a unit test with fake timers), a real producer's notice (until one calls `notify()` every real bell is empty, so staging verifies only the empty state), and Safari/iOS (no Apple device). The existing `reflow`, Arabic and touch-target sweeps now include the bell on every authed route |
   | `admin` — staff shell (adm-staff-shell) | ✅ 3 flows | staff open Staff from the nav (heading, `aria-current`); a teacher and a parent each see no Staff link, and `/staff` lands them on `/` with no Staff heading. `is_staff` travels the real `/me` response across the ADR-0019 subdomain boundary into the nav. **Not covered:** any staff endpoint or the server-side `IsStaff` refusal (none exists yet; backend unit tests drive `IsStaff` directly), and any staff tool. Each refusal flow was shown red against a build with the route guard made unconditional |
   | `dashboard` — manifest/head | ✅ 3 flows | no login: the tab title is `kaleem` and the description is non-empty; the manifest resolves as JSON with its fields and exactly a 192 and a 512 icon; every manifest icon plus `apple-touch-icon` and `icon` return `image/png` with PNG bytes and IHDR dimensions equal to the declared size (bytes, not status: the SPA fallback answers a missing icon with `200 text/html`); Chromium's `Page.getInstallabilityErrors` reports no manifest or icon error. ⚠ **Measured, and load-bearing:** that check is VACUOUS in Playwright's default headless shell, so the test launches `channel: "chromium"` and first runs a positive control (a blocked manifest must report `no-manifest`). **Does not prove:** a real device installs it or the icon looks right, Safari/iOS (no Apple device in this project), or nginx (CI serves through `pnpm preview`; the manifest media-type block was checked in a real `nginx:alpine` container) |
   | `dashboard` — Home sections (ana-foundation) | ✅ 3 flows | a teacher, a parent and a student each sign in and land on their own titled section (Teaching, Family, Learning) plus Shortcuts, never another profile's; the lead link is followed to a page that exists and back, asserted by the destination's OWN heading ("Weekly availability", the Family page's h1) with Home's greeting gone and no not-found text, never "any h1": Home's greeting is an h1 that outlives the click while a lazy route chunk loads, so a generic heading check passed on the page being left. Mutation-checked: the teacher lead pointed at a missing route went red 3 of 3, the restored build green 5 of 5; then `/` under real-browser axe in **both** themes, asserting `color-contrast` was evaluated. `/` as the student also joins the reflow and Arabic sweeps (the teacher and parent were already in). **Not covered:** a person holding several profiles (no seeded account does; the unit suite covers the ordering and the once-only rule), the staff view (no section until `adm-overview` mounts one), and the Arabic section titles, which wait on `hg-arabic-review` |
   | `design-system` — rendered contrast | ✅ 4 flows | `/design-preview` in all four theme x direction modes under real-browser axe, plus an OPEN dialog in each, plus (since lb-known-wcag-gaps) the rendered border of every secondary button measured against its nearest opaque background at ≥3:1 (SC 1.4.11), which axe cannot check. The ONLY check anywhere that evaluates contrast as rendered — the token gate reads source values and jsdom axe disables `color-contrast` entirely. Asserts axe actually RAN the rule, because a silent skip is indistinguishable from a pass. ⚠ Must settle the dialog's entry animation before scanning: `toBeVisible()` ignores opacity, and a mid-fade scan reported 1.02:1 while the palette was fine |
   | `design-system` — target size | ✅ 7 flows | every enabled control on `/design-preview` at 1280x900 and 430x932 accepts a 24x24 pointer (SC 2.5.8), plus one asserting the dense controls accept MORE than they paint. ⚠ Hit-tests with `elementFromPoint`: `boundingBox()` returns the PAINTED box and cannot see the pseudo-element that expands `Button size="sm"` (40→44px) and `Checkbox` (20→24px), so a geometry gate would fail both while they are correct. Implements SC 2.5.8's `inline` exception (structurally: inline-level with non-target text in the parent) and also sweeps the four real auth routes — where it found standalone links at 19px that the exception does NOT cover, because nothing constrains a link alone in its own paragraph |
   | `identity` — rendered contrast | ✅ 1 flow | the four auth routes under real-browser axe in **both themes**. Exists because `/design-preview` was not enough: it renders PRIMITIVES, not pages, and missed a live 1.4.3 failure on these exact routes. ⚠ Dark is the point — Lighthouse audits the default theme only and scored these pages 1.00 on the day they were failing |
   | `dashboard` — reflow (1.4.10) | ✅ 5 flows | one per seeded account (an open student, a booked student, a teacher, a parent, staff), over the shared per-area route lists in `e2e/routes/` (18 entries covering every `_authed` route; a completeness check fails on any route no list names), at 320/360/430px. Nothing checked the authed shell at any width before: `session-ui.spec.ts` covers the CALL routes and `touch-targets.spec.ts` runs on `/design-preview`, which has no app shell. Reports the WIDEST ELEMENT, not just the page width — the first diagnosis of this blamed the wrong component. Known failures sit on an allowlist shared with the Arabic sweep, under one ceiling |
   | `dashboard` — Arabic sweep (rch-i18n-ar-sweep-gate) | ✅ 5 flows | `arabic-sweep.spec.ts` walks the same 18 route entries in Arabic as the role that sees each page's real content: `dir`/`lang`, reflow at 320 and 1280px, and real-browser axe in both themes (asserting axe RAN colour-contrast). Allowlist: empty, ceiling 0 (the last `/account` overflow was fixed in ntf-recipient-locale-tz on 2026-10-19); a ceiling fails if it grows and a stale entry fails too — raising the ceiling needs an ADR. Plus a unit-level parity gate on the ar/en catalogues (keys, empties, Arabic plural forms, placeholders, Arabic script) with the `_zero` allowlist empty, ceiling 0. The e2e step has a 9-minute `globalTimeout` in CI. **Does not cover** the call room in Arabic, server-sent strings. Local: whole suite 156 s, sweep ~40 s; not yet measured in CI (raw times and icon mirroring: see the RTL leaks row) |
   | `dashboard` — RTL leaks | ✅ 2 flows | `e2e/rtl-leaks.spec.ts`: on `/availability` in Arabic, a time pill formatted in Arabic (built in-page with `Intl`, so no hardcoded glyphs) and a zone line whose offset reads in Arabic; and the user menu's sign-out icon computing to `scale` `-1 1` in Arabic and `none` in English (Tailwind v4 emits the mirror as the individual `scale` property, not `transform`). Real Chromium ICU, which jsdom's Node ICU is not. Digits stay the CLDR default for bare `ar` (ADR-0020), so there is no digit assertion. **Not covered:** Safari/iOS, older-ICU browsers, the call room |
   | `identity`/`platform` — server strings | ✅ 2 flows | `server-strings.spec.ts`: API-supplied text (subject names, a conflict message) renders in Arabic under the Arabic dashboard and returns to English on switching back without a reload; both flows red with the Accept-Language interceptor removed and with the compiled catalogs removed. **Not covered:** email copy (account mail is pinned to English until per-user language exists), Zod messages, Django admin text, signaling close reasons. The Arabic translations are drafts until the owner's Arabic review |
   | `dashboard` — validation messages (lb-zod-i18n) | ✅ 3 flows | `e2e/validation-i18n.spec.ts`, signed out, no account and no request sent (asserted): `/login` in Arabic with both fields empty shows an Arabic required message on each, a malformed email shows an Arabic invalid-email message that differs from the empty one, and `/register` with a 3-character password shows the Arabic too-short message with the digit `Intl.NumberFormat("ar")` produces in the page. Proves the lazy `validation` chunk and the zod error map work in a real production build. Red on a build with the `z.config` line removed (all 3). **Not covered:** the exact Arabic wording (`hg-arabic-review`; assertions are Arabic script and no Latin letters), Safari/iOS (no Apple device in this project), re-translation of an on-screen error on a language switch (not done, by design) |
   | `marketing` — site (rch-mkt-test-harness) | ✅ 4 checks per listed route | Chromium against `astro preview` of the **built** site (`marketing/e2e/`, port 4322; the build must exist first), run inside the `marketing-build` job: `lang`/`dir` match the route's expected locale plus exactly one `h1`, a non-empty title and meta description; axe under WCAG 2.2 A/AA tags **and** an assertion that `color-contrast` actually ran (a silent skip is not a pass); reflow at 320/360/430px naming the widest element; a bounded same-origin link crawl with a 404 negative control (without it the crawl could never see a broken link). A new page adds one entry to `e2e/routes.ts`. **Not covered:** the dark theme (marketing cannot reach the tokens' `.dark` class; whoever adds a theme switch adds its scan), external links (listed, never fetched), and links beyond the one home page until `rch-mkt-foundation` adds routes. Unit tests (`marketing/tests/`) render the real `.astro` files through Astro's container. Each check was shown red under a deliberately broken build |
   | `marketing`/`dashboard` — indexing and search head (rch-mkt-seo-infra) | ✅ 5 marketing + 3 dashboard flows | marketing `e2e/seo.spec.ts`: per route the canonical, the three `hreflang` alternates and the Open Graph set name the page and every target answers 200; the robots meta is present if and only if the build says `PUBLIC_INDEXING=noindex`; the home JSON-LD parses, and runs under `default-src 'self'` with no `securitypolicyviolation` (a negative control proves the listener is live); `/robots.txt` and `/sitemap.xml` (its `<loc>` set equals `e2e/routes.ts`). Dashboard `e2e/indexing.spec.ts`, served by the real nginx image: `/login` carries the robots meta and `/robots.txt` is `text/plain`, not the SPA shell. Each mutation-checked (robots meta removed, JSON-LD made `text/javascript`, an unlisted page added, `robots.txt` deleted). **Does not prove:** that the deployed staging carries the tag (the weekly `lighthouse.yml` step "Staging is not indexable" does), how a real search engine or link-preview tool renders a page (a human check after deploy), or anything on Safari |
   | `loadtest` harness | ❌ by design | no user-facing behaviour; proven by its own smoke scenario (`infra/loadtest/selftest.sh <backend>`: target-guard refusal x2, the guard's host table, and 100% of checks with 0 failed requests including one CSRF-protected write per writing role), not Playwright. Local only: it covers none of email, Stripe, video/signaling, Celery or a remote target |
   | `platform` — domain event bus (eng-event-bus) | ❌ by design | no user-facing behaviour: no endpoint, no UI, no subscriber until eng-points-levels. Proven instead by the ci.yml e2e-job step "Prove the event bus delivers through the worker" (`manage.py event_bus_probe`: on_commit → Redis → real Celery worker → handler → `HandledEvent`, 60 s budget), plus backend tests including a `transaction=True` two-thread race, each mutation-checked. Scheduling's two events (part 2) are pinned by the close-out matrix's events column and payload tests under eager Celery. **Not covered:** a real subscriber's effects, and the sweep/purge beat entries running on a deployed host (staging check after part 2) |
   | `curriculum` — lesson assignment | ✅ 3 flows | teacher assigns lessons to a student and the student/parent sees them read-only; withdrawing a unit takes its lessons away (dashboard/e2e/curriculum-assignment.spec.ts). Mutation-checked: skipping the withdraw call turned flow 3 red. Parent visibility is read-only (dec-cur-parent-visibility option 1). Not covered: Arabic copy is a draft pending hg-arabic-review |
   | `curriculum` — lesson completion | ✅ 3 flows + a cleanup step | a student marks a lesson done and it is still pressed after a reload; the teacher sees "1 of 1 lesson done" and "Done on <date>" for that student after a reload; the parent sees "Done" with no toggle; undoing is stored (not pressed after a reload), then the teacher withdraws the lesson to restore the seed state (`dashboard/e2e/curriculum-completion.spec.ts`, serial, 40 s). The Done toggle's rendered box is asserted at least 44px. Mutation-checked: the roster no longer sending `completed_at` turned flow 2 red ("0 of 1 lesson done"). Chromium only. **Not covered:** a second tab withdrawing the lesson under an open toggle (unit-tested with a mocked 404), the Arabic layout of the new rows, and the Arabic copy, a draft pending hg-arabic-review |
   | `scheduling`/`dashboard` — call survives a signaling drop (lb-signaling-deploy-continuity) | ✅ 1 flow | both peers join through `page.routeWebSocket`, which forwards to the real relay; once remote frames flow, every relay connection is closed at once with code 1012 (server-to-page traffic stopped first, as a restart delivers no `peer-left`). Asserts no "connection lost" heading for 10 s, the Leave control present throughout, each page opens a second relay connection (the reconnect), remote `totalVideoFrames` keeps rising on both sides (+30 frames within 20 s), and no page error. Mutation-checked against the pre-fix hook: the lost heading appears and the flow goes red. **What it does not prove:** a real process restart, Traefik's health-gated routing of a recreated container, or the TURN relay path (CI has no coturn); the relay keeps running throughout, so this proves the client resumes, not that a restarted relay is routable in time. The staging measurements in ADR-0064 (M1 to M3) cover those. Fake media proves plumbing, not audibility. Nothing verified on Safari or iOS (C3e deviation stands). Adds about 13 s to `call.spec.ts` (timeout 90 s) |
   | `assessment` — fixtures (asm-e2e-fixtures) | ✅ 1 flow (4 sign-ins) | the four dedicated assessment accounts (teacher, student, linked parent, unrelated parent) each sign in through the real form. It is the only check that `dashboard/e2e/accounts/assessment.ts` agrees with the backend's `seed_e2e` emails, so a drift fails here and not as a login failure inside a consumer's spec. **What this does not cover:** the four lesson states (held and reported, held and unreported, student absent, still to close) and the fixture report are proven by backend tests only (`test_seed_e2e_assessment_lessons.py`, `test_seed_e2e_assessment.py`, run against the shipped manifest order); no screen reads them until asm-teacher-report-ui and asm-report-views. Offsets are relative to seeding, so a local database seeded more than four days ago needs a reseed. The dev subscription allows four lessons a cycle and all four are used, so a fifth state needs a second student |
   | `scheduling` — rebooking (sched-reschedule) | ✅ 1 flow | a cancelled lesson is rebooked into a new time and the post-rebook quota ("4 of 4 used") is asserted after the response. Mutation-checked by making the rebook view delete the row it had just made after serialising the payload: rebook.spec.ts went red. Runs on Chromium against a local Django; the cancellation-in-time rule and the weekly-time hold are covered by backend unit tests, not Playwright. Arabic copy is pending hg-arabic-review |
   | `platform` — staging pool seed (ci-staging-pool-seed) | ❌ by design | an operator command with no user-facing behaviour; covered by backend idempotency, drift, scope and atomic-per-unit tests that call the real orchestrator, plus the plan's step 7 staging run. **Not covered:** a real staging run until the conductor performs step 7, and mail to `.test` pool addresses (ISSUES.md) |
   | `billing` — earnings ledger | ❌ by design | no user-facing surface until `pay-earnings-dashboard`: the close-out controls look and behave the same, and nothing displays earnings. **What proves it instead:** the close-out matrix (`scheduling/tests/test_close_out_matrix.py`) gains an `earning` column across every action x actor x prior status x clock (a line only for an accepted `held` / `student_absent` close-out and a student or parent cancelling inside 24h; none for every refusal, teacher cancellation or cancellation 24h or more ahead), a rollback test (a failing ledger write leaves status, outcome, quota and room unchanged) and `test_ending_a_weekly_time_inside_24h_earns_the_late_lesson`; the ledger rules are unit-tested in `billing/tests/test_earnings*.py` and the rate rules in `test_teacher_rate.py` and the `set_teacher_rate` command tests; the database CHECK/UNIQUE/PROTECT constraints are tested without the service; each was mutation-checked. **Not proved:** a real close-out through the UI on staging (no UI exists) and the stripe-clock path is a separate nightly harness. Staging check by the conductor with owner access: set a fake rate for the pool teacher, close one pool lesson as held and one as student absent, cancel one late as the pool parent, and read the three lines in the Django shell. |
   | `dashboard` — PWA service worker (rch-pwa-service-worker) | ✅ 13 flows (e2e/pwa.spec.ts) | On a real build behind the shipped nginx and a real Django: a reload with no network shows the saved schedule rather than /login; no saved copy says only that it is offline; the offline screen at 320px in en/ar x light/dark (axe, target size); only the named lesson fields reach the device and nothing from the API; signing out deletes the copy (the test lets only the logout request through, otherwise the 403 on the next API call deletes the copy by the other route); a gone session deletes it with no sign-out press; a waiting update is offered and applied only on Reload; the update is not offered while a call is on screen and is when the person leaves; a prompt already up comes down when the person joins a call, and is back on leaving (mutation-checked: red with the withdraw removed). NOT covered: Safari and iOS (no Apple device in this project), the browser's own online event (Playwright offline emulation does not fire it into a page that loaded offline; unit-tested only), the account-deletion wipe and the kill switch end to end (unit tests plus docs/runbook/service-worker.md). The update flows need dist/sw.js changed on disk because Playwright cannot intercept the browser's update check. |
   | scaffold routes | ❌ by design | the Assessments placeholder page, the only one left (`/insights` was removed by `ana-foundation`), with no behaviour beyond a heading |
   | `platform`/`notifications` — email foundation (ntf-email-foundation) | ❌ e2e by design | no user-facing behaviour: no producer calls `notify()` yet and identity's mail has not moved onto the layout, so there is no flow to drive. Unit tests render every case that depends on language in both `en` and `ar` (lang/dir, Arabic wordmark and copy in both parts, lazy strings resolved in the given language, a datetime in the given zone, HTML escaped and text not, no remote resource, the 4.5:1 contrast of every text pair, MIME order and headers) and cover each delivery failure code. **Not covered, and cannot be in this project:** how Gmail (web and Android), Outlook and the Android mail app lay out the RTL table, size the button, invert colours in dark mode or clip the message, how `List-Unsubscribe` shows, and deliverability, which need real clients and SES out of its sandbox with SPF and DKIM in DNS. That is the owner's `hg-mail-client-render` session, run with `manage.py send_sample_email <address> --language ar|en` after the setup step. The first mailpit flow is `ntf-booking-notifications` |
   | `billing`/`identity` — retention jobs (lb-gdpr-retention-jobs) | ❌ by design | two nightly beat jobs with no user-facing behaviour: nothing to drive in a browser, and the provider delete cannot run in CI (no live Stripe). The contract is held by backend unit tests against `FakePaymentProvider` and a `now=` override: both 365-day and 30-day boundaries, provider-first order, `resource_missing` counted as done, live-subscription and open-incident skips, the 100-user limit, and a real second-connection `skip_locked` test. **Not covered:** the real Stripe `Customer.delete` call (its SDK call is monkeypatched) and the beat slots actually firing on staging; both are the conductor's step-11 staging check (backdate `erased_at` on a throwaway test-mode account, one run, rows and test-mode customer gone). The nightly stripe-clock harness does not exercise this path |
   | `content` — upload safety (cur-upload-safety) | ❌ by design | no upload route exists yet, so there is no flow to drive; the controls inside `content.services.upload_user_file` (type sniffed from the bytes, per-type size caps, image re-encode with metadata stripped, pixel limit, per-owner quota, sanitised download name, the upload throttle) are covered by backend unit and service tests, each mutation-checked. **Not covered:** a real browser upload (arrives with `cur-resources-library`), iOS/Safari HEIC-to-JPEG uploads (no Apple device), live S3 (credentials deferred) |
   | `dashboard` — feature catalogues (rch-dashboard-code-splitting) | ✅ 10 flows | the billing, booking, availability, family, matching and account text is no longer in the entry chunk: each route's loader fetches a lazy JSON chunk and registers it before render, and i18next prints the KEY, not an error, when that goes wrong. For `/billing`, `/family`, `/availability`, `/match-requests`, `/account` (teacher, parent) and `/schedule` (booked, teacher) it reaches the route by client-side navigation from Home and by a fresh load, asserts the page shows one string from its own catalogue (looked for inside `main`, because the nav carries some of the same words), then reads every visible text node and every aria-label, placeholder and title and fails on a moved key path (bare or `<ns>.`-prefixed) or on a `block.key` shape from a moved block (a residual key printed raw); `/family` also runs in Arabic. A self-test proves the matcher sees a planted raw key. Mutation-checked against a real build: removing the `/family` loader turned 3 tests red, and removing `react.nsMode: "fallback"` from `src/lib/i18n.ts` turned 5 routes red on residual keys, which the unit suite could not see because it registers every catalogue up front. **What it does not prove:** that the text is right, that the Arabic is good (`hg-arabic-review`), or anything about keys reached through a `t` passed as an argument, a variable or a template, which `src/locales/key-usage.test.ts` also cannot follow; those were reviewed by hand and are covered only where the page renders them. English everywhere, Arabic on `/family` only. |
   | scaffold routes | ❌ by design | placeholder pages with no behaviour beyond a heading |
   | `billing` | ❌ by design | the hosted Stripe redirect cannot run in Playwright (`ISSUES.md`); the `past_due` → `unpaid` dunning path is covered instead by a separate nightly Stripe test-clock harness (below), not Playwright |
   | `identity` — inbox | ✅ 3 flows | register then verify from the mailed link, password reset (plus the security-alert mail arriving), and child activation by the set-password mail. The e2e job runs a pinned mailpit (`axllent/mailpit:v1.30.1`) that the Celery worker sends real SMTP to, read by `e2e/support/inbox.ts` (exact recipient + subject, a named 20s failure, a link-origin check against `baseURL`, the inbox cleared before the triggering action). Every flow ENDS by signing in as the account the link was for, because the pages say "verified" / "password reset" for a key that did nothing. Mutation-checked four ways, and the worker probe also asserts its mail reached mailpit. ⚠ Proves the app sends the right mail with a working link; proves **nothing** about delivery by the real provider, SPF/DKIM, spam placement or HTML rendering. ⚠ The reset flow rotates `e2e.reset@kaleem.test`'s password until the next `seed_e2e`; no other spec may log in as it. ⚠ Locally, the 5/hour email throttle refuses a sixth reset run within an hour (CI starts with a fresh Redis). ADR-0052 amends ADR-0027 |
   | `identity` — change-password | ✅ 1 flow | on its own account (`e2e.password`, seeded by `seed_e2e`), never the shared seed password: the success toast, a reload that stays on `/account` (the post-reload heading is the proof the session outlived the hash change, not the URL check), sign-out, the OLD password refused, the NEW password accepted. Retries are off for the file, because a retry would sign in with the already-rotated password and hide the real failure. Local re-runs need `seed_e2e` first. **Not covered:** the security-alert email it sends (no inbox in CI) and a wrong CURRENT password |
   | `identity` — data export | ✅ 2 flows | a signed-in student downloads their own data as one dated JSON file across the cross-subdomain session cookie with real CSRF: the envelope, every registered hook's section present (a subset check, so a module joining later needs no change), their own email, a lesson, and no password hash anywhere; and a wrong password shows the field error with no download. **Not covered:** the security-alert email's delivery, and a parent exporting a child's data (a later unit). Rate limited 10/hour per user, so a local re-run inside the hour may need Redis restarted |
   | `identity` — locale preferences | ✅ 2 flows | on the dedicated `e2e.locale@kaleem.test` (reset by `seed_e2e`): Arabic chosen on `/account` is saved to the account, and a new browser context with empty storage, signed in through the real form, comes up in Arabic; a time zone chosen on `/account` survives a reload. A device's own explicit language choice still wins. Each flow red with its fix reverted. **Not covered:** account email in the recipient's language (still English by design until the email units) |

   Adding a user-facing feature? Add its e2e spec. Say precisely what is and isn't covered
   rather than claiming coverage the harness does not have.

   ⚠ **Three places in the e2e suite hardcoded the call control bar's target count**
   (`>= 6`) and two more named a `"Layout"` button. C5 took the bar from seven targets to
   five and broke all of them. If you change what is in that bar, grep the suite for the
   count before assuming it only lives in one place. C6 left the count at five (the share
   control went from absent to present-and-disabled where the browser cannot share) and
   re-checked every one anyway.

   ⚠ **The in-call mic/camera toggles have ONE stable accessible name each** since C6
   ("Microphone", "Camera"), with state in `aria-pressed` alone — a flipping label plus
   the attribute made a screen reader say "Unmute microphone, pressed". Queries for them
   must be anchored (`/^microphone$/i`), or they also match the settings menu's headings.
   The **lobby's** own toggles keep their descriptive labels; they are different controls.

   **Nightly Stripe test-clock harness (not Playwright, not in the merge path).** The
   `past_due` → `unpaid` renewal path is exercised nightly against real Stripe test-mode
   objects (`.github/workflows/stripe-clock.yml`, spec
   `docs/superpowers/specs/2026-09-04-stripe-test-clock-harness-design.md`). It runs on a
   `schedule` plus `workflow_dispatch`, deliberately outside `deploy-staging`'s `needs:` —
   test clocks are account-scoped, forked PRs cannot read secrets, and a Stripe outage must
   not block every merge. A red run is a real failure, not noise. It does **not** prove two
   things: it forwards events at the Stripe account's default API version (`basil`), not
   production's pinned version (`dahlia`), so it does not prove production's exact payload
   shape (`ISSUES.md`); and it seeds the local `Subscription` row directly rather than
   driving kaleem's own checkout, so `_apply_checkout_completed` is not exercised by it.
   **Security and performance scanning: running as of 2026-09-04 (ADR-0030).** Two of
   the three are merge gates, one is nightly:

   | Scanner | Scope | Where | Blocks merge |
   | --- | --- | --- | --- |
   | `gitleaks` v8.30.1 | meta history + the whole checked-out tree (submodules included) | `ci.yml` `security` | ✅ |
   | `pip-audit` | `backend/requirements/production.txt` only | `ci.yml` `security` | ✅ |
   | Lighthouse | staging: marketing home + dashboard login page | `lighthouse.yml`, nightly | ❌ by design |
   | `semgrep` / `trivy` / `pnpm audit` | — | nowhere yet (`ISSUES.md`) | ❌ |

   Known historical leaks are allowlisted **by fingerprint** in `.gitleaksignore`, one
   annotated line each; never add a line to silence a new finding. Those credentials were
   **rotated 2026-09-05**, and the lines **stay** — rotation kills a credential but cannot
   remove it from history, so deleting them turns CI red (ADR-0032 amends ADR-0030).

   Lighthouse thresholds in `.lighthouserc.json` are ratchet floors in the ADR-0026
   sense — **lowering one needs an ADR.** Submodule git *histories* are not scanned by CI.

4. **D4 Module boundary enforcement** via `import-linter` in CI. Violations fail.
5. **D5 Green CI before merge.** No `--no-verify`, no exceptions.
6. **D6 One feature branch at a time.** No WIP sprawl.
7. **D7 Weekly review** every Friday: fill `docs/superpowers/journal/YYYY-WW.md`, update `STATE.md`, re-read the roadmap, write ADRs for any decisions.
8. **D8 ADRs** in `docs/adr/NNNN-*.md` for any non-trivial decision.
9. **D9 Definition of Done:** spec closed, plan done, tests passing, boundary check green, **coverage floor green (D3 table)**, **e2e green where the harness covers the area (D3 table)**, manual browser click-through, staging deploy, arch doc updated, journal entry, `STATE.md` updated. `/ship` walks this list. See ADR-0021, ADR-0026, ADR-0027.
10. **D10 No refactoring sprees.** Spotted a problem while working on something else? Add it to `ISSUES.md` in 15 seconds and keep going. Do not "clean up while you're here".
11. **D11 No heroes.** Sustainable pace. No 3-day marathons. Energy check in the weekly journal; if ≤ 2/5 for two weeks, stop and re-plan.

## Git workflow (trunk-based) — non-negotiable

**Every repo uses `feat/<name>` → PR → trunk. There is no `develop`/`dev` branch
anywhere.** See ADR-0028 (which supersedes ADR-0014's branching clause).

- Branch `feat/<name>` (or `fix/…`, `docs/…`, `chore/…`) off the trunk, work there, open
  a PR into the trunk. Green CI + review, then merge.
- **Never commit directly to the trunk.** Everything lands through a PR. No direct pushes.
  No `--no-verify` (D5).
- **Merge commits, not squashes,** for anything carrying submodule pointers — squashing is
  what used to drop pointer bumps silently.
- The trunk is `main` in the submodules and `master` in the meta repo.
- ⚠ **A merge to the meta trunk is a deploy.** `deploy-staging` runs on push to `master`,
  and there is no integration branch any more. The coverage and e2e gates are the only
  thing between a PR and staging — merge accordingly.
- **The meta repo is not a working repo.** Do not do feature/code work there. The
  only things that belong in the meta repo are (1) docs — `docs/**`, ADRs, specs,
  `STATE.md`, `ISSUES.md`, `CLAUDE.md` — (2) CI config, and (3) submodule pointer bumps.
  All still go through `feat → PR → master`.
- All real feature code lives in the submodules.

## API versioning — non-negotiable

**Every product API route lives under `/api/v1/`, and every client reaches it through a
versioned base.** See ADR-0017 (the scheme) and ADR-0029 (the rule + its enforcement).

- New module? Mount it under `config.api_router`, never straight onto `config/urls.py`.
- Exactly three product exceptions, and the list is closed: health probes, allauth
  (`/accounts/`), the Django admin. **A fourth needs an ADR.**
- Clients put the version in the configured base (`VITE_API_URL` in dev, the runtime `KALEEM_API_URL` in images; both end `/api/v1/`) and use
  relative paths per call, so a version bump is one config change, not a sweep.
- **CI enforces this** — `backend/tests/test_api_versioning_is_enforced.py` walks the
  resolved URLconf and fails on anything unversioned outside the allowlist.

## The "don't do this" list

These are the specific patterns that produced the current messy MVP. Do not repeat any of them in the rebuild.

1. **Don't use Django multi-table inheritance for roles** (`Student(User)`, etc.). Use single User + optional profile tables.
2. **Don't leave CSRF disabled.** Session auth + real CSRF, always.
3. **Don't store role-specific data as JSON blobs** on User. Typed profile tables.
4. **Don't put business logic on models.** Services live in `services.py`. Models are dumb data structures.
5. **Don't import another module's models.** Public API (`<module>.services`) only. `import-linter` will block you.
6. **Don't register a ViewSet and forget to wire it in the router.** The old `TrialViewSet` was orphaned. Don't repeat.
7. **Don't use `OneToOneField` for things that happen over time** (subscriptions, memberships). Always many-over-time.
8. **Don't catch bare `Exception`** and stringify it as the API error. Use typed exceptions with proper error mapping.
9. **Don't leave `print()` in production code.** Use structured logging. The old code had `print(profile_data)` in a serializer — never again.
10. **Don't hardcode URLs in the frontend.** Use env vars.
11. **Don't commit `.env*` files.** Pre-commit blocks them; do not bypass.
12. **Don't add a feature without a spec.** D1. Always.
13. **Don't refactor while implementing another feature.** D10. `ISSUES.md` and keep going.
14. **Don't code past bedtime.** D11. Sleep fixes more bugs than caffeine.
15. **Don't commit directly to the trunk, and don't do feature work in the meta repo.** Trunk-based `feat → PR → trunk` in every repo, no `develop` branch; meta is docs + CI + pointer bumps only. See ADR-0028.
16. **Don't add an API route outside `/api/v1/`.** The allowlist of unversioned paths is closed and CI enforces it. See ADR-0029.

## Where things live

| Thing | Path |
| --- | --- |
| Full rebuild roadmap | `docs/superpowers/specs/2026-04-11-rebuild-roadmap-design.md` |
| Current project state | `STATE.md` |
| Spotted-a-problem backlog | `ISSUES.md` |
| Active specs | `docs/superpowers/specs/` |
| Active plans | `docs/superpowers/plans/` |
| ADRs (architecture decisions) | `docs/adr/` |
| Product/business decisions | `docs/decisions/` |
| Weekly journal | `docs/superpowers/journal/` |
| Per-module architecture docs | `docs/architecture/<module>.md` |
| Runbooks | `docs/runbook/` |
| Developer onboarding | `docs/developer-guide/` |
| Templates | `docs/templates/` |
| Old code (read-only reference) | `kaleem/` |

## Code intelligence: use CodeGraph before grepping

A local [CodeGraph](https://github.com/colbymchenry/codegraph) index of the whole tree
(backend + dashboard + marketing) is wired in as an MCP server via `.mcp.json`. It stays
current automatically (file-watch). **Prefer it over grep/read when exploring code** — it
costs far fewer tokens. Tools:

- `codegraph_explore` — survey an area / answer "how does X work" (start here)
- `codegraph_search` — find a symbol by name
- `codegraph_callers` / `codegraph_callees` — trace a function's call relationships
- `codegraph_impact` — blast radius of changing a symbol (use before refactors)
- `codegraph_node` — one symbol's details + full source
- `codegraph_files` / `codegraph_status` — file structure / index health

Setup on a new machine: install the CLI (`curl -fsSL https://raw.githubusercontent.com/colbymchenry/codegraph/main/install.sh | sh`), then `codegraph init` at the repo root. The `.codegraph/` index is gitignored. See ADR-0012.

## Agent commands (slash commands)

- `/new-feature <name>` — start a feature spec (D1).
- `/new-adr` — record an architecture/technical decision (D8).
- `/new-decision <slug>` — record a **product/business** decision (pricing, scope, policy). Not auto-committed.
- `/handoff` — session-end ritual: update `STATE.md`, write a memory, append to the journal. Run before ending a working session.
- `/journal` — open this week's journal (D7 Friday review).
- `/ship` — walk the Definition of Done (D9).

## Standard commands (via justfile, once Phase 0 ships)

```
just setup          # clone submodules, install deps, create DBs, seed data
just dev            # bring up everything locally
just test           # run all tests (backend + frontend + boundary linter)
just lint           # ruff + mypy + biome + tsc + import-linter
just migrate
just shell          # Django shell_plus
just deploy
just seed           # reset DB and load seed_basic fixture
just new-module X   # scaffold a new backend module
```

## What to do at session start

1. Read `STATE.md` to learn the current phase and active spec.
2. Read the top of `ISSUES.md` to see what is watching.
3. If there is an active spec, read it. That is your next task.
4. If there is no active spec, ask the user what to work on — do not pick something yourself.

## What to do at session end

Run `/handoff`: update `STATE.md`, capture any non-obvious in-flight context as a memory, and append a line to the week's journal. This is what lets the next session resume without re-deriving where things stand.

## What to do when asked to add a feature

1. **Do not start coding.** Check for a spec. If none exists, write one via `/new-feature <name>` (or the spec template in `docs/templates/spec.md`). Commit it.
2. **Write the plan** via the spec's linked implementation plan in `docs/superpowers/plans/`. Commit it.
3. **Write the failing test first.** Then the code. Then the next test. Then the next code.
4. When done, run `/ship` (or walk the Definition of Done checklist manually).
5. Write a journal entry for the week (in the Friday review if it is mid-week).

## What to do when you spot a bug or mess unrelated to the current work

Add a one-line entry to `ISSUES.md`. Keep working. Do not fix it. D10.

## What to do when the user asks you to violate D1–D11

Push back. Explain which principle applies and why it exists. If the user insists after understanding the reasoning, proceed — they are in charge. Record it in the journal as an explicit deviation. Do not silently skip the rule.

## Escape hatches (pre-approved alternate paths)

If certain pain points appear, there are pre-approved fallback paths documented in the roadmap spec (Section 6). Do not invent new alternate paths silently — use the hatches as written, or write an ADR first. Named hatches: **E1** submodules → pnpm monorepo, **E2** self-hosted → managed platform, **E3** sessions → JWT (mobile only), **E4** big v1 → phased public launch, **E5** modular monolith → service split, **E6** allauth → custom auth (discouraged), **E7** Django → another framework (forbidden).

## When something is genuinely unclear

Ask the user. Don't guess at architecture, scope, or product decisions. The roadmap is opinionated precisely so these questions don't come up often — if you find one that isn't answered, it probably needs an ADR.

## Meta

- This file is committed to git and should be updated when conventions change. Treat edits to it as decisions requiring an ADR.
- `AGENTS.md` is a symlink to this file so Cursor, Aider, and Continue see the same rules.
- `.github/copilot-instructions.md` mirrors the most critical bullets for GitHub Copilot.
- If you (an agent) find yourself disagreeing with this file, say so. Then write an ADR proposing the change.
