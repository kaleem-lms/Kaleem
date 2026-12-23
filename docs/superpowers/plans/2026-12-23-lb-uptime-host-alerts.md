---
spec: docs/superpowers/specs/2026-12-23-lb-uptime-host-alerts-design.md
status: draft
---

Size L. Repos: `infra` (worktree `kaleem-worktrees/infra-lb-uptime-host-alerts`, branch
`feat/lb-uptime-host-alerts`, runbook section 1) and meta (this worktree). No migration, no
dependency, no coverage floor, no `.env.production` value. Infra has no gate tool: its gate is its
shell tests plus `shellcheck`, as in the `security` job.

Do not touch `docker-compose.production.yml`, `ship.sh`, `deploy-lib.sh` or the deploy's sync list.
If a step seems to need it, stop and escalate.

## Steps

1. [ ] **Stack tests first (red).** `infra/monitoring/test-monitoring.sh`, in the style of
   `scripts/test-deploy-lib.sh` (named cases, a table, non-zero exit if any fails). It copies
   `gatus/` to a scratch directory with intervals shortened by `sed`, and starts the image **the
   compose file pins** beside mailpit (`axllent/mailpit:v1.30.1`, as the e2e job) on its own
   network, with `.invalid` host names. Clean up by name in a trap. Every wait is a poll with a
   named timeout.
   - `compose_pins_every_image_by_digest` (each `image:` has `:<version>@sha256:`)
   - `compose_logs_every_service_to_the_journal`, `compose_limits_every_service_memory`
   - `compose_refuses_without_each_required_value` (loop: drop one, `config` fails and names it)
   - `starts_without_mail_settings`
   - `status_api_needs_a_sign_in` (401 without, 200 with)
   - `a_down_site_sends_one_mail_per_check` (the five staging names, no others)
   - `heartbeat_with_a_wrong_token_is_refused` (401)
   - `a_quiet_heartbeat_alerts_then_resolves` (disk: `ok`, wait, mail; `ok`, resolved mail)
   - `a_failed_disk_push_alerts_at_once`
   - `memory_alerts_only_after_three_failures` (two pushes, no mail; the third, mail)
   - The three heartbeat cases above cover the monitoring host's own disk and memory as well as
     staging's, so an alert or interval lost from `monitor.yaml` turns a case red.
   - `no_host_or_address_is_committed` (no `kaleem.academy` name, routable IPv4 address or mail
     address under `infra/monitoring/`; `.invalid` and `.test` names are allowed)
2. [ ] **The stack (green).** Delete `prometheus/`, `grafana/`, `loki/`. Rewrite
   `docker-compose.monitoring.yml` (keep the path; a legal draft cites it) and add
   `gatus/{base,staging,monitor}.yaml` and `.env.example`. Gatus
   `v5.38.0@sha256:085ed63da963728965d00a3c78aa6167e3bf135218485b893201758e079e8415`; Traefik pinned
   by digest, configured by flags as production is, access log off. Mail defaults:
   failure 3, success 1, `send-on-resolved`, reminder 6 h; disk overrides failure to 1. Heartbeat
   interval 15 m. Then run `check-published-ports.sh infra/monitoring/docker-compose.monitoring.yml`.
   Commit `feat(monitoring): replace the unused stack with file-configured uptime checks`.
3. [ ] **`up.sh`, test first.** Docker and curl stubs on `PATH`.
   - `up_names_a_missing_value_and_starts_nothing` (no `compose up` in the recorded calls)
   - `up_says_mail_is_not_configured` (all five unset: exit 0 and the line)
   - `up_refuses_half_set_mail` (names the missing ones)
   - `up_never_prints_a_value` (sentinel values absent from the output)
   - `up_fails_when_health_never_answers`

   `.env` is parsed, never sourced. The health wait uses `curl --resolve <domain>:443:127.0.0.1`,
   which also proves the certificate.
4. [ ] **`heartbeat.sh`, test first.** Against the real Gatus of step 1 where it can be, stubs
   elsewhere.
   - `heartbeat_ok_reaches_the_monitor`, `heartbeat_fail_carries_the_reason` (seen on the status API)
   - `heartbeat_without_settings_says_so_and_exits_0`
   - `heartbeat_exits_0_when_the_monitor_is_down` (bounded by `--max-time 10`)
   - `heartbeat_rejects_a_bad_key_or_state` (exit 2, nothing sent)
   - `heartbeat_token_is_not_in_the_process_list` (the curl stub's argv lacks it: header on stdin)
5. [ ] **`host-check.sh`, test first.** `df` stub and a `MEMINFO` path override.
   - `disk_ok`, `disk_fails_at_80_percent`, `disk_fails_under_the_free_limit`,
     `disk_fails_on_inodes`, `disk_checks_the_docker_volume_too`
   - `memory_ok`, `memory_fails_under_the_limit`
   - `an_unreadable_number_is_a_failure` (empty `df` output reports `fail`, never `ok`)
   - `limits_can_be_overridden`
6. [ ] **`install.sh` and the systemd units, test first** (`ROOT=` fixture, `systemctl` stub, the
   `host-log-retention.sh` pattern): installs both scripts and enables the timer; a second run
   changes nothing; a changed timer is reloaded and restarted; refuses when not root; never creates or prints `heartbeat.env`; warns if that
   file is readable by others. Run `systemd-analyze verify` on the units where it exists.
   Commit `feat(monitoring): host disk and memory checks and the heartbeat command`.
7. [ ] **The monitor's watcher, test first** (meta). `.github/scripts/monitor-watch.sh` and
   `test-monitor-watch.sh` with a curl stub: unset is exit 0 and "not configured"; 200 is 0; down
   then 200 is 0; three failures are 1; a non-HTTPS value is 2; the address never appears in the
   output, also when curl fails. Then `.github/workflows/monitor-watch.yml`: hourly at :37,
   `workflow_dispatch`, `permissions: contents: read`, 5-minute timeout, no submodules, the secret
   through `env:`.
8. [ ] **CI step** (meta). In `ci.yml`'s `security` job, after "The deploy pipeline's scripts and
   service lists", a step "The monitoring stack and its scripts": `test-monitoring.sh`,
   `check-published-ports.sh` on the monitoring file, `test-monitor-watch.sh`. It takes about 2
   minutes, most of it waiting for quiet heartbeats; the job's limit is 10. Commit
   `ci: test the monitoring stack and watch the monitor from outside`.
9. [ ] **Mutation checks.** Break, see the named case red, restore: remove a digest; remove
   `security:`; remove the heartbeat interval; set memory's threshold to 1; drop one `:?`; skip the
   partial-mail check; put the token on curl's command line; make an empty `df` pass; let the
   watcher print the address. Record each in the hand-back.
10. [ ] **Docs** (meta).
    - ADR-0006: the amendment section, text from the spec.
    - `docs/runbook/monitoring.md`: build the host (firewall 22, 80, 443; log retention first; copy;
      `.env` values and how to make them; `up.sh`), install on a watched host, remove, add a check
      or heartbeat, what each alert means and the first thing to do, monthly check (upgrade plus one
      forced alert), rebuild after a loss, the acceptance steps below.
    - `docs/runbook/log-retention.md`: the lines about the old skeleton. `infra/CLAUDE.md`: the
      monitoring lines. Roadmap section 1.6: one line pointing at the amendment.
    - To the conductor, not committed here: the D3 row, the `ISSUES.md` update for the 2026-09-12
      disk entry (the alarm exists; it closes when a host runs it), a journal line, and a note that
      the processors draft says "metrics and log stack" (next legal pass).
11. [ ] **Hand-back** (runbook section 3): merge `origin/main` in infra and `origin/master` in meta,
    re-run the gates, `gitleaks-range.sh` on both worktrees, clean trees.
    `needs: nothing before the merge; hg-monitoring-host and the mail credentials before acceptance`.

## Acceptance on real hosts (conductor, after the owner provides the host)

1. Build it by the runbook alone. A gap in the runbook is a defect.
2. `up.sh` green; the five staging checks green for an hour, across one deploy.
3. On staging: `docker inspect -f '{{.Name}} {{.State.StartedAt}}'` for `signaling`, `postgres` and
   `traefik` before and after `install.sh`: identical. Both heartbeats arrive.
4. Forced alert: `heartbeat.sh staging_disk fail test`, mail arrives; the next timer run resolves it.
5. Forced down, seen from the other machine: point `STAGING_MARKETING_HOST` at a name that does not
   resolve, `up.sh`, mail within 5 minutes; restore. Staging itself stays up.
6. Set `MONITOR_HEALTH_URL`, dispatch `monitor-watch`: green. Stop Gatus, dispatch: red, and GitHub
   mails. Start it.

Until then the unit is merged, not closed.

## Risks

- **A mute monitor.** Gatus ignores an unusable mail setting and carries on. Hence `up.sh`'s message,
  its refusal of half-set values, and the monthly forced alert.
- **The same mail provider** may serve the app and the alerts, so its outage would hide an alert.
  The watcher's mail comes from GitHub, but reports only a dead monitor. Accepted for v1.
- **False alarms** during deploys, or from the edge provider refusing the checks. Threshold 3; if
  acceptance step 2 shows refusals, allow the monitor's address at the edge.
- **Host files drift**, since the deploy does not carry them. The monthly check re-runs `install.sh`,
  which is idempotent.
- **CI pulls two more images.** If a registry is down the `security` job goes red; re-run it.
- **Rollback.** Before a host exists: revert. After: `systemctl disable --now` the timer, stop the
  monitoring stack. Neither touches staging's containers.

## Verification

Each step: its cases red, then green. Whole: `bash infra/monitoring/test-monitoring.sh`,
`bash infra/scripts/test-deploy-lib.sh` (unchanged and green), `shellcheck` on every new script, the
three checks of step 8, and `git diff --stat origin/main` in infra showing nothing outside
`monitoring/` and `CLAUDE.md`. After the merge, the staging deploy starts, stops and recreates what
the previous one did. e2e: none (no user-facing behaviour).
