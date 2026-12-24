---
spec: 2026-12-24-sec-hardening-batch-1-design.md
status: approved
---

Worktrees: `backend-`, `dashboard-`, `marketing-`, `infra-` and `meta-sec-hardening-batch-1`, each on
`feat/sec-hardening-batch-1` (runbook section 1). Scratch files go in a folder named after the unit.
No migration. No coverage floor is edited. The Dockerfile steps come last in backend, because a
changed Dockerfile needs a new gate image.

## Steps

Each step: failing test, change, green, revert the change to see red, restore, commit.

1. [x] **Receipt.** `backend`, `fix(curriculum): greet the applicant without their name`
   - Tests first: in `test_application_submit.py`, the queued receipt's context is `{}`, and with
     marker text in every typed field the rendered subject, text and HTML (en, ar) contain none of it.
   - Existing tests that state the old greeting, in `test_application_arabic.py`: the receipt now
     asserts "Hello," and Arabic script. The name-escaping test moves to `application_rejected`,
     which still prints the name, so that cover is kept.
   - Files: `applications.py`, `application_received.{html,txt}`, `locale/ar/.../django.po`.

2. [x] **Address rule.** `backend`, `fix(identity): only a sign-in or verified address is taken`
   - Tests first, new `identity/tests/test_address_reservation.py`:
     - account A holds X as an unverified extra; `register`, `create_child`, `set_child_email`,
       `create_teacher_account` and `add_email_address` each accept X for someone else (parametrized);
     - the same five refuse X on `email` when A verified it, and when X is A's sign-in address;
     - after B signs up with X, A's verification key gives 400 on `email` and A's row stays
       unverified; B's own key gives 200, and B signs in;
     - resend for X mails B's key and never A's; with only A's row it still mails A; with X verified
       by B it sends nothing;
     - set-primary where X is another account's `User.email` gives 400 on `email`, and both users
       are unchanged;
     - a constraint failure inside verify, set-primary and password-by-link (patch the pre-check to
       pass) gives the field error, not a 500; the password is unchanged after a refusal;
     - the case of the address does not matter;
     - the three database constraints still exist (create the duplicate rows directly).
   - The `KaleemError` branch of the exception handler does not mark the transaction for rollback.
     Check before writing, or make the service atomic.
   - Files: `services.py`, `api/views.py` (verify and resend call services). No serializer change.
   - Existing alias-refusal tests use verified aliases and must pass unchanged.

   - Then `dashboard`, `fix(identity): show an email refusal on forms without an email field`. Tests
     first: a 400 with `email` shows the server's text in the alert of `SetPrimaryDialog` and of
     `ResetPasswordPage`; the `current_password`, `token` and `new_password` errors behave as before.
     Files: `SetPrimaryDialog.tsx`, `ResetPasswordPage.tsx`. No new string.

3. [x] **Signaling, server.** `backend`, `feat(signaling): close a lesson socket when its token expires`
   - Tests first, `signaling/tests/test_app.py`: a seated socket closes with 4401 at expiry; its seat
     is free and the peer got `peer-left`; two peers with one expiry both get 4401; frames relay
     right up to expiry; a reconnect with the same token before expiry is seated; a peer that
     stopped reading does not delay the close; a displaced socket still gets 4410. A `TimeoutError`
     that is not the deadline is not reported as an expiry (check the timeout's own `expired()`).
   - `scheduling/tests`: pin that the token and the TURN credential both expire at
     `join_window(session)[1]`, after the lesson's end. Reuse the test if one exists.
   - File: `signaling/app.py`.

4. [x] **Signaling, client.** `dashboard`, `fix(call): say the room is closed and release the camera`
   - Tests first, `sessions.$sessionId.room.test.tsx`: after joining, an expiry whose new grant is
     refused with 409 shows the closed text and Back to schedule, and `localMedia.stop` was called; a
     409 before joining still shows "not open yet"; an expiry whose new grant succeeds returns to the
     room and does not stop the media.
   - Files: `RoomPage.tsx`, `locales/{en,ar}/call.json`.
   - Frame flag: `infra` compose, `docker-compose.local.yml`, `ci.yml` e2e. An assertion in
     `infra/scripts/test-deploy-lib.sh` that both relays carry `--ws-max-size`.
   - Measure: start uvicorn with the flag, run `call.spec.ts` and the screen-share flow in an e2e
     slot, log every frame's size, record the largest in the spec. Apply the four-times rule. Send
     65,537 bytes and see 1009.

5. [x] **Unprivileged image.** `backend`, `feat(image): run as an unprivileged user`
   - Test first: meta `.github/scripts/check-backend-image.sh <image>` with
     `test-check-backend-image.sh`, whose fixture images each break one rule. It asserts uid 10001, `/app` not
     writable, `$HOME` and `/tmp` writable, `staticfiles/` not empty, an `ar` `.mo` present, and
     `python -m signaling.fingerprint` printing 64 hex characters.
   - Proof by running the built image with `config.settings.production` and dummy values, on a
     private Docker network with throwaway Postgres 18 and Redis 8 on tmpfs, no published ports.
     Use the compose file's own commands. Record each result:
     - `migrate`, `check --deploy`, then gunicorn: `/health/ready/` is 200 and an admin CSS file
       under `/static/` is 200;
     - an Arabic API error is in Arabic;
     - the worker runs a task (`event_bus_probe`), and beat ticks and dispatches;
     - signaling and inbox pass their health checks, and flower serves its page;
     - a statement PDF renders;
     - no "permission denied" or "read-only" in any log, and `ps` shows uid 10001 throughout;
     - the same with `docker exec`, as `ship.sh` does it.

6. [x] **Pins.** One commit per repo, `chore(ci): pin actions by commit and base images by digest`
   - Test first: `.github/scripts/test-pins.sh` on fixtures. `check` refuses a tag, a branch, a short
     commit, a missing version comment, a `FROM` without a digest or date; it accepts `scratch`, an
     earlier stage's name and a local `./` action. `due` lists a pin 31 days old and not one 30 days
     old. `update` rewrites digest and date only, against a stub resolver.
   - Resolve actions from the public tags. **An annotated tag needs its peeled commit (`^{}`)**:
     `pnpm/action-setup` uses them. Use the image's index digest, not one platform's.
   - Dockerfiles: `ARG OS_PATCH_WEEK` just above each production `upgrade` layer (in the backend, a layer below `pip install`). Prove with buildx:
     same week is `CACHED`, another week is not.
   - `dependency-watch.sh` takes a fourth state and a separate paragraph (a due pin does not block
     merges); extend `test-dependency-watch.sh` first.
   - The scripts that read `FROM nginx… AS production` must still find the image: run
     `check-nginx-access-log.sh` and `check-security-headers.sh`.
   - Build the gate image for the new Dockerfile (runbook section 7), then the full backend gate.

7. [x] **Request limit.** `infra`, `feat(proxy): limit the total size of a request`
   - Test first: meta `.github/scripts/check-request-limit.sh <compose-file>` with
     `test-check-request-limit.sh`, modelled on `check-client-address-chain.sh`: a real Traefik on an
     internal network, reading the Django service's own labels, in front of an echo container.
     Asserts: 85 MiB passes and 90 MiB plus one byte does not, with and without a declared length;
     both colours carry the same value, above Django's 85 MiB; the webhook router has no middleware
     and its rule wins; no `signaling`, `inbox` or `flower` router has one; both colours up together
     load with no Traefik error.
   - The self-test feeds it a compose file missing one colour's middleware, one with the limit below
     85 MiB, and one with it on `signaling`; each must fail.
   - File: `docker-compose.production.yml`.

8. [x] **Docs.** `docs/runbook/signaling.md` (4401 at the end of the window, 1009),
   `video-call.md` (what people see), `ci.md` (updating pins), `deploy.md` (the limit, the image's
   user), `docs/architecture/identity.md` (the address rule). Text for the conductor-only files: a
   journal line, and in the D3 table "the relay's frame limit is on in CI; expiry is unit-tested only".

## Gates

- `_tools/backend-gate.sh` full, `_tools/dashboard-gate.sh` full, `_tools/marketing-gate.sh`.
- Meta and infra: every script the `security` job runs, `shellcheck` on new ones, `docker compose
  config` on the production file with dummy values.
- `_tools/gitleaks-range.sh` on all five repos.
- e2e: CI is the authority. Locally, the call flows with the frame limit (step 4).

## Landing (conductor)

- After `rch-backup-automation` and `lb-error-tracking`, which also change `ci.yml` and `infra`, and
  after the two identity units if they are ready. Merge main and run the gates again.
- All submodule pins in one meta PR, with no unit that has a migration, and no lesson running:
  **signaling is recreated**.
- After the deploy, on staging:
  - `docker inspect` shows user `app` on the backend containers, signaling included; Traefik's
    container id and start time are unchanged, unless its tag moved.
  - A two-person call connects and survives; one worker task and one beat tick are logged.
  - An oversized request to the API gets 413; a teacher application with four files is accepted (503
    `storage_not_configured` until uploads are set up); a signed test webhook is accepted; the
    signaling and inbox sockets connect.

## Risks

| Risk | Answer |
| --- | --- |
| A real offer is larger than the frame limit, and a call drops and reconnects in a loop | Measured before landing, four times headroom, every call flow in CI runs under the limit |
| A lesson runs more than 15 minutes over | It ends, with a clear screen. Stated in the spec for approval; the half can be dropped |
| Something in the image needs a root-owned path | The run in step 5 uses every command compose uses. Rollback is the previous SHA |
| Request buffering fills the proxy's disk | Bounded at 90 MiB a request; files go when the request ends. The disk alert covers the host |
| A pinned base image ages | OS packages upgrade weekly, the image scan still blocks, and the watch lists pins older than 30 days |
| Conflicts in `identity/services.py` | One helper changed in place, its name kept, few call sites |
| An item turns out large | Drop its commits and say so; the only tie is item 4's fingerprint note |

## Verification

Per step: red, green, red with the change reverted, green. Whole: all gates, CI green with every
existing e2e flow unchanged, then the staging checks above.
