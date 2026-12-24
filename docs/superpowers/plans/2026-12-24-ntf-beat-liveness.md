---
spec: 2026-12-24-ntf-beat-liveness-design.md
status: draft
---

Worktrees: `backend-ntf-beat-liveness`, `infra-ntf-beat-liveness`, `meta-ntf-beat-liveness`, all on
`feat/ntf-beat-liveness`. Each step starts with the failing test.

## Steps

### Backend

1. [ ] **The stamp.** Test first, new `kaleem/platform/tests/test_heartbeat.py`:
   - `test_no_stamp_is_not_alive`
   - `test_alive_up_to_the_limit`: 25 min is alive, 25 min + 1 s is not (pass `now=`)
   - `test_beating_twice_moves_one_row`

   Then `Heartbeat` in `models.py`, migration `0004_heartbeat`, and `kaleem/platform/heartbeat.py`:
   `MAX_AGE = timedelta(minutes=25)`, `beat(*, now=None)` (`update_or_create` on `name`) and
   `is_alive(*, now=None) -> bool`. Add `platform.Heartbeat` to `NOT_PERSONAL` in
   `tests/test_personal_data_hooks_cover_every_model.py`; that guard is red until it is there.

2. [ ] **The job writes it.** Tests first, in the same file:
   - `test_the_sweep_task_stamps`
   - `test_a_failing_sweep_does_not_stamp`: `events.sweep` patched to raise

   Then in `tasks.sweep_pending_events`: sweep, `heartbeat.beat()`, return the count. Update its
   docstring.

3. [ ] **The threshold follows the schedule.** `test_the_limit_follows_the_shortest_schedule`, same
   file: compute each `CELERY_BEAT_SCHEDULE` entry's longest gap between firings across a day
   (midnight wrap included) from `crontab.hour` and `crontab.minute`. Assert that the sweep's gap is
   the smallest, and that `2 * gap + 5 min <= MAX_AGE < 3 * gap`.

4. [ ] **The endpoint.** Tests first, in `kaleem/platform/tests/test_health.py`:
   - `test_background_is_alive_after_a_beat`: 200, body equals `{"status": "alive"}`, `no-store`
   - `test_background_is_stale_without_one` and `..._with_an_old_one`: 503, exact body
   - `test_background_costs_one_query_and_no_session`: a signed-in client, one query
   - `test_background_answers_json_to_a_browser`: `Accept: text/html`
   - `test_ready_ignores_a_stale_heartbeat`: `/health/ready/` is 200

   Then `BackgroundHealthView(APIView)` in `kaleem/platform/views.py`
   (`authentication_classes = []`, `permission_classes = [AllowAny]`,
   `renderer_classes = [JSONRenderer]`, `http_method_names = ["get", "head"]`, `extend_schema` for
   both answers), mounted in `config/api_router.py` as `health/background/`. Run
   `tests/test_api_access_surface.py` and see `test_the_public_list_is_exact` red, then add the
   `PUBLIC` line.

### Infra

5. [ ] **The Gatus check.** Test first, `monitoring/test-monitoring.sh`:
   - the stand-in site's `api.invalid` answers `/api/v1/health/background/` with 200 `alive`, or 503
     `stale` while `/tmp/stale` exists in the container
   - `every_check_passes` and the down-site helpers expect six checks (`background` joins `api`)
   - new case `a_stale_answer_mails_only_for_background`, second in `stack_cases`: wait for all to
     pass, clear the mail, create the file, wait for `staging/background: Alert triggered`, assert it
     is the only mail; remove the file (also when the case fails), wait for `resolved`

   Then the `background` block in `gatus/staging.yaml`. Keep the diff additive:
   `rch-backup-automation` and `lb-error-tracking` edit the same directory.

### Meta

6. [ ] **Docs.** `docs/runbook/monitoring.md`:
   - a `staging/background` row. First action: if `staging/api` mailed too, start there; otherwise
     `docker ps`, then the journal of `kaleem-celery-beat-<colour>-1` and
     `kaleem-celery-worker-<colour>-1` (`--since -1h`), then the broker, `kaleem-redis-1`
   - one line: a rollback to a release older than this unit has no such page, so the check mails
   - "five staging checks" becomes six in Acceptance

   `docs/architecture/platform.md`: the Health row, the sweep row and the table.
   `docs/architecture/overview.md`: one clause in "Monitoring and heartbeats".
   Hand the conductor the D3 row ("❌ by design", from the spec's test plan) and the close-out text.

## Gates

- Backend: `_tools/backend-gate.sh <worktree>` in full (includes `makemigrations --check` and
  `lint-imports`).
- Infra: `bash monitoring/test-monitoring.sh`, every case; `shellcheck` on it. Both need Docker.
- `_tools/gitleaks-range.sh` on each branch. No coverage floor is edited.

**Mutation checks**, each seen red, then restored:

| Break | Goes red |
| --- | --- |
| remove `heartbeat.beat()` from the task | `test_the_sweep_task_stamps` |
| stamp before the sweep | `test_a_failing_sweep_does_not_stamp` |
| `MAX_AGE` 35 minutes; and the sweep at `*/20` | `test_the_limit_follows_the_shortest_schedule` |
| the view always answers alive | the two stale tests |
| delete the Gatus block | `a_healthy_site_passes_every_check` |

## Landing

One release: the backend and infra pins in one meta PR. The migration is additive. No environment
variable, no compose or `ship.sh` change, nothing for the owner to do first.

## Verification

**Staging, by the conductor, after the deploy:**

1. Within about 11 minutes the endpoint answers 200 `alive`, through the public name.
2. After the next ordinary deploy it still answers `alive`, asked once a minute throughout.
3. Under the staging lock, stop the active colour's `celery-beat` container. The answer turns
   `stale` 15 to 25 minutes later, while `/health/ready/` stays 200. Start it; `alive` again within
   about 10 minutes. Repeat with `celery-worker`: account mail waits in the queue meanwhile, so pick
   a quiet moment.

The mail itself is checked when a monitoring host exists (runbook, Acceptance).

## Risks

- **False alarm in a deploy.** Avoided by the overlap of the colours, by storing the stamp outside
  Redis, and by the one-run allowance. Staging check 2 is the proof.
- **A long queue.** If jobs wait over 25 minutes, the check goes stale with beat and workers up. That
  is a real fault for account mail; the worker's journal shows it.
- **Someone reschedules or removes the sweep.** Step 3's test fails.
- **Migration number.** `0004` was free on every unmerged backend branch on 2026-12-24. The later
  lander renumbers.
- **Conflicts** in `infra/monitoring/` and the runbook with the two parallel units: small additive
  hunks, and infra units merge one at a time.
