---
name: sec-hardening-batch-1
phase: E
modules: [curriculum, identity, signaling, scheduling, platform]
status: approved
created: 2026-12-24
closed: null
---

## Goal

Six small, independent controls, one commit each per repo, test first and mutation-checked. Any one
can be dropped without holding the others. No migration, no new endpoint, no new dependency, no new
environment variable, no change to `ship.sh`.

| # | Control | Repos |
| --- | --- | --- |
| 1 | The teacher-application receipt carries no text the applicant typed | backend |
| 2 | Only a sign-in address or a verified address reserves an email address | backend, dashboard |
| 3 | A lesson socket ends with its token, and the relay reads small frames only | backend, infra, meta, dashboard |
| 4 | The backend's production image runs as an unprivileged user | backend, meta |
| 5 | GitHub actions are pinned by commit, base images by digest | meta, backend, dashboard, marketing |
| 6 | One total request size limit at the proxy | infra, meta |

The programme entry lists backend, infra and meta. Two repos are added: **dashboard**, because items 2 and 3
change what a person sees, and item 5 pins its base images; and **marketing**, for item 5.

## User flow

**1. Receipt.** The mail opens with "Hello," in place of the typed name. The rest is unchanged, in
English and Arabic (the Arabic greeting is a draft for `hg-arabic-review`). The decision mail staff
send after a review is unchanged.

**2. Addresses.** Someone signing up, a parent adding a child and staff creating a teacher are not
refused because another account listed the same address and never verified it. If that other account
later tries to verify it or make it primary, it gets "This email is already in use." on `email`
(400).

**3. A lesson.** Nothing changes during a lesson or in the 15 minutes after it. When the room closes,
15 minutes after the scheduled end, a call still open ends for both people. Each sees "This session's
room is closed now, so the call has ended." with **Back to schedule**, and their camera and
microphone are off. There is no countdown.

**4, 5.** Nothing a person can see.

**6.** An upload up to today's limits works as today. A request over 90 MiB is refused by the proxy
with 413.

## Design

### 1. Receipt (`curriculum`)

`submit_application` queues the receipt with an empty context, and the two `application_received`
templates greet without a name. ADR-0023 already keeps names out of account mail. During the
blue-green overlap an old worker can render a new task with an empty name, which is cosmetic.

### 2. The address rule (`identity`)

**An address is taken when it is some account's sign-in address (`User.email`) or a verified address
of some account. An unverified extra address reserves nothing.** This is the smallest rule that needs
no clean-up job and no write to another person's rows. The alternative, deleting other accounts'
unverified copies when someone claims an address, would let a person change an account that is not
theirs.

- `_child_email_in_use` becomes the rule, with an `other_than` user id. It keeps its name so the
  edit stays clear of `id-parent-sign-in-scope` and `id-staff-second-factor`. `create_child` and
  `create_teacher_account` already call it; `register_user`, `set_child_email` and
  `add_email_address` use it too. The public sign-up (`sign_up`, from `id-signup-silent`, merged
  during this build) keeps its own lookup, which holds the same rule, and answers the same
  either way.
- **Verify.** The view's allauth call moves into a service. It refuses with the field error when the
  address is taken by another account, when allauth declines, or when the database constraint
  fires. The endpoint answers 200 only if the address was verified.
- **Set primary** applies the same check and maps a constraint failure to the same field error.
- **Password set by link** marks the primary address verified. It gets the same mapping, in one
  transaction with the password, so a refusal changes nothing.
- **Resend verification** can now match two rows. It picks the sign-in address before an extra one,
  and sends nothing for an address another account has taken. The answer stays an always-200. What
  the picked row is sent is `id-signin-silent`'s next step (merged during this build): the
  set-password link or the confirmation link.

The database rules stay as they are and remain the last word in a race: `User.email` unique, one
verified row per address, one primary per user, one row per user and address.

### 3. Lesson sockets (`signaling`)

**Lifetimes, read from the code.** The token expires when the join window closes:
`starts_at + duration + 15 minutes` (`rooms.join_window`, `join_session`). Both participants' tokens
carry the same instant, and so do their TURN credentials. A token fetched at any point in the window
therefore outlives the lesson by 15 minutes, and a reconnect (ADR-0064) reuses it and is accepted
throughout. No lifetime changes.

**Expiry.** `room_endpoint` runs the relay loop under `asyncio.timeout` for the token's remaining
life. At expiry it frees the seat, then closes with the existing 4401. No new close code: a bundle
from before this change already treats 4401 as final.

**What the client does.** On 4401 the room page asks once for a fresh grant. Inside the window it
gets one and the call resumes. After the window the API answers 409. The page's text for a 409 is
written for someone who arrived early, so the dashboard gets a small change: a 409 after joining shows
the new "room is closed" text (en, ar draft), and a refused grant always releases the camera and
microphone. A tab still on the old bundle keeps the old text and page until it reloads.

**Frames.** Signaling runs with `--ws-max-size 65536`, the flag the inbox relay already uses. Its
frames are SDP and ICE as JSON, so the inbox's 1024 would refuse a real offer. uvicorn closes a
larger frame with 1009. The build measures the largest frame in a real call, screen share included;
the limit must be at least four times that, or it is raised before landing. **Measured on
2026-12-24** (21 call flows, Chromium with fake media, 115 frames): the largest was 11,331 bytes,
an offer; 65,536 is 5.8 times that. A frame of 65,536 bytes was accepted and one of 65,537 closed
the socket with 1009. The flag goes in the
production compose file, the local compose file and CI's e2e start command, so every call flow runs
under it.

### 4. Unprivileged image (`backend/Dockerfile`, production stage)

The build steps stay root. At the end the stage creates `app` (uid and gid 10001, with a home) and
sets `USER app`. The code stays root-owned, so the process cannot change it.

| Checked | Result |
| --- | --- |
| Collected static, compiled translations | Written at build time as root, readable by all |
| Volumes | None on any service that runs this image |
| Celery beat | `DatabaseScheduler`: the schedule is in Postgres and there is no file |
| gunicorn | Worker heartbeat files go to `/tmp`; gunicorn 27's control socket goes to `$HOME/.gunicorn` |
| WeasyPrint | The font cache goes to `$HOME/.cache` |
| Uploads | Never the container's disk in production (ADR-0062) |
| Ports | 8000, 9000, 9001 and 5555, all above 1024 |
| `ship.sh` | `docker exec` curl, `check --deploy`, `migrate` and `signaling.fingerprint` need no root; the last reads a world-readable file |
| CI | `image-scan` and `deploy-staging` build this stage and need nothing from its user |

**Fingerprint.** `signaling.fingerprint` does not cover the image's user, so alone this item would
leave the running relay on its old image. The expiry code in item 3 changes the package, which moves it to the
new one. If that half is dropped, the conductor recreates signaling on the new image once by hand.

The proof is a run, not a reading: the built image with production settings against throwaway
Postgres and Redis (plan, step 5). `image-scan` keeps a three-second check of the user, the read-only
code, the static files and the catalogues.

### 5. Pins

- **Actions.** Every `uses:` in the five workflows becomes `owner/repo@<40-hex commit> # vX.Y.Z`.
- **Base images.** Every external `FROM` in the backend, dashboard and marketing Dockerfiles becomes
  `name:tag@sha256:<index digest>` under a `# pinned YYYY-MM-DD` line. The tag is the version.
- **Guard.** `.github/scripts/pins.sh check` fails the `security` job on an unpinned one. It is
  offline and takes under a second.
- **Updating.** Actions: Dependabot is already configured weekly and rewrites the commit and its
  comment. Its PRs cannot run CI here, so the line is copied to a normal branch. Images:
  `pins.sh update` resolves each tag again and rewrites digest and date. The daily dependency watch
  lists any image pin older than 30 days in its issue. `docs/runbook/ci.md` documents both.
- **System patches.** The three Dockerfiles upgrade OS packages in a cached layer that a moving base
  tag used to refresh. With a fixed digest it needs its own trigger: a build argument
  `OS_PATCH_WEEK`, passed by `deploy-staging` as the ISO week. Pull-request builds use no cache and
  are fresh already. The first deploy of a week rebuilds from that layer down (the backend took
  about a minute to build locally); every other CI run is unchanged.
- **The weekly trigger patches the OS only.** In the backend it sits below `pip install`, so a new
  week does not resolve the Python requirements again. `signaling.fingerprint` covers the OS
  package list, so **a week whose upgrade installs something recreates signaling on that deploy**;
  the log says `signaling changed; recreating`, and it belongs between lessons. Measured on
  2026-12-25: two builds for different weeks with nothing to upgrade reused the pip layer and gave
  the same fingerprint.

The scope is Dockerfiles and workflows' `uses:` lines. Third-party images in compose files stay out:
changing one recreates Traefik, Postgres, Redis or coturn, a planned maintenance step of its own.

### 6. Request size limit (`infra`)

A Traefik `buffering` middleware with `maxRequestBodyBytes=94371840` (90 MiB) on the API router of
each colour. The largest allowed request is a teacher application: a 20 MB CV and three 20 MB
certificates, which Django caps at 85 MiB in total. The proxy limit sits above it, so the API's own
readable refusals still answer first.

- **WebSockets** (`signaling`, `inbox`) and Flower: their routers are untouched.
- **The payment webhook** gets its own router per colour (same host, exact path
  `/api/v1/billing/webhook/`) with no middleware. The API's own body limit still applies to it.
- The middleware is named per colour, because Traefik drops a middleware that two containers define
  differently.
- Bodies over 1 MiB are held on the proxy's disk while they arrive, then passed on.

Probed on 2026-12-24 with the local `traefik:v3` (3.7.19) and this middleware: 85 MiB and exactly
90 MiB pass, with and without a declared length. One byte more is refused with 413, or a closed
connection while the client is still sending.

## What the deploy changes

**`docker-compose.production.yml`**, exactly:

1. `signaling`: `--ws-max-size 65536` added to `command`.
2. `django-blue` and `django-green`, labels only: `routers.django-<c>.middlewares=django-<c>-body`,
   `middlewares.django-<c>-body.buffering.maxRequestBodyBytes=94371840`,
   `routers.django-<c>.service=django-<c>`, and the router `django-<c>-webhook` (rule, entrypoint,
   certificate resolver, service).

**`ship.sh`**: no change. **`ci.yml`**, exactly:

1. Every `uses:` pinned.
2. `security`: `test-pins.sh`, `pins.sh check`, `test-check-request-limit.sh` and
   `check-request-limit.sh`.
3. `e2e-shard`: `--ws-max-size 65536` on signaling.
4. `image-scan`: `check-backend-image.sh` after the backend build, and the comment on floating base
   tags corrected.
5. `deploy-staging`: `--build-arg OS_PATCH_WEEK` on the three builds.

The other four workflows change only their `uses:` lines, and `dependency-watch.yml` also gains the
image-pin step.

| Container | On this deploy |
| --- | --- |
| **`signaling`** | **RECREATED.** Its code and its command change. Every open lesson socket closes once. Video keeps playing, because media does not pass through the relay, and clients reconnect in about two seconds (ADR-0064; 1.8 s measured on staging). Deploy between lessons all the same. |
| `inbox`, `flower`, `dashboard`, `marketing`, the Django, worker and beat containers | Recreated, as on every deploy |
| **`traefik`** | **Not recreated by this change.** Its definition is untouched, and it reads the new labels from the Django containers. As on any deploy, it is recreated if the `traefik:v3` tag has moved since the last pull. |
| `postgres`, `redis`, `redis-cache`, `coturn` | Not recreated by this change |

**Overlap.** Only the new colour has a webhook router at first, and the longer rule wins, so for the
minute before the old colour stops, webhooks reach the new colour before it migrates. This unit has
no migration, so it must not share a deploy with one.

**Rollback.** `ship.sh <previous sha>` restores the images. The compose changes are safe with an older
image. Each commit also reverts alone.

## Data model delta

None.

## API delta

No new endpoint. `POST identity/verify-email/`: 400 with `email` when the address belongs to another
account. `POST identity/me/emails/<id>/primary/` and `POST identity/password/reset/confirm/`: the same
field error. `POST identity/register/` is unchanged: since `id-signup-silent` it gives one answer
for every address.

## Frontend

- `RoomPage` (`/sessions/$sessionId/room`, student and teacher): the state above and one string in the
  `call` catalogue, en and ar.
- `SetPrimaryDialog` (`/account`) and `ResetPasswordPage` show the server's `email` field error in
  their existing alert. Neither form has an email field, so today's code has nowhere to put it.
- The verify-email page needs no change: it shows its failure text for any 400.

## Module boundaries

No new cross-module call. `signaling` still imports neither `kaleem` nor `django`.

## Personal data

Nothing new is stored. The receipt holds less.

## Out of scope

Warning people before the room closes, or changing the 15 minutes; the wording of the decision mail;
sign-up's own answers (`id-signup-silent`); third-party images in
compose files; the dev images.

## Test plan

Tests are named in the plan. Each is shown red with its change reverted.

- **e2e: no new flow, no added time budget.** The call flows run under the frame limit, and the
  inbox, family and staff-teacher flows cover the address paths.
- **Not covered by e2e:** the close at expiry (a flow would have to wait out a lesson; backend and
  dashboard unit tests cover each side), and the proxy limit (a check on a real Traefik in the
  `security` job).
- **Not provable here:** Safari and iOS (no Apple device), and the staging proxy itself, which the
  conductor checks after the deploy.

## Open questions

None. For the conductor to weigh at approval: item 3 ends a call still open 15 minutes after its
scheduled end. If that is not wanted yet, drop the expiry half of item 3 and the dashboard change; the
frame limit stands alone.
