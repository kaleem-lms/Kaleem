---
spec: docs/superpowers/specs/2026-11-22-ntf-preferences-design.md
status: draft
---

## Setup

Worktrees, each on `feat/ntf-preferences`, created as runbook section 1 describes:

- `kaleem-worktrees/backend-ntf-preferences`;
- `kaleem-worktrees/dashboard-ntf-preferences`;
- `kaleem-worktrees/meta-ntf-preferences`, where this plan lives. It also gets the ADR and
  the `ci.yml` env line.

**Dependencies first.** `ntf-email-foundation` and `ntf-inapp-feed` are queued and have not
merged. Merge the local branches before writing any code, never rebasing:

- backend: `git merge --no-edit feat/ntf-email-foundation`, then
  `git merge --no-edit feat/ntf-inapp-feed`;
- dashboard: `git merge --no-edit feat/ntf-inapp-feed`.

Before hand-back, merge `origin/main` again. If either dependency has landed by then, its
commits are already contained. If one has changed since, merge its branch again.

How the work runs:

- Gates run only through `_tools/backend-gate.sh` and `_tools/dashboard-gate.sh`. The
  dashboard gate runs on Node 22.
- Every step starts with a failing test (D3). Every regression test is mutation-checked:
  revert the fix and watch it go red.
- Floors are not touched (dec-floor-ownership).
- **No migration.** `makemigrations --check` must stay clean.
- Errors carry `error_code`. Every new string uses gettext and gets an Arabic entry. mypy
  stays clean.

Shared files this unit edits, so the conductor can order merges:

- backend `config/e2e_seeds.txt` (one appended line);
- backend `kaleem/identity/management/commands/seed_e2e.py` (two accounts);
- backend `config/settings/{base,local,production}.py` (`API_ORIGIN`, the Sentry hooks);
- backend `kaleem/platform/access_log.py` (one function);
- backend `kaleem/notifications/email.py` and the `notice.{txt,html}` templates (from
  `ntf-email-foundation`);
- dashboard `src/routes/_authed/account.tsx` (the loader) and
  `src/routes/_authed/-pages/Account.tsx` (one card);
- dashboard `e2e/support/inbox.ts` and `e2e/fixtures.ts`;
- meta `.github/workflows/ci.yml` (one env line in the e2e job).

## Steps

### Backend (`backend/kaleem/notifications/`, tests in its `tests/`)

1. [ ] **Token and unsubscribe services.** Write `tests/test_unsubscribe.py` first:
   - `test_minted_link_round_trips_to_user_and_kind`
   - `test_tampered_token_is_invalid`
   - `test_token_under_another_salt_is_invalid`
   - `test_payload_of_the_wrong_shape_is_invalid`
   - `test_token_older_than_90_days_is_invalid` (fixed `now`)
   - `test_no_link_for_a_mandatory_kind`
   - `test_no_link_for_an_unregistered_kind`
   - `test_no_link_when_api_origin_is_blank`
   - `test_unsubscribe_switches_off_email_only`
   - `test_unsubscribe_twice_writes_one_row`
   - `test_unsubscribe_for_a_retired_kind_is_a_noop`
   - `test_unsubscribe_for_a_now_mandatory_kind_is_a_noop`
   - `test_unsubscribe_for_an_erased_user_is_a_noop`

   All of them use `fresh_kinds`. Then write `unsubscribe.py`:
   - `UNSUBSCRIBE_SALT` and `UNSUBSCRIBE_MAX_AGE = timedelta(days=90)`;
   - `InvalidUnsubscribeLink(KaleemError)`, with code `unsubscribe_link_invalid`;
   - `unsubscribe_url` and `unsubscribe`.

   Re-export them from `services.py`.

   Mutation checks:
   - drop `max_age`, and the 90-day test goes red;
   - drop the mandatory check in `unsubscribe_url`, and the mandatory test goes red.

2. [ ] **Batch preferences.** Write these in `tests/test_preferences.py` first:
   - `test_set_preferences_applies_a_batch`
   - `test_set_preferences_saves_nothing_when_one_item_is_refused` (the mandatory item comes
     last)
   - `test_set_preferences_refuses_a_non_boolean_enabled`

   Then add `set_preferences(user_id, changes)`, a `transaction.atomic()` loop over
   `set_preference`.

   Mutation check: remove `atomic`, and the saves-nothing test goes red.

3. [ ] **Preferences API.** Write `tests/test_preferences_api.py` first:
   - `test_get_groups_rows_by_kind_with_titles_in_the_request_language` (Arabic
     `Accept-Language`)
   - `test_get_shows_a_mandatory_kind_as_enabled`
   - `test_put_applies_and_returns_the_new_rows`
   - `test_put_refuses_each_bad_body_with_its_field`, parametrised over:
     - a non-object body;
     - a missing `changes`;
     - an empty list;
     - 101 items;
     - an item that is not an object;
     - an unknown kind;
     - an unknown channel;
     - a mandatory kind;
     - a string `enabled`.
   - `test_put_without_csrf_is_refused` (`enforce_csrf_checks=True`)
   - `test_anonymous_gets_not_authenticated`

   Then write `PreferencesView` (GET and PUT) and a `PreferenceRowSerializer` in `api/`,
   and add the route `preferences/`.

4. [ ] **Unsubscribe view.** Write `tests/test_unsubscribe_api.py` first:
   - `test_one_click_post_without_session_or_csrf_switches_email_off`
   - `test_post_accepts_form_json_and_empty_bodies`
   - `test_bad_token_is_400_unsubscribe_link_invalid`
   - `test_missing_token_is_400`
   - `test_get_redirects_303_to_the_account_page_without_the_token`
   - `test_get_never_changes_state`

   Then write `UnsubscribeView`:
   - `csrf_exempt`, `authentication_classes = []` and `AllowAny`;
   - a docstring that mirrors `StripeWebhookView`'s;
   - it never reads `request.data`.

   Add the route `unsubscribe/`, with the name `unsubscribe`.

   Mutation check: make GET call `unsubscribe()`, and `test_get_never_changes_state` goes
   red.

5. [ ] **The token stays out of logs.**
   - Write these in `kaleem/platform/tests/test_access_log.py` first:
     - `test_sentry_scrub_drops_query_string_and_url_query`
     - `test_sentry_scrub_leaves_an_event_without_request_unchanged`
   - Write `tests/test_unsubscribe_logging.py` first:
     - `test_bad_token_post_logs_no_token`, which captures `kaleem.notifications`,
       `django.request` and a gunicorn access line rendered through the real
       `gunicorn.conf.py`, as the ADR-0053 tests do.
   - Then add `scrub_sentry_event(event, hint)` to `access_log.py`. Wire it as both
     `before_send` and `before_send_transaction` in `base.py`'s `sentry_sdk.init`. A
     settings test asserts both are set.

   Mutation check: unwire `before_send_transaction`, and the settings test goes red.

6. [ ] **`API_ORIGIN` and the not-configured warning.** Write
   `tests/settings/test_api_origin.py` first:
   - `test_blank_origin_is_not_configured`
   - `test_http_origin_is_not_configured_in_production`
   - `test_https_origin_is_configured`
   - `test_ready_warns_once_naming_the_variable_not_the_value`

   Then add the settings:
   - base: blank;
   - local: `http://api.kaleem.localhost`;
   - production: the https check.

   Add the WARNING in `NotificationsConfig.ready()`.

7. [ ] **Headers and footer in the email adapter.** Write these in
   `tests/test_email_adapter.py` first:
   - `test_switchable_notice_has_both_unsubscribe_headers_and_the_footer_line`
   - `test_mandatory_notice_has_no_unsubscribe_header_and_no_footer_line`
   - `test_blank_api_origin_sends_without_headers_but_with_the_footer_line`
   - `test_header_url_posted_back_switches_the_kind_off` (end to end through the test
     client)

   Then pass `list_unsubscribe` and a `manage_url` flag in `_render`. Add the footer `{% if %}`
   block to `notice.txt` and `notice.html`, with the Arabic entries.

   Mutation check: always pass `one_click=False`, and the header test goes red.

8. [ ] **Sample kinds and the e2e seed.**
   - Write these first:
     - `test_sample_kinds_registered_only_under_debug` (extending `test_sample_kind.py`);
     - `tests/test_seed_e2e_notification_preferences.py`, which checks that the seed is
       idempotent, refuses to run without DEBUG, and sends one email per sample kind to
       the unsubscribe account (with `django_capture_on_commit_callbacks`).
   - Then register `sample_email` and `sample_locked` in `sample.py`.
   - Add the two accounts to `seed_e2e`:
     - `e2e.notice.prefs@kaleem.test`;
     - `e2e.notice.unsubscribe@kaleem.test`.

     Give them no interest and no availability, so matching never touches them.
   - Write `seed_e2e_notification_preferences`: reset both accounts' preferences and
     notices, then `notify()` both sample kinds to the unsubscribe account with a fresh
     dedupe key per run.
   - Append it to `config/e2e_seeds.txt`.
   - Update `kaleem/platform/tests/test_seed_e2e_all.py`.
   - Compile and check the catalog (`test_translation_catalogs.py`).

9. [ ] **Full backend gate.** Run `_tools/backend-gate.sh <wt>`. That covers migrate,
   `makemigrations --check`, coverage, ruff, format, `lint-imports` and mypy.

### Meta

10. [ ] **ADR (number from the conductor):** "One-click unsubscribe is the second
    unauthenticated callback". It covers:
    - the threat model;
    - the signed, expiring, single-purpose token;
    - why the token is in the query string, which is a scoped exception to ADR-0053 §1;
    - the Sentry scrub;
    - GET never changes state;
    - the route is never renamed once mail carries it;
    - the alternative it rejected: an opaque stored token, which needs a table.

    Also add `DJANGO_API_ORIGIN: http://api.kaleem.localhost:8000` to the e2e job's env in
    `ci.yml`, next to `DJANGO_FRONTEND_URL`.

### Dashboard (`dashboard/src/features/notifications/`)

11. [ ] **Baseline.** Build once and record the `initial JS:` line.

12. [ ] **Client and queries.**
    - Write these first: `api.test.ts` (paths, the PUT body), `schemas` parse tests, and
      in `queries.test.tsx`:
      - `test usePreferences fetches once`;
      - `test useSavePreferences writes the response into the cache`.
    - Then extend `api.ts`, `schemas.ts` and `queries.ts`.

13. [ ] **Card.** Write `components/NotificationPreferencesCard.test.tsx` first:
    - the loading, error with retry, empty and success states;
    - a mandatory kind renders "Always on" and no checkbox;
    - Save is disabled until something changes;
    - a save sends only the changed items;
    - a failed save keeps the edits and shows an alert;
    - **a refetch with different data does not overwrite an unsaved edit**, mutation-checked
      by removing the dirty guard;
    - it renders under `dir="rtl"`;
    - jsdom axe passes.

    Then write the card, add the `preferences.*` copy to both locale files, add
    `loadNamespace("notifications")` to the `/account` loader, and place the card after
    `LocalePreferencesCard` in `Account.tsx`.

14. [ ] **Full dashboard gate.** Run `_tools/dashboard-gate.sh <wt>`: tsc, lint, coverage,
    build, the budget check and `check-colors --built`. The `initial JS:` delta against
    step 11 must be 3,000 bytes or less. If it is over, escalate.

### e2e (`dashboard/e2e/`)

15. [ ] **Inbox headers.** Add `waitForMailHeaders(request, {to, subject})` to
    `support/inbox.ts`. It reads `GET /api/v1/message/{ID}/headers`, and its header comment
    names mailpit v1.30.1. Add `accounts/notification-preferences.ts`, and spread it into
    `fixtures.ts`.

16. [ ] **`notification-preferences.spec.ts`.** It runs serially. Two flows, as in the
    spec: the opt-out persists, and the mailpit unsubscribe link works (with a cookie-less
    `request.newContext()`).
    - The header states what is not covered: real providers, DKIM, Safari.
    - Run it in an e2e slot if one is free. CI is the authority.
    - Mutation checks:
      - drop `enabled` from the PUT, and flow 1 goes red after the reload;
      - mint the header for mandatory kinds too, and flow 2's no-header assertion goes red.
    - Re-run `reflow`, `touch-targets` and `arabic-sweep`. `/account` now has a populated
      card.

17. [ ] **Hand-back.** For each worktree:
    - merge `origin/main` (never rebase) and re-run the full gates;
    - run `gitleaks-range.sh`;
    - run the floor-touch grep;
    - confirm the tree is clean.

    Then send the runbook section 3 block, with these needs:
    - env var `DJANGO_API_ORIGIN` (`hg-vps-env`, at the final setup step; the unit ships
      "not configured" without it);
    - `hg-arabic-review`.

    Close-out notes for the conductor:
    - `docs/architecture/notifications.md`: a preferences and unsubscribe section;
    - CLAUDE.md D3 row: `notifications` — preferences, 2 flows, and what is not covered;
    - a journal line.

## Risks

- **A dependency branch changes after the merge.** Re-merge it, and re-run steps 7 and 9.
  If `ntf-email-foundation`'s `_render` or templates are reshaped, step 7 is redone on top
  of them. It is not patched around.
- **mailpit's headers endpoint differs in v1.30.1.** Check it in step 15 against the pinned
  image before writing the flow. If it differs, read the raw source (`/api/v1/message/{ID}/raw`)
  and parse the two headers.
- **The worker sends the seed's mail before mailpit is ready, or not at all.** The CI job
  already runs a worker probe. The flow waits up to `ARRIVAL_TIMEOUT_MS` and names the
  recipient on failure.
- **A Sentry SDK upgrade renames the event keys.** The scrub test uses the SDK's real
  event shape, captured through `sentry_sdk` with a test transport, not a hand-built dict.
- **Under DEBUG, the sample kinds show on every account's card.** That is intended: the
  sweeps then measure a populated card. Staging never sees them (`DEBUG=False`).
- **The owner picks Q1(b) or Q2(b).** The spec's open-questions section sizes each one.
  Re-plan before step 1. Do not build (b) on speculation.
- **Production has no `DJANGO_API_ORIGIN` until the setup step.** Notices then go out
  without the header. The WARNING says so at every start, and the footer link to the card
  still works.

## Verification

- **Per step:** the named tests go red first, then green. Each mutation check is recorded
  with its failure line.
- **Backend:** the full `backend-gate.sh` exits 0, and `makemigrations --check` reports no
  changes.
- **Dashboard:** the full `dashboard-gate.sh` exits 0, and the `initial JS:` delta is at
  most 3,000 bytes, reported before and after.
- **e2e:** both flows pass in CI, and the log shows `notification-preferences.spec.ts`. The
  existing sweeps stay green.
- **Staging (protocol step 11, by the conductor):** an agent Playwright click-through of
  the card in both themes, Arabic RTL and 320px. A real-inbox check of the header is owed
  once `DJANGO_API_ORIGIN` and SMTP are set at the final setup step.
