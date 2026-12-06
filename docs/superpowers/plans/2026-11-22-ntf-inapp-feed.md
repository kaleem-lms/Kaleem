---
spec: docs/superpowers/specs/2026-11-22-ntf-inapp-feed-design.md
status: approved
---

## Setup

Worktrees, each on `feat/ntf-inapp-feed`:

- `kaleem-worktrees/backend-ntf-inapp-feed` and `kaleem-worktrees/dashboard-ntf-inapp-feed`,
  created from `origin/main` as runbook section 1 describes;
- `kaleem-worktrees/meta-ntf-inapp-feed`, where this plan lives.

How the work runs:

- Gates run only through `_tools/backend-gate.sh` and `_tools/dashboard-gate.sh`.
- Every step starts with a failing test (D3). Every regression test is mutation-checked:
  revert the fix and watch it go red.
- Floors are not touched (dec-floor-ownership).
- No migration.
- Before hand-back, merge `origin/main` into each worktree. Never rebase.

Shared files this unit edits, so the conductor can order merges:

- backend `config/e2e_seeds.txt` (one appended line);
- backend `kaleem/identity/management/commands/seed_e2e.py` (two accounts);
- dashboard `src/features/shell/AppTopbar.tsx`;
- dashboard `src/lib/i18n-namespaces.ts` (one entry);
- dashboard `src/ui/locale-toggle.tsx` (step 6, only if it is needed);
- dashboard `e2e/fixtures.ts` (one spread).

## Steps

### Backend (`backend/kaleem/notifications/`, tests in `tests/`)

1. [ ] **Feed services.** Write `tests/test_feed.py` first:
   - `test_feed_holds_only_the_callers_rows`
   - `test_feed_excludes_in_app_false_rows`
   - `test_feed_excludes_a_kind_no_longer_registered` (uses `fresh_kinds`)
   - `test_feed_is_newest_first`
   - `test_unread_count_matches_the_unread_feed_rows`
   - `test_mark_read_sets_read_at_once` (a second call keeps the first timestamp)
   - `test_mark_read_of_another_persons_row_is_not_found`
   - `test_mark_read_of_a_row_outside_the_feed_is_not_found`
   - `test_mark_all_read_stops_at_up_to_id`
   - `test_mark_all_read_leaves_other_people_alone`

   Then write `feed.py`, re-exported from `services.py`. It holds the shared `_feed_rows(user_id)` queryset:

   ```
   recipient_id=user_id, in_app=True, kind__in=<registered keys>
   ```

   It also holds `list_feed`, the frozen `FeedItem` with `feed_item(row)`, `unread_count`,
   `mark_read` (raises `NotFoundError(pgettext_lazy("error resource", "Notification"))`)
   and `mark_all_read(*, up_to_id)`. Every write is one conditional
   `.filter(read_at__isnull=True).update(read_at=now)`.

   Mutation checks:
   - remove `recipient_id` from `_feed_rows`, and the own-rows tests go red;
   - remove `read_at__isnull`, and `test_mark_read_sets_read_at_once` goes red.

2. [ ] **API.** Write `tests/test_feed_api.py` first:
   - `test_list_returns_items_with_title_link_and_times`
   - `test_title_follows_accept_language` (`ar` and `en`)
   - `test_list_is_cursor_paged_and_stable_when_a_row_arrives`
   - `test_list_query_count_is_bounded` (`django_assert_max_num_queries`, 5 rows and 25 rows)
   - `test_unread_count`
   - `test_mark_read_is_204_and_idempotent`
   - `test_mark_read_404_is_identical_for_missing_and_foreign` (compare bodies)
   - `test_read_all_marks_up_to_id_only`
   - `test_read_all_rejects_bad_up_to_id`, parametrised over: missing, `0`, `-1`, `"x"`,
     `true` and a list body. Each gives 400, `validation_error` and `field == "up_to_id"`.
   - `test_anonymous_is_403_not_authenticated`
   - `test_post_without_csrf_token_is_refused` (`APIClient(enforce_csrf_checks=True)`)

   Then write `api/serializers.py`, `api/views.py` (`APIView`s, the same shape as
   messaging's) and `api/urls.py`:
   - `""` → `feed`
   - `"unread-count/"` → `unread-count`
   - `"<int:notification_id>/read/"` → `read`
   - `"read-all/"` → `read-all`

   The list uses a `NewestFirstCursorPagination` subclass with `page_size = 20`.
   `test_api_versioning_is_enforced.py` and `test_module_scaffolds.py` must stay green
   unchanged.

3. [ ] **Sample kind and e2e seed.** Write the tests first:
   - `tests/test_sample_kind.py`:
     - `test_registered_only_under_debug`. Call `register_sample_kind(debug=...)` against
       `fresh_kinds`; do not re-run `ready()`.
     - `test_sample_kind_is_in_app_only`
   - `tests/test_seed_e2e_notifications.py`:
     - `test_refuses_without_debug`
     - `test_seeds_three_per_account_oldest_read`
     - `test_second_run_converges`
   - Extend `kaleem/identity/tests/test_seed_e2e.py` with the two new accounts.

   Then:
   - write `sample.py` with `register_sample_kind(*, debug: bool)`, called from
     `NotificationsConfig.ready()` with `settings.DEBUG`;
   - add `NOTICES_EMAIL = "e2e.notices@kaleem.test"` and
     `NOTICES_READER_EMAIL = "e2e.notices.reader@kaleem.test"` to identity's `seed_e2e`, each
     a verified `StudentProfile` with no subscription, interest or availability;
   - write `management/commands/seed_e2e_notifications.py`. It is DEBUG-guarded. For each
     account it deletes that account's rows, then calls `notify("notifications.sample", ...)`
     three times with dedupe keys `e2e:1` to `e2e:3` and links `/schedule`, `/account` and
     `/`, then marks `e2e:1` read;
   - append `seed_e2e_notifications` to `config/e2e_seeds.txt`.

4. [ ] **Catalog.** Run `makemessages -l ar` for `notifications`. Fill in the Arabic for the
   sample title and the `Notification` error resource. Then run `compilemessages`.
   `tests/test_translation_catalogs.py` and `tests/test_error_messages_are_translatable.py`
   must stay green. Then run the full backend gate:

   ```
   _tools/backend-gate.sh <wt>
   ```

   It covers migrate, `makemigrations --check` (expected: no changes), pytest with
   coverage, ruff, format and lint-imports. mypy runs in CI.

### Dashboard (`dashboard/src/`)

5. [ ] **Baseline measurement, before any UI change.**
   - Build with `pnpm build` inside `dashboard-gate.sh` and record the `initial JS:` line.
   - Measure the topbar row at 320×800 in `en` and `ar` with `e2e/support/measure.ts`'s
     `widestOverflow`, plus the cluster's `getBoundingClientRect().width`. Use the e2e slot
     from runbook section 2, or `pnpm preview` with a stubbed `me`.
   - Write both numbers into the PR description. If the slack is 50px or more in both
     locales, skip step 6.

6. [ ] **Topbar room (only if step 5 says so).** Write a test first in
   `src/ui/toggles.test.tsx`:
   - `LocaleToggle compact hides the label below sm and keeps the accessible name`
     (assert on the class and on the name);
   - the default keeps the label.

   Then add the `compact` prop. `AppTopbar` passes it, and `AuthLayout` does not.

7. [ ] **API client and queries.** Write `features/notifications/queries.test.tsx` first:
   - `useUnreadCount polls every 30 s` (fake timers)
   - `a failed poll keeps the last count`
   - `useFeed pages by cursor`
   - `useMarkRead drops the badge without waiting` (optimistic). Mutation-check it by
     reverting the `onMutate`.
   - `useMarkAllRead sends the newest shown id and invalidates the count`

   Then write `api.ts` (relative paths through `@/lib/api`; the cursor is taken from `next`
   the way messaging's `cursorOf` does it), `schemas.ts` and `queries.ts`. Also add
   `relative.ts`, a past-tense `Intl.RelativeTimeFormat` helper, with
   `relative.test.ts` (minutes, hours and days, `ar` and `en`).

8. [ ] **Copy namespace.** Add `locales/en/notifications.json` and
   `locales/ar/notifications.json`. The keys are:
   - `bell`, `bellUnread_one`, `bellUnread_other`
   - `heading`, `markAll`, `unread`, `older`, `empty`, `error`, `retry`

   Add one `FEATURE_CATALOGUES` entry. Update the sorted-key assertions in
   `lib/i18n-namespaces.test.ts` and `locales/parity.test.ts`. The Arabic is marked for
   `hg-arabic-review`.

9. [ ] **Bell and panel.** Write `features/notifications/components/NotificationBell.test.tsx`
   first. Mock with `vi.spyOn(notificationsApi, ...)`, as `AppSidebar.test.tsx` does.
   - `no badge until the first answer`
   - `badge and name at 3`
   - `99+ at 120`
   - `Enter opens and focus moves into the panel`
   - `Escape closes and focus returns to the bell`
   - `loading, empty and error with retry`
   - `unread marker is text, not colour alone`
   - `choosing an item marks it read and navigates`
   - `a link that is not app-relative renders as text`
   - `Show older fetches the next page`
   - `no axe violations with the panel open` (jest-axe)

   Then build it with `radix-ui` `Popover`:
   - `Button size="icon"`;
   - lucide `Bell`;
   - the badge `aria-hidden`;
   - panel `w-[min(22rem,calc(100vw-2rem))]`, `collisionPadding={16}`;
   - tokens only, logical properties only. `check-colors` must pass.

10. [ ] **Lazy wiring in the topbar.** Write tests first:
    - `AppTopbar.test.tsx`:
      - `renders the bell once its namespace has loaded`
      - `reserves a 44px slot while loading`
      - `a rejected bell import renders nothing and does not throw`
    - `AppShell.test.tsx`: add a default `unreadCount` spy so no test depends on the
      network.

    Then add a `NotificationBellSlot` in `features/shell/` that calls `React.lazy` on:

    ```
    Promise.all([import("@/features/notifications/components/NotificationBell"), loadNamespace("notifications")])
    ```

    with `.catch(() => ({ default: () => null }))`. Put it first in the `ms-auto` cluster.
    Mutation check: remove the `.catch`, and the "rejected import" test goes red.

11. [ ] **Full dashboard gate.** Run `_tools/dashboard-gate.sh <wt>`: tsc, lint, coverage,
    build, the budget check and `check-colors --built`. Record the `initial JS:` line and
    report it against step 5's: the delta must be 1,000 bytes or less. If it is over,
    escalate. Do not move more code into the entry chunk to compensate.

### e2e (`dashboard/e2e/`)

12. [ ] **Notifications spec.**
    - Add `e2e/accounts/notifications.ts` (`notices`, `noticesReader`) and spread it into
      `ACCOUNTS` in `fixtures.ts`.
    - Write `e2e/notifications.spec.ts` with `describe.configure({ mode: "serial" })` and
      the four flows in the spec's test plan: badge, keyboard, RTL + 320 reflow + axe in
      both themes (settle the popover's animation before scanning), and read-state-persists
      on the reader account.
    - The header states what is not covered, and that flow 4 needs a fresh seed.
    - Grep the suite for hardcoded topbar control counts or `getByRole("button")` indexes in
      the header, and update any (the CLAUDE.md control-bar lesson).
    - Run it in an e2e slot if one is free. CI is the authority.
    - Mutation checks:
      - remove `read_at` from the mark-read update, and flow 4 goes red after the reload;
      - remove the panel's width cap, and flow 3's on-screen assertion goes red.

13. [ ] **Hand-back.** For each worktree:
    - merge `origin/main` (never rebase) and re-run the full gates;
    - run `gitleaks-range.sh`;
    - run the floor-touch grep;
    - confirm the tree is clean.

    Then send the hand-back block from runbook section 3, with the before/after `initial JS:`
    lines and every mutation check result.

    Close-out notes for the conductor:
    - `docs/architecture/notifications.md`: add a feed section, and change the `in_app` row
      of the channels table;
    - CLAUDE.md D3 row: `notifications` — in-app feed, 4 flows, and what is not covered;
    - a journal line.

## Risks

- **The topbar still overflows in one locale.** The reflow sweep catches it on every
  authed route. The fallback is the spec's rule: the language label gives way. If even
  that is not enough, stop and escalate. Do not hide a control without a decision.
- **The bundle goes over 1,000 bytes.** The only shell code is the lazy wrapper. If
  `Popover` or the query still lands in the initial chunk, check the build's chunk graph:
  an accidental barrel import (`@/features/notifications`) is the usual cause.
- **`Popover` positioning in RTL at 320px.** Flow 3 asserts the panel's on-screen
  geometry, not only axe, because `boundingBox` checks passing on a half-visible panel is
  exactly the C5 lesson.
- **The sample kind leaking past `DEBUG`.** `test_registered_only_under_debug` pins it.
  Staging runs production settings with `DEBUG=False`.
- **The seed and other specs.** The two accounts are new and owned by this spec alone. No
  other seed's global sweep (`sync_match_requests`) can touch them: they have no interest
  and no availability.
- **A merge with `ana-foundation`** (merge_after). If it also edits `AppTopbar.tsx` or
  `i18n-namespaces.ts`, the conductor merges it first and this branch merges `origin/main`
  again.
- **Empty on staging.** Until a producer lands, the staging click-through can only verify
  the empty state, the bell, keyboard, RTL and 320px. The populated feed is verified by
  e2e and again by the first producer's staging check.

## Verification

- **Per step:** the named tests go red first, then green. Each mutation check is recorded
  with its failure line.
- **Backend:** the full `backend-gate.sh` exits 0. `makemigrations --check` reports no
  changes.
- **Dashboard:** the full `dashboard-gate.sh` exits 0. The `initial JS:` delta is
  1,000 bytes or less, reported before and after.
- **e2e:** the four flows of `notifications.spec.ts` pass in CI. The existing `reflow`,
  `touch-targets` and `arabic-sweep` specs stay green with the bell present, and the log
  shows the new spec names.
- **Staging (step 11 of the protocol, by the conductor):** an agent Playwright
  click-through in both themes, Arabic RTL and 320px. Owner Arabic review is batched under
  `hg-arabic-review`.
