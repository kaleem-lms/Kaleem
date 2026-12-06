---
name: ntf-inapp-feed
phase: v1 (wave 4, notifications stream)
modules: [notifications, shell]
status: approved
approved: 2026-11-22
created: 2026-11-22
closed: null
---

## Goal

`ntf-core` stores one `Notification` row per notice per person. The in-app channel is
that row. Nothing reads it yet: `kaleem/notifications/api/urls.py` is empty on backend
`origin/main`. `read_at` exists, and the model says "written by the in-app feed unit".
This unit adds the reader:

- an **own-rows API**: list, unread count, mark one read and mark all read;
- a **bell in the app topbar**. It polls the unread count, shows a badge and opens a
  panel listing the person's notices. It must fit the 320px topbar.

Decisions it rests on: `D-ntf-channels` (email, in-app and push, answered 2026-10-25),
`dec-retention-new-domains` (the 90-day log, already enforced by `ntf-core`),
`dec-spec-approval`. No decision is open.

## User flow

The flow is the same for every signed-in role, staff included. Everyone sees only the
notices addressed to them (see "Children" below).

1. The topbar shows a bell. If the person has unread notices, a badge shows the count.
   The badge reads `99+` above 99. The button's accessible name carries the count
   ("Notifications, 3 unread"), because the badge is hidden from screen readers. The count
   is polled every 30 s while the tab is visible, which is the same interval as the
   Messages badge. React Query pauses the poll in a hidden tab and refetches on focus.
2. A tap or Enter opens a panel anchored to the bell. Focus moves into the panel. The
   panel has:
   - the heading "Notifications";
   - a "Mark all as read" button, shown only while something is unread;
   - the list, newest first. Each item has its title, a relative time ("3 hours ago") and,
     if unread, a dot plus visually hidden "Unread" text, so the state is not shown by
     colour alone.
3. Choosing an item marks it read and navigates to its link, and the panel closes. Nothing
   waits for the request: the cache is updated optimistically. If the request fails, the
   item is still unread on the next fetch. That is visible, and nothing is lost.
4. "Mark all as read" marks every unread notice up to the newest one the panel has shown.
   A notice that arrives after the list loaded stays unread.
5. "Show older" loads the next page (20 per page) when there is one.
6. Escape, a click outside or a second tap on the bell closes the panel. Focus returns to
   the bell (WCAG 2.4.3).
7. Read state is stored on the server, so it survives a reload, a new tab and a new
   device.

States: loading (a spinner), empty ("No notifications yet."), error ("Couldn't load your
notifications." with "Try again"), and success. The unread poll fails quietly: the badge
keeps its last value, the same rule as the Messages badge. The panel's error is never
silent.

**Children.** A child with an account sees the notices addressed to that child, exactly
as any other person sees their own. This unit adds **no rule** about children. A parent's
bell shows the parent's own rows only, never a child's feed. Whether a parent is also sent
a child's lesson notices is decided by each producer, through `notify()`'s recipients
(`D-ntf-parent-recipients`), not by this feed.

**The feed is empty in production until a producer lands.** No producer calls `notify()`
on `origin/main` today. Until `ntf-booking-notifications` or another producer merges,
every real bell shows the empty state. The e2e suite uses a sample kind that exists only
under `DEBUG` (see "Data model delta").

## Data model delta

**None. No migration.** The unit only reads `Notification` rows and writes their `read_at`
column. `ntf-core`'s `0001_initial` created both, along with the
`(recipient, -created_at)` index.

What the feed shows is a row that is all of these:

- `recipient = request.user`;
- `in_app = True` (a person who switched the in-app channel off for a kind sees nothing of
  it);
- a `kind` that is still registered. If a producer retires a kind, its rows can no longer
  be titled. They leave the list and the count together, and the 90-day purge removes
  them.

The list and the count use one shared queryset, so they cannot disagree.

**Sample kind (DEBUG only).** `notifications.sample` has channels `{"in_app"}` only, so no
email is sent, and no params. It is registered from `NotificationsConfig.ready()` only when
`settings.DEBUG` is true, which means local development and the CI e2e job
(`config.settings.local`). Staging and production run with `DEBUG=False` and never see
it. Its title is `pgettext_lazy("notification", "A sample notice")`, with an Arabic entry.
Under `DEBUG` it also appears in `get_preferences`, which means on `ntf-preferences`' card
in local and e2e runs only.

**Personal data (ADR-0023).** Nothing new is collected.

- **What:** the rows `ntf-core` already declares. This unit sets `read_at`, which that
  spec already lists ("whether it was read") and which the export hook already includes.
- **Why:** to show the person their own notices and remember which they have read.
- **How long:** unchanged. Rows are deleted 90 days after `created_at`, read or not. An
  unread notice can disappear from the feed.
- **Who sees it:** the recipient, and only the recipient. There is no staff view, no admin
  registration, and no parent view of a child's feed.

**Expand/contract.** Nothing changes in the schema. The new endpoints are additive. The
previous dashboard bundle never calls them. If the new bundle meets the previous backend
during the blue-green window, it gets 404s: the bell shows no badge, and the panel shows
its error state with "Try again".

## API delta

The routes are mounted in `kaleem/notifications/api/urls.py`, which `config/api_router.py`
already includes under `/api/v1/notifications/` (ADR-0029). All of them use session auth
plus CSRF on POST, and `IsAuthenticated`. All of them are scoped to `request.user`.

| Method | Path | Body | Response |
| --- | --- | --- | --- |
| GET | `notifications/` | (none) | Cursor page: `{next, previous, results: [Item]}`, newest first (`-id`), 20 per page, `page_size` up to 100 |
| GET | `notifications/unread-count/` | (none) | `{"count": int}` |
| POST | `notifications/<id>/read/` | (none) | 204. Idempotent: an already-read row keeps its first `read_at` |
| POST | `notifications/read-all/` | `{"up_to_id": int}` | 204. Marks the caller's unread feed rows with `id <= up_to_id` |

`Item` is `{id, kind, title, link, created_at, read_at}`.

- `title` is `str(kind.title)` in the request's language. `LocaleMiddleware` follows the
  `Accept-Language` header that the dashboard sets (the API text contract).
- `params` are **not** exposed. No kind uses them in the feed yet. A producer that needs
  them in the item adds that field in its own unit.
- `created_at` and `read_at` are ISO-8601 UTC. The client formats them.

Errors, each with `error_code`:

- **Another person's id or a missing id:** 404 `not_found`. The response is identical in
  both cases, so it does not reveal whether the row exists. A row that is not in the feed
  (`in_app=False` or a retired kind) gives the same 404.
- **`up_to_id` missing, not a positive integer, or a body that is not an object:** 400
  `validation_error` with `field="up_to_id"`, in the request's language.
- **No session:** 403 `not_authenticated`, from the existing handler.

No throttle. The poll is one indexed count every 30 s per open tab, and the writes are
idempotent.

**Services.** These go in `kaleem/notifications/feed.py` and are re-exported from
`services.py`. They take ids and return frozen dataclasses:

- `list_feed(user_id) -> QuerySet` (the view paginates it);
- `feed_item(row) -> FeedItem`;
- `unread_count(user_id) -> int`;
- `mark_read(user_id, notification_id)`, which raises `NotFoundError`;
- `mark_all_read(user_id, *, up_to_id) -> int`.

Each write is one conditional `UPDATE ... WHERE read_at IS NULL`, so two racing calls keep
the first timestamp.

## Frontend

The bell sits on every authed route that uses `AppShell` (`/_authed/*`), for every role.
There is no new route.

- **`src/features/notifications/`:**
  - `api.ts`, `schemas.ts` and `queries.ts`;
  - `useUnreadCount`: key `["notifications","unread"]`, `refetchInterval: 30_000`,
    `retry: false`;
  - `useFeed`: an infinite query, fetched when the panel opens, `staleTime: 0`;
  - `useMarkRead` and `useMarkAllRead`: both optimistic, and both invalidate the unread
    count;
  - `components/NotificationBell.tsx`: the button, the badge and a Radix `Popover` with
    the list.
- **The link is checked on the client too.** An item renders as a router link only if its
  `link` starts with `/` and not `//`. Otherwise it renders as plain text. The server
  already refuses any other link (`ntf-core`). This is defence in depth.
- **Relative time** uses `Intl.RelativeTimeFormat` in a feature-local helper that formats
  the past. `@/ui/relative-time.ts` clamps to the future and is not changed here (D10).
- **Copy** lives in a new lazy `notifications` namespace, `locales/{en,ar}/notifications.json`,
  registered in `FEATURE_CATALOGUES`. Nothing is added to `common.json`.
- **Bundle (≤ 1,000 bytes on initial JS).** `AppTopbar` renders a `React.lazy` bell. Its
  import resolves only once both of these have loaded:
  - the component chunk;
  - `loadNamespace("notifications")`.

  So the bell never paints without its accessible name. The `Suspense` fallback is an
  inert 44×44 `aria-hidden` box, so the row does not shift when the bell arrives. If the
  import is rejected, the wrapper resolves to a component that renders nothing, so a bell
  failure cannot take the page down. The existing `vite:preloadError` guard still sees a
  stale chunk and reloads once. Only the wrapper lives in the shell. The query, the popover
  and the copy are all in the lazy chunk. The build's `initial JS:` line is reported
  before and after.
- **320px topbar.** At 320px the row has 288px inside its padding. The repo's own
  measurement (the `AppTopbar.tsx` comment and `e2e/reflow.spec.ts`) gives the row without
  the wordmark as hamburger 44 + gap 8 + a 211px cluster = 263px. That leaves about 25px.
  The bell needs 44 + 6 = 50px, so the row would overflow by about 25px in English. (The
  Arabic toggle label "EN" is shorter.)
  - **The rule:** below `sm`, the language toggle shows its icon only. Its accessible name
    is unchanged, and it is still a 44px target. The text returns at `sm`.
  - **How:** an opt-in `compact` prop on `LocaleToggle`, so `AuthLayout`'s use is
    untouched.
  - The plan's first step measures the real row in both locales. If the bell fits without
    this change, the change is not made.
- **Order in the cluster** (inline-start to inline-end): bell, language, theme, separator,
  user menu. Logical properties only.
- **Panel geometry:** `width: min(22rem, 100vw - 2rem)` and `collisionPadding` 16. Every
  item and control is fully on screen at 320px in both directions. This is the C5 lesson:
  a trigger-anchored panel was once measured with 189 of 224px visible.
- **a11y:**
  - The bell has `aria-expanded` and `aria-haspopup="dialog"` (Radix supplies both).
  - The panel is labelled by its heading.
  - Every target is at least 24×24 (SC 2.5.8), and the bell is 44×44.
  - Colours come from tokens only, and focus rings are visible.

## Module boundaries

`notifications` owns the API and the services. It calls nothing new. Its existing edge to
`identity.services` and `platform` is unchanged, and no import-linter contract changes.
On the dashboard, the shell imports `@/features/notifications/components/NotificationBell`
**by path, lazily**, never through the feature barrel. That is the same rule
`features/messaging/unread.ts` follows. No events.

## Out of scope

- Concrete kinds and their `notify()` calls. Each producer unit owns its own.
- Per-kind body text, params in the item, and grouping or coalescing (`msg-notifications`
  coalesces its own).
- Push and live updates. The bell polls. A websocket or SSE feed is not v1.
- Deleting or archiving an item, and marking an item unread.
- The preferences card (`ntf-preferences`).
- A full-page `/notifications` route.
- A partial index for the unread count. That can come later if staging measurement asks
  for it.

## Test plan

**Backend (pytest, `kaleem/notifications/tests/test_feed.py` and `test_feed_api.py`):**

- **The feed holds own rows only.** It excludes other people's rows, `in_app=False` rows
  and rows of a kind that is no longer registered. The order is newest first, and cursor
  pages do not repeat a row when a new one arrives.
- **The count equals the number of unread feed rows** under the same three exclusions.
- **`mark_read`:**
  - it sets `read_at` once, and a second call keeps the first value;
  - another person's id gives 404 `not_found`;
  - a missing id gives a byte-identical 404 body.
- **`mark_all_read`:**
  - it stops at `up_to_id`, so a newer row stays unread;
  - it never touches another person's rows;
  - each bad `up_to_id` (missing, `0`, `-1`, `"x"`, `true`, a list body) gives 400 with
    `field`.
- **Language:** `title` is Arabic with `Accept-Language: ar` and English with `en`.
- **No session:** 403.
- **CSRF:** a POST without the token is refused (`APIClient(enforce_csrf_checks=True)`).
- **Queries:** a page of the list is a bounded number of queries
  (`django_assert_max_num_queries`), whatever the page size.
- **Sample kind:**
  - registered under `DEBUG=True` and not under `DEBUG=False` (the registration function
    is called directly, with `fresh_kinds`);
  - in-app only;
  - `seed_e2e_notifications` refuses to run with `DEBUG=False` and converges on its
    declared state when run twice.
- **Catalog:** `tests/test_translation_catalogs.py` passes with the new Arabic entry.
- **Mutation checks:**
  - drop the `recipient` filter from the shared queryset, and the own-rows tests must go
    red;
  - drop `read_at__isnull` from the update, and the "keeps the first value" test must go
    red.

**Dashboard (vitest):**

- **The bell:**
  - the badge and its name at 0, 3 and 120 (`99+`);
  - nothing is shown until the first answer;
  - a failed poll keeps the last value.
- **The panel:**
  - loading, empty, error with retry, and the list;
  - an unread marker that is not colour alone;
  - "Mark all as read" sends the newest shown id;
  - "Show older" fetches the next cursor;
  - an item with a link that is not app-relative renders without a link.
- **Keyboard:**
  - Enter opens the panel and moves focus inside;
  - Escape closes it and focus returns to the bell.
- **Lazy loading:**
  - the bell renders after the namespace loads;
  - a rejected import renders nothing and does not throw.
- **`AppTopbar` and `AppShell`:** the bell is present. `jest-axe` passes with the panel
  open.
- **`i18n-namespaces.test.ts` and `parity.test.ts`:** both pass with `notifications`
  registered.
- **Mutation check:** revert the optimistic update and the "badge drops without waiting"
  test goes red.

**e2e (Playwright, `dashboard/e2e/notifications.spec.ts`, budget about 30 s).** The seed is
`seed_e2e_notifications`. It uses two dedicated accounts, added to `seed_e2e`:

- `e2e.notices@kaleem.test`, for the read-only flows;
- `e2e.notices.reader@kaleem.test`, for the flow that writes.

Each account gets three sample notices, the oldest already read. The flows run serially:

1. **Badge.** The bell is named "Notifications, 2 unread" and the badge says 2. The panel
   lists 3 items, newest first, two of them marked unread.
2. **Keyboard.** Tab reaches the bell, Enter opens it, focus is inside, Tab walks the items,
   and Escape closes it with focus back on the bell.
3. **RTL, reflow and axe.** In Arabic at 320×800, `widestOverflow` finds nothing with the
   panel closed or open, and the panel and every item are fully on screen. Real-browser
   axe passes on the open panel in light and dark, after the entry animation settles: a
   mid-fade scan once reported 1.02:1.
4. **Read state persists (reader account).**
   - Choosing an unread item navigates to its link. After a reload the badge says 1.
   - "Mark all as read", then a reload: no badge, and every item reads as read.
   - This flow needs a fresh seed, like `reset`. A retry after it has passed once starts
     with nothing unread, and the spec header says so.

The existing `reflow.spec.ts` and `touch-targets` and `arabic-sweep` sweeps now include the
bell on every authed route, for every account they already cover.

**What e2e does not cover:**

- the 30 s poll itself, which is a unit test with fake timers;
- a real producer's notice, which each producer unit adds;
- Safari and iOS. This project has no Apple device (CLAUDE.md D3).

## Open questions

None. The owner approved this spec on 2026-11-22 as written. The two things that were for
the owner at approval, because both are new user-facing behaviour:

- the feed itself, including the rule that every account, a child's included, sees exactly
  its own rows;
- the language toggle becoming icon-only below `sm`, if the measurement shows the bell
  needs the room.

The Arabic copy goes to `hg-arabic-review`. That gate holds this spec's closure, not the
merge.

Owner's answers, recorded 2026-11-22:

- The feed ships as written: a topbar bell with an unread count and a feed panel for every
  role. Every account, a child's included, sees exactly its own notices. A parent never
  sees a child's feed. Which notices reach a parent stays with each producer
  (`D-ntf-parent-recipients`). Polling stays at 30 s.
- The language toggle's text label gives way below `sm` only if the plan's step-5
  measurement shows the row overflows.
- The DEBUG-only `notifications.sample` kind and its seed, with two new dedicated e2e
  accounts, are approved. `seed_e2e` makes the two accounts and `seed_e2e_notifications`
  is appended to `config/e2e_seeds.txt`.
- Bundle: `rch-dashboard-code-splitting` lands first and frees about 29 KB shared by several
  units. This unit may add at most 1,000 bytes to the initial JS (a lazy bell and a lazy
  `notifications` namespace), and reports the figure before and after.
