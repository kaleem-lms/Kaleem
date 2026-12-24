---
spec: docs/superpowers/specs/2026-12-24-lb-error-tracking-design.md
status: built
---

Size L. Worktrees `kaleem-worktrees/{backend,dashboard,infra,meta}-lb-error-tracking`, branch
`feat/lb-error-tracking`. No migration, no backend requirement, no coverage floor edit, no
`ship.sh` change. If a step needs one of these, or anything under `backend/signaling/`, stop and
escalate. Write each test first and see it red.

## Steps

**Backend**

1. [x] **The allowlist.** New `kaleem/platform/tests/test_error_events.py`, on the real SDK with the
   capturing transport of `test_sentry_scrub_real_events.py` (which it replaces):
   - `test_a_failing_view_sends_no_personal_data` (POST; bait in body, query, headers, cookies,
     user, message), `test_a_chained_exception_sends_no_message`,
     `test_a_failing_task_sends_no_arguments`, `test_a_log_error_sends_its_template_only`,
     `test_a_third_party_log_message_is_dropped`
   - `test_the_event_still_locates_the_failure` (type, module, file, function, line, source line,
     route pattern, method, release, environment)
   - `test_an_unresolved_path_is_not_sent_as_the_transaction`
   - `test_an_unknown_field_is_dropped` (at event, exception, frame and request level)
   - `test_a_failure_while_building_drops_the_event`
   - `test_different_places_get_different_fingerprints`
   - `test_our_error_logs_use_a_literal_template` (reads the source: the first argument of each
     `logger.error/exception/critical` in `kaleem/` is a string literal)

   Then `kaleem/platform/error_events.py`.
2. [x] **Settings.** Rework `tests/settings/test_sentry.py`: `test_no_dsn_never_initialises`,
   `test_everything_but_errors_is_off` (locals, PII, request bodies, breadcrumbs, traces, profiles,
   sessions, metrics, logs, client reports), `test_release_and_environment_come_from_env`. Call
   `init_error_tracking` from `base.py`; delete `scrub_sentry_event`, its tests and the two rate
   variables. Update `.env.example`.
3. [x] **A broken tracker is harmless.** `test_an_unreachable_tracker_does_not_delay_a_response`
   (real transport to a closed local port; the response is the normal 500 and prompt). Assert that
   the signaling fingerprint equals `origin/main`'s. Gate: `backend-gate.sh`.

**Dashboard**

4. [x] **Runtime config.** In `docker/test-runtime-config.sh`: no DSN gives byte-identical `env.js`,
   `csp.conf` and `apply-csp.conf` (also with release and environment set); a DSN adds its origin to
   `connect-src` in both policies and nothing else; malformed values (http, path, quote, space,
   second line, missing key or id) are refused by name, never by value. Then the hook, and
   `public/env.js` if its shape changes.
5. [x] **The lazy tracker.** Add `@sentry/browser` 11.29.0 (runbook section 2 for the lockfile).
   `src/lib/errors/tracker.test.ts`, real `BrowserClient` and a capturing transport:
   `sends no personal data`, `drops a field it does not know`, `keeps React's error number only`,
   `locates the failure`, one case per ignored kind, each beside a sent control, `stops after ten`,
   `sends a repeated error once`.
6. [x] **The entry part.** `report.test.ts`: `does nothing without a DSN` (no listener, no import),
   `loads the tracker on the first error and sends what came before it`, `a tracker that fails to
   load is silent` (check with an `unhandledrejection` spy). In `chunk-reload.test.ts`: `a failed
   tracker load does not reload the page`, and a failed route chunk still does. Wire `main.tsx`:
   `onCaughtError` and `onUncaughtError` keep the console output they replace.
7. [x] **Build.** `sourcemap: "hidden"`; `scripts/extract-sourcemaps.mjs` moves maps to
   `sourcemaps/` and fails on a leftover map or `sourceMappingURL` (script test); it runs in
   `pnpm build`. `check-sw.mjs`: the tracker chunk is not precached. `sourcemaps/` goes into
   `.gitignore` and `.dockerignore`. Dockerfile: `FROM scratch AS sourcemaps`. Check that the
   production image holds no `*.map`. Gate: `dashboard-gate.sh`; record the initial JS size.
8. [x] **One browser check, by hand, on the built image** with a local GlitchTip: a render error, a
   thrown error and a rejection arrive with original file and line under `KALEEM_CSP_MODE=enforce`
   and no violation. Then with no DSN: no request, console as before. Stop the containers.

**Infra**

9. [x] **Files and `up.sh`.** New cases in `test-monitoring.sh`; extend the pin, journal, memory and
   no-address cases to both compose files: `tracker_refuses_without_each_required_value`,
   `tracker_database_publishes_no_port`, `up_without_tracker_values_is_todays_stack`,
   `up_refuses_half_set_tracker_values`, `up_starts_the_tracker_when_configured`; the never-prints
   and single-quote cases cover the new names. Then `docker-compose.tracker.yml`, `up.sh`,
   `.env.example`, `gatus/monitor.yaml`. Set `EMAIL_ENABLED` explicitly: GlitchTip takes a present
   but empty mail variable as "configured".
10. [x] **The tracker itself.** `tracker_setup_twice_changes_nothing`, `tracker_sign_up_is_refused`,
    `tracker_stores_an_event_without_an_address`, `tracker_mails_a_new_issue_once`,
    `tracker_reads_an_uploaded_map`, `tracker_ingest_is_rate_limited` (429 through Traefik, the UI
    still answers), `gatus_reports_a_dead_tracker`. Then `tracker-setup.sh`: secrets are never
    printed, except the CI token, once, to the operator's terminal.
11. [x] **Production compose.** The lines in spec item 5 and nothing else. Compare `docker compose
    config` with `origin/main`: `signaling`, `postgres` and `traefik` identical.
    `test-deploy-lib.sh` green, `shellcheck` clean.

**Meta**

12. [x] **CI.** The upload step and the no-map check. Put the upload in a small script with a stub
    test (`.github/scripts/`): unset secrets skip with a message, a failed upload warns and exits
    0, the token is on no command line. Add the tracker file to `check-published-ports.sh`.
13. [x] **Docs.** ADR-0006 amendment (size table, and backup: only the database);
    `docs/runbook/monitoring.md` (values, setup, test event per surface, upgrade and rollback,
    monthly check, backup, acceptance), kept small because `ntf-beat-liveness` and
    `rch-backup-automation` edit it too; `docs/architecture/notifications.md` and the platform
    document; the processors, ROPA and legal-index drafts; the D3 row (its text goes to the
    conductor in the hand-back); `ISSUES.md`: close the scrubbing entry and answer the source-map
    one, add CSP reports, relays, marketing and the hand-taken dump.

## Risks

- **Scrubbing hides too much.** No message means some errors need the journal. Accepted; the
  runbook shows the lookup by time and type.
- **An SDK upgrade changes the event.** The allowlist drops what is new, and the tests run on the
  SDK's real output.
- **`sentry-cli` rewrites files by default**, which would shift every position away from the served
  JS: `--no-rewrite` is required, and `tracker_reads_an_uploaded_map` uses the same flags as CI.
- **Shared files.** Two other units edit `infra/monitoring` and its runbook. The tracker has its own
  compose file; rebase before landing.
- **GlitchTip upgrades migrate its database**, so rolling back the pin may need the dump: take one
  before each upgrade.
- **Fallback:** remove the DSN and that surface is back to today's behaviour.

## Verification

- Gates: `backend-gate.sh`, `dashboard-gate.sh`, `test-monitoring.sh`, `test-deploy-lib.sh`,
  `gitleaks-range.sh`, and the existing Playwright suite in CI. No new e2e flow (spec, test plan).
- Mutation checks, listed with results in the PR: message text, request, log parameters, Celery
  arguments, page address, each ignore rule, the DSN guard on both surfaces, the reload guard and
  the map check.
- After landing: the deploy is unchanged. `docker inspect` shows the same `StartedAt` for
  signaling, postgres and Traefik, and `env.js` and the policy header are as before.
- When the host exists: the runbook's acceptance section.
