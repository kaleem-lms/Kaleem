---
name: content-csp-upload-origin
phase: D
modules: [content, messaging, assessment]
status: draft
created: 2026-12-23
closed: null
---

Approver: the conductor (dec-spec-approval). It adds a deploy setting and fixes one focus
defect; it touches no money, no legal text and no personal data, and adds no product behaviour.

## Goal

The dashboard's Content-Security-Policy names the API's origin in `img-src`, which covers files
on local disk. Once uploads live in the bucket (ADR-0062), a photo's signed address is on the
bucket's own origin. Add one optional setting that names that origin, so the setup step is a
value and not a code change. Unset, the policy is byte-identical to today's.

Three small dashboard follow-ups travel with it: two untested guards and one lost focus.

## User flow

- **Operator.** At the setup step, sets `UPLOADS_ORIGIN` in `.env.production` beside the four
  `DJANGO_UPLOADS_*` values and deploys. Profile photos and chat photos draw. A malformed value
  stops the dashboard container at start and the log names the variable, never its value, as for
  every value the hook checks.
- **Student or parent.** Saving a rating is refused because the window closed, and that was the
  last session to rate. The refusal stays in the dialog, as today. On closing it, keyboard focus
  goes to the page's heading instead of the top of the document.

## The setting

| Where | What |
| --- | --- |
| `dashboard/docker/40-kaleem-runtime-config.sh` | `KALEEM_UPLOADS_ORIGIN`, optional, `check_optional` with `^https://[A-Za-z0-9.:-]+$` |
| `infra/docker-compose.production.yml` | on `dashboard` only: `KALEEM_UPLOADS_ORIGIN=${UPLOADS_ORIGIN:-}` |
| `infra/.env.production.example` | `UPLOADS_ORIGIN`, commented out, in the upload storage block |

- **Value.** An origin: `https://`, host, optional port. No path, trailing slash or wildcard. The
  backend signs virtual-hosted addresses (`production.py`, `addressing_style: virtual`), so it is
  `https://<bucket>.s3.<region>.amazonaws.com`: one bucket, not the whole provider.
- **Placement.** Directly after the API origin in `img-src`, in both policy files. `/apply` needs
  it too, because a client-side navigation out of `/apply` keeps that document's policy.
- **No other directive.** Checked against the code on `origin/main`:

  | Use of a stored file | Governed by | Needs the origin |
  | --- | --- | --- |
  | Profile photo (`ui/avatar`, signed address in `src`) | `img-src` | yes |
  | Chat photo (`AttachmentView`, API address that redirects to the signed one) | `img-src`, checked again after the redirect | yes |
  | Downloads: resources, PDFs, applicant documents (links and `window.open`) | navigation, no directive | no |
  | Uploads | `connect-src`; they go to the API | no |
  | Service worker | answers same-origin GETs only (`src/sw/policy.ts`) | no |

  No page plays or embeds a stored file, so `media-src` and `frame-src` stay as they are.

### What a deploy recreates

Measured with `docker compose config --hash '*'` on copies of the compose file.

- **Landing this unit:** only `dashboard`'s definition changes, and every deploy already recreates
  that container for its new image. `signaling` keeps running, so no call is affected.
- **Setting the value later** edits `.env.production`, which changes every service that loads that
  file: `signaling`, `postgres`, `flower` and both colours, as well as `dashboard`. That is true of
  any edit to it. Set it in the same edit as the bucket credentials, with no lesson in progress
  (`docs/runbook/inbox.md` gives the same warning).

## The follow-ups

1. **Another person's comment stays out of `RateSessionDialog`.** A test exists, but its fixture's
   comment is blank, so it passes with the `row.rating?.mine` guard removed (measured: 15 of 15).
   Give the fixture a real comment. The server withholds the comment as well, and that is tested.
2. **Focus after the last row leaves "Rate your recent sessions".** On close, `RateSessions`
   renders nothing, so both of its focus targets are gone and focus lands on `<body>` (measured).
   - `RateSessions` takes a required `fallbackFocus` ref, used after the opener and the section
     heading. `ReportsSection` passes the page's `<h1>`, which is there in every state.
   - `PageHeader` (`src/ui`) gains an optional `headingRef`. With it the `<h1>` takes
     `tabIndex={-1}` and no outline, like the other headings focused from code; without it the
     markup is unchanged. This is the unit's one edit to the shared layer.
3. **`messaging/realtime.ts` `connect()`.** `mine !== attempt` is checked twice. The check after a
   ticket arrives is covered (removing it fails two tests). The one in `catch` is not (42 of 42
   pass without it): it stops a late *refused* ticket from closing the newer, live connection.

## Data model delta / API delta

None. No migration, no endpoint.

## Frontend

`/assessments` only, for students and parents, as above. No new copy, so no new Arabic.

## Module boundaries

Dashboard, infra and docs. No backend change, no new event, no import-linter change.

## Out of scope

- The bucket, its credentials and the value itself (deferred, `hg-vps-env`).
- Deriving the origin in compose from the bucket and region variables: it would tie the policy to
  one provider's address format, and the settled pattern is one explicit optional value.
- Enforcing the policy in production, which stays its own decision (`KALEEM_CSP_MODE`).
- The rest of the asm-ratings `ISSUES.md` entry, items (1) and (2).
- **Found here, logged and not fixed (D10):** if the list's re-read *fails* after a refused save,
  the error alert replaces the section and the dialog closes with the refusal unread.

## Test plan

Each test is written first and mutation-checked.

- **Hook** (`docker/test-runtime-config.sh`, run by CI): unset and empty give today's exact lines;
  a value is added once to `img-src` in both files and nowhere else; ten malformed values are
  refused with nothing written.
- **Compose** (`infra/scripts/test-deploy-lib.sh`, run by CI): optional, on `dashboard` only, and
  commented out in the example file.
- **Dashboard unit tests:** the three follow-ups, and `PageHeader` with and without the ref.
- **e2e: no new flow.** `e2e/profile-photo.spec.ts` already proves in Chromium, under the enforced
  policy, that an origin in `img-src` lets a cross-origin photo draw. This unit adds a second
  origin to that directive, and the hook test pins the exact line. CI stores files on local disk,
  so there is no bucket origin to load from.
- **Not covered:** the real bucket, the redirect to it for chat photos, and the live value. That is
  one staging check at the setup step: a profile photo and a chat photo draw, with no violation in
  the browser console. Safari and iOS cannot be checked in this project.

## Open questions

None.
