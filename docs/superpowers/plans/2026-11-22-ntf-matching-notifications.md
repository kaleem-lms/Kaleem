---
spec: docs/superpowers/specs/2026-11-22-ntf-matching-notifications-design.md
status: approved
---

## Before step 1

- **The owner approved the spec on 2026-11-22.** The approval settled `D-ntf-teacher-fanout`,
  `D-ntf-parent-recipients`, `D-ntf-pii-in-emails` and the 72-hour `STALE_AFTER`.
- **Create the backend worktree** (runbook §1): `backend-ntf-matching-notifications` on branch
  `feat/ntf-matching-notifications`, from `origin/main`.
  - Then merge the LOCAL `feat/ntf-email-foundation` into it, which brings in the email adapter
    and `NOTIFICATIONS_EMAIL_CHANNEL`.
  - Merge `origin/main` again right before hand-back.
- **Create the dashboard worktree** `dashboard-ntf-matching-notifications`, then merge the local
  `feat/ntf-mail-e2e-harness` into it for `e2e/support/inbox.ts`, unless that branch has landed
  by then.
- **TDD loop:** `"${R}/_tools/backend-gate.sh" "${WT}" <test path>`. Mutation-check every
  regression test: revert the fix and see it fail.

## Steps

1. [ ] **Lookups for other modules** (identity, curriculum). Write the failing tests first:
   - `kaleem/identity/tests/test_services.py`:
     - `test_get_teacher_genders_is_sparse_and_one_query`
     - `test_get_staff_user_ids_excludes_inactive_and_non_staff`
   - `kaleem/curriculum/tests/test_services.py`:
     - `test_teacher_ids_for_subject`

   Then add `get_teacher_genders`, `get_staff_user_ids` and `teacher_ids_for_subject`.
2. [ ] **`eligible_teacher_ids`** in `scheduling/matching.py`. Write the failing tests first, in
   `kaleem/scheduling/tests/test_matching_fanout.py`:
   - `test_eligible_excludes_each_hard_filter`, parametrised over subject, gender, undeclared
     gender, zero overlap and no profile;
   - `test_eligible_agrees_with_list_offers_for`, a matrix of 4 teachers and 3 requests;
   - `test_eligible_query_count_does_not_grow` (2 teachers and 20).

   Then implement the function over `_passes_hard_filters` using bulk fetches. Mutation-check it
   by dropping the gender filter from this path only: the agreement test must fail.
3. [ ] **Register the four kinds and write the copy.**
   - Tests: `test_matching_kinds_registered`, which checks the key, link, params and
     `mandatory=False`, and that each kind can be switched off through `set_preference`.
   - Code: `scheduling/notices.py` holds the `register()` function, the kind constants and the
     titles, and `SchedulingConfig.ready()` calls `register()`.
   - Templates: `scheduling/templates/notifications/email/kinds/<kind>.{txt,html}`.
   - Catalog: `makemessages -l ar` for scheduling, with Arabic entries, which are flagged for
     `hg-arabic-review`.
4. [ ] **Fan-out when a request opens.** Write the failing tests first, in
   `test_matching_fanout.py`:
   - `test_opening_a_request_notifies_eligible_teachers_after_commit`
   - `test_second_reconcile_sends_nothing`
   - `test_no_eligible_teacher_writes_nothing`
   - `test_rolled_back_savepoint_sends_nothing`

   Then call `notify("scheduling.match_offered", …)` from `sync_match_requests` after each
   successful savepoint, and add the optional `reference_date` argument.
5. [ ] **Matched notices.** Write the failing tests first, in
   `kaleem/scheduling/tests/test_matching_accept.py`:
   - `test_accept_notifies_student_and_each_parent_not_teacher`
   - `test_refused_accept_writes_no_notice`, parametrised over 409, 403 and 404.

   Then notify inside `accept_offer`, after the assignment is created.
6. [ ] **Stale alert and the sweep task.** Write the failing tests first, in
   `kaleem/scheduling/tests/test_matching_stale.py`:
   - `test_stale_request_announced_once_to_active_staff`
   - `test_young_matched_cancelled_not_announced`
   - `test_no_staff_logs_warning`

   And in `kaleem/scheduling/tests/test_tasks.py`:
   - `test_sweep_match_requests_calls_both`
   - `test_sweep_not_in_beat_schedule`

   Then implement `alert_stale_match_requests` with `STALE_AFTER = timedelta(hours=72)`, and the
   task.
7. [ ] **Rendered mail.** Write `test_matching_notice_emails.py`, parametrised over the four
   kinds and `en`/`ar`:
   - eager Celery, a locmem outbox, and `django_capture_on_commit_callbacks(execute=True)`;
   - assert the subject, the kind body (not `_generic`) and the link;
   - assert that no `full_name` or email appears in either part.
8. [ ] **e2e seed.** Write `seed_e2e_match_notices` in scheduling, which is DEBUG-guarded and
   converges on a declared state:
   - the parent `e2e.notices.parent@kaleem.test` on a family plan;
   - the child `e2e.notices.child@kaleem.test` with a password, a preference for a female
     teacher, availability, and **no** subject interest, request or assignment (both reset on
     every run);
   - the teacher `e2e.notices.teacher@kaleem.test`, female, teaching `quran`, with availability
     that overlaps the child's.

   Append one line to `config/e2e_seeds.txt` and add a seed test. The female preference keeps
   the male `e2e.teacher` out of this request, as the manifest's rule 2 requires. Check during
   build that no other seeded female teacher overlaps.
9. [ ] **e2e spec** in the dashboard, `e2e/matching-notices.spec.ts`. Add the accounts to
   `e2e/fixtures.ts`. The spec runs in serial mode with two flows:
   - **Offer email.** `clearInbox` for all three accounts. The child sets the interest through
     the curriculum API, then `GET scheduling/match-requests/mine/`. Then `waitForMail` for the
     teacher, and `linkIn(mail, "/match-requests")` shows the offer.
   - **Matched notice.** The teacher clicks Accept. Then `waitForMail` for the child and for the
     parent, and the parent's link opens `/account`.
10. [ ] **Docs (meta).**
    - `docs/architecture/scheduling.md`: the four kinds and the sweep.
    - The CLAUDE.md D3 row for these e2e flows: written at landing, by the conductor, because
      CLAUDE.md is a conductor file.
    - `ISSUES.md`: the follow-up `scheduling-sweep-match-requests` beat entry, and
      late-eligible teachers getting no email.

## Gates

- **Backend:** `"${R}/_tools/backend-gate.sh" "${WT}"`. It runs migrate,
  `makemigrations --check` (it must show no changes), pytest with coverage, ruff, ruff format,
  lint-imports and mypy.
- **Dashboard:** `"${R}/_tools/dashboard-gate.sh" "${WT}"`. Only the e2e spec and the fixtures
  change. The e2e run is optional locally, because CI is the authority.
- **Secrets:** `gitleaks-range.sh` over `origin/main..feat/ntf-matching-notifications` in both
  repos.
- **Coverage floors:** never edit one (`dec-floor-ownership`).

**Migrations:** none. The `makemigrations --check` gate proves that.

## Risks

- **Seeds that call the reconciler now write notices.** These are
  `seed_load_scheduling`, `seed_staging_pool_lessons` and the e2e seeds.
  - The staging pool uses the suppressed `pool.kaleem.test` domain, so those mails are recorded
    as suppressed and never sent.
  - Check whether the load seed's domain needs the same treatment.
  - Fallback: those seeds pass a no-notify flag. That needs a spec amendment, so escalate
    rather than add it quietly.
- **e2e cross-talk.** The reconciler is global, so a new request could show up in another
  flow's inbox. The female-preference isolation in step 8 is the guard. If another female
  teacher overlaps, give the seed a dedicated subject instead.
- **The mail harness has not landed** on dashboard `main`. The e2e spec waits for it.
  ntf-email-foundation is queued too. This unit cannot merge before both.
- **`matching.py` is a shared file.** Rebase conflicts with `adm-manual-match` and the
  teacher-change units are likely. At freshness, keep both sides' calls.
- **Staff get no alert until the beat entry ships** in the follow-up release. Until then the
  task can be run by hand.

## Verification

- Each step is green in the TDD loop, and every regression test has been mutation-checked.
- The full gates are green.
- CI e2e shows both new test names in the log.
- On staging, mail credentials are deferred, so deliveries read `channel_unconfigured`. The
  agent's click-through checks the in-app rows once ntf-inapp-feed is live, in both themes, in
  Arabic RTL and at 320px.
