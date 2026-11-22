---
name: adm-families-and-subscriptions
phase: v1 (wave 2, admin stream)
modules: [identity, billing, platform, dashboard features/admin]
status: approved
created: 2026-11-22
closed: null
---

## Goal

Staff cannot see a family today without Django admin, which ADR-0057 limits to
break-glass use. When a parent writes in ("my child can't book", "why was I charged?"),
staff need to find the family and see, on one read-only page:

- who the parent is;
- which children are linked;
- which invite codes are outstanding;
- the subscription's state, including dunning (`past_due`, `unpaid`) and open billing
  incidents.

This unit adds that page under `/staff`. Every staff read is written to an audit log, so
there is a record of who looked at which family and when. Nothing on the page changes
anything. Money actions (refund, comp, plan change) and link changes are out of scope.

## User flow

1. A staff user opens **Staff → Families** (`/staff/families`). The page shows a search
   box and one line saying what it searches: names and email addresses of parents and
   their children.
2. They type at least 3 characters and submit. The query goes into the URL
   (`?q=`), so Back and reload keep it. Results list each matching parent, with their
   name, email and number of linked children. A match on a child returns that child's
   parent. At most 20 results are shown. When there are more, one line asks staff to
   narrow the search.
3. Fewer than 3 characters shows an inline field error, and no request is sent. No match
   shows "No family matches". A failed request shows the shared error state with a retry.
4. Selecting a result opens `/staff/families/<parent user id>`, which has four sections:
   - **Parent:** name, email, whether the email is verified, and the join date.
   - **Children:** each child's name, email, verified flag, and coverage. Coverage is
     "Covered by the family plan", "Own subscription" or "Not covered".
   - **Invites:** the 10 newest invite codes, each shown as *active until <time>*, *used*
     or *expired*. The code itself is never shown.
   - **Subscription:** the current subscription's plan type, sessions per cycle, status,
     period end and whether it cancels at period end. A `past_due` or `unpaid` status
     gets a callout that explains what it means for the family. Open billing incidents
     for the parent and the children are listed by kind, severity, count and the times
     first and last seen. Below that is the subscription history.
5. An id that is not a parent (an unknown id, a non-parent or an erased account) shows
   "Family not found" and a link back to search.
6. Non-staff never reach any of this. The existing `/staff` guard sends them to `/`.
   Every endpoint also answers 403 on its own (`IsStaff`, ADR-0057).

## Data model delta

One new table in `platform`. It is additive, so the previous release ignores it
(expand only).

```
platform.StaffRead
  id               bigint PK
  actor_id         bigint          -- the staff user's id; no FK (platform holds no user FK, as DomainEvent)
  action           varchar(100)    -- "<app_label>.<name>", e.g. "identity.staff_family_viewed"
  subject_user_ids bigint[]        -- the people whose data was returned; GIN index
  occurred_at      timestamptz     -- indexed; default now
```

Migration `platform/0002_staffread` (the conductor confirms the number). Identity and
billing need no migration.

**Personal data (ADR-0023).**

- **What staff see:** for parents and children, the name, email, email-verified flag and
  join date. Children's coverage. Invite state and expiry, never the code. Subscription
  status, plan type, period end and history. Incident kind, severity, count and times,
  never the incident `detail` payload or provider ids.
- **Withheld:** birthdate, `StudentProfile.notes`, teacher-gender preferences, timezone,
  language and every provider (Stripe) id.
- **Why:** to answer a family's support request.
- **Who sees it:** `is_staff` users only.
- **What the log holds:** user ids, an action name and a time. No names, no emails and no
  search text.
- **How long:** see Q2; the proposal is 12 months.
- **Who reads the log:** in this unit, nobody reads it in the app; see Q2.
- **Export and erase:** the log joins the personal-data registry as `platform.staff_reads`
  (ADR-0048).
  - Export: a person's file lists the reads that named them, as action and time. It does
    not name the staff member.
  - Erase: deletes every row that names the person, as actor or as subject. This follows
    the `platform.events` precedent, and the data that was read is gone by then anyway.

## API delta

All routes are under `/api/v1/`, GET only, and use `permission_classes = [IsStaff]`. A
signed-out caller gets 403 `not_authenticated`, and a non-staff caller gets 403
`permission_denied`. Each successful response writes exactly one `StaffRead` in the same
transaction. If that write fails, the request fails: no audit row means no data.

| Route | Module | Audit action |
| --- | --- | --- |
| `identity/staff/families/?q=` | identity | `identity.staff_family_search`. The subjects are the returned parents. |
| `identity/staff/families/<parent_user_id>/` | identity | `identity.staff_family_viewed`. The subjects are the parent and the children. |
| `billing/staff/families/<parent_user_id>/` | billing | `billing.staff_family_billing_viewed`. The subjects are the parent and the children. |

- **Search** `q` is trimmed and must be 3 to 100 characters, otherwise 400
  `validation_error` (gettext, with an Arabic entry). It matches `icontains` on a parent's
  or a linked child's `email` or `full_name`. Accounts with `erased_at` set are excluded.
  Results are ordered by name and then id.
  Response: `{"results": [{"user_id", "full_name", "email", "child_count"}], "truncated": bool}`,
  with at most 20 results.
  The query string is never logged (ADR-0053), so an email typed into `q` does not reach
  the access logs.
- **Family** (404 `not_found` when the user is not a live parent):
  ```
  {"parent": {"user_id", "full_name", "email", "verified", "date_joined"},
   "children": [{"user_id", "full_name", "email", "verified"}],
   "invites": [{"state": "active"|"used"|"expired", "expires_at"}]}   // newest 10
  ```
- **Family billing** (404 `not_found` on the same rule, checked through
  `identity.services`):
  ```
  {"current": Subscription|null, "history": [Subscription],          // existing SubscriptionSerializer shape
   "children": [{"user_id", "covered_by": "family"|"own"|null}],
   "open_incidents": [{"kind", "severity", "occurrences", "first_seen_at", "last_seen_at"}]}
  ```
  `covered_by` uses the same rule as `is_entitled_to`. `own` means a paid-through
  subscription of the child's own. `family` means a linked parent's paid-through family
  plan.

## Frontend

- **Routes:** `src/routes/_authed/staff/families/index.tsx` (search) and
  `src/routes/_authed/staff/families/$parentId.tsx` (detail). Both nest under the
  existing `staff.tsx` guard, so only staff can open them.
  - Each `loader` awaits `loadNamespace("staffFamilies")`. That is a new lazy catalogue
    with `en` and `ar` twins.
  - `autoCodeSplitting` keeps both page components out of the entry chunk.
  - `validateSearch` is a plain function, not zod, so the route definitions stay small.
- **Staff home:** `StaffHomePage` gains a link to Families. This is the first staff
  tool, and later admin units add theirs beside it.
- **Code** lives in `src/features/admin/families/`: `api.ts`, `queries.ts`, zod
  `schemas.ts` and `components/`. Pages live in `src/routes/_authed/-pages/`.
  `features/admin/index.ts` must **not** re-export it, because `staff.tsx` imports that
  index into the entry chunk.
- **States:** idle prompt, loading, empty, truncated, error with retry and not found. The
  detail page fetches the family and its billing as two queries, and each section shows
  its own loading and error state.
- **Display:**
  - Status names and incident kinds reuse the billing feature's labels where they exist.
  - Times are shown in the viewer's locale and timezone.
  - Emails sit in `<bdi dir="ltr">`.
- **Constraints:** existing `@/ui` primitives and tokens only, WCAG 2.2 AA, and RTL
  through logical properties.
- **Bundle:** at most +1,000 bytes of initial JS against `check-bundle-budget.mjs`. The
  hand-back reports the before and after figures.

## Module boundaries

- **identity** owns search and family detail through new functions in
  `identity/services.py`: `staff_search_families` and `staff_get_family`.
- **billing** owns the billing view through `billing/services.py`
  (`staff_get_family_billing`). It reaches the family only through `identity.services`
  (`get_parent_profile`, `get_children`), which its contract already permits.
- **platform** owns `StaffRead` and `staff_reads.record(actor_id, action,
  subject_user_ids)`. It imports no business module.
- No import-linter contract changes and no events.
- **ADR needed (D8):** a single staff-read audit log in `platform` is a cross-cutting
  decision, because `msg-moderation`, `asm-admin-oversight` and `pay-payout-runs` will
  write to it. This unit writes the ADR, and the conductor allocates its number.

## Implementation notes (where the build differs from the text above)

Recorded at hand-back, 2026-11-22. None changes what staff see or what is audited.

- **One route, not two.** The search and the family page are one file route with an
  optional segment, `/staff/families/{-$parentId}`, so the URLs are exactly those above.
  Two route files cost 2,456 bytes of initial JS (two entry-chunk route stubs of about 600
  bytes each, two route-tree entries, and the shared-chunk reshuffle they cause); one
  costs 1,524 (below). The page component for both loads lazily.
- **A search that finds nobody writes no audit row.** `staff_reads.record` refuses an empty
  subject list, and a response that returns nobody's data has nobody to name. The audit
  test plan's "one `StaffRead` per successful response" holds for every response that
  returns a person.
- **Status and incident labels are the staff page's own.** The billing feature's status
  strings are written to the payer ("Payment failed, please update your card"), so the
  staff page names the status neutrally ("Past due") in its own catalogue instead of
  reusing them.
- **Staff home** shows a "Families" link. Its label is `staffFamilies:title`, and the
  `staffFamilies` catalogue loads on the `/staff` layout route (after the guard) rather than
  on the families route, so no staff text stays in `common.json`. That saved 97 bytes of
  initial JS against keeping the label in the global catalogue; a second loader on the staff
  index instead saved only 17. A longer description cost 200 bytes and was dropped.
- **The search announces its outcome** (WCAG 4.1.3, found at review): an always-mounted
  polite status region says how many families were found, that none matched, or that only
  the first 20 are shown. The empty state has no role, and the truncation notice is a live
  region inserted at the moment it speaks, which screen readers often skip.
- **The staff Family page's coverage** comes from the billing request, so each child shows
  "Loading" or "Unavailable" for coverage alone when billing is slow or failing, without
  hiding the child.
- **Bundle, measured** with `check-bundle-budget.mjs`'s own rule (the entry and every
  `modulepreload`), on dashboard `origin/main` 756146c and again on the unmerged
  `rch-dashboard-code-splitting` branch 5701396:

  | Base | Before | After | Added |
  | --- | --- | --- | --- |
  | `origin/main` | 579,807 B | 581,331 B | 1,524 B |
  | with code-splitting | 550,953 B | 552,477 B | 1,524 B |
  | dashboard `origin/main` c7bce31 (code-splitting landed), after review | 550,953 B | 552,380 B | 1,427 B |

  Composition of the 1,524: the route's entry stub 675, the route-tree entry and strings
  317, the shared `react-query` chunk splitting in two because this feature reads but
  never mutates 361, the `staffFamilies` catalogue entry 126, the catalogue's own shared
  strings 48. That is 524 bytes over the 1,000-byte allowance in the unit's brief. A new
  lazy route plus a new catalogue costs about this much, whatever the route does. The
  conductor has since raised the per-unit allowance to 3,000 bytes (the 580,000 budget is
  unchanged); moving the staff-home label out of `common.json` took the unit to 1,427.

## Out of scope

- Any staff write: unlinking a child, revoking an invite, resending a verification,
  editing a profile, and every money action (refund, comp, plan change, cancel).
- A screen for reading the audit log (see Q2).
- Students with no parent. They are not a family, and a student view is a separate unit.
- Teachers, sessions and the earnings ledger.
- Changes to Django admin.

## Test plan

**Backend (pytest, written first):**

- **Permissions.** Each endpoint: anonymous gets 403 `not_authenticated`, a parent, a
  teacher and a student get 403 `permission_denied`, staff get 200. A refused request
  writes no `StaffRead`.
- **Search:**
  - matches on a parent's name and email, and on a child's name and email (the child
    match returns the parent);
  - is case-insensitive;
  - excludes erased accounts and non-parents;
  - 2 characters and 101 characters give 400 `validation_error`;
  - 21 matches give 20 results with `truncated: true`;
  - one `StaffRead` with the returned parent ids, and no query text stored anywhere.
- **Family:**
  - parent and children fields exactly as specified;
  - invite state for active, used and expired;
  - the code never appears (asserted over the raw body);
  - newest 10 only;
  - 404 for an unknown id, a non-parent and an erased parent;
  - one `StaffRead` naming the parent and the children;
  - no birthdate or notes in the body.
- **Billing:**
  - `current` and `history` for `active`, `past_due`, `unpaid`, and `canceled` inside
    its paid period;
  - `covered_by` is `family`, `own` and `null`;
  - open incidents for the parent and the children, with resolved ones excluded and no
    `detail` or provider id in the body;
  - 404 rule;
  - one `StaffRead`.
- **Audit:**
  - a failed audit write fails the request (500) and returns no data;
  - the contract helper passes for `platform.staff_reads`;
  - `purge_expired` deletes rows past retention and keeps newer ones;
  - the coverage guard knows the model.
- **Mutation checks:** remove `IsStaff`, drop the `record` call, return the invite code.
  Each change must turn a test red.

**Dashboard (vitest):** schemas parse each response. Search page: a short query sends no
request, empty and truncated states, and `q` round-trips the URL. Detail page: every
section's loading, error and not-found states, coverage labels, the dunning callout for
`past_due` and `unpaid` only, and no invite code. Staff home shows the Families link.
The `ar` parity test covers the new catalogue.

**e2e (`e2e/staff-families.spec.ts`, budget 25 s), using existing seeds and no new
fixture:**

1. Staff open Families, search `e2e.pastdue`, open "E2E Past Due", and see the child
   "E2E Billing Child", the status "Past due" and the dunning callout. After a reload,
   the page is still there.
2. A parent calls the three endpoints with `page.request` and gets 403
   `permission_denied`. Opening `/staff/families` as a parent lands on `/`.

`/staff/families` joins the Arabic and reflow sweeps through `e2e/routes/admin.ts`. The
detail route needs a seeded id, so flow 1 covers it in both themes and in `ar`. That the
audit row is written is a backend test, because Playwright cannot see the table.

## Decisions (owner approval, 2026-11-22)

The owner approved this spec on 2026-11-22 and answered the four questions below as
recommended. Each answer is the proposal as written in the question.

- **Q1.** Staff see a child's name, email, verified flag and coverage only. Birthdate,
  `StudentProfile.notes` and preferences are withheld. There is no "under 18" flag.
- **Q2.** The audit log is kept 12 months. A person's rows are deleted when they are
  erased. There is no in-app screen for reading the log in v1.
- **Q3.** Every staff user may search every family.
- **Q4.** The unit is read-only. Any staff write, and anything that touches money, is a
  later unit.

Conductor allocations: ADR-0069 records the shared staff-read audit log; the migration is
`platform/0002_staffread`; the purge task ships without a beat entry, and its follow-up
beat slot is 04:23.

## Open questions (answered above; kept for the record)

- **Q1. What staff see about a child.** The proposal is name, email, verified flag and
  coverage. Birthdate (age), `StudentProfile.notes` and preferences are withheld. Is
  that the right line? If staff need to know whether a child is a minor, an "under 18"
  flag would show that without the birthdate.
- **Q2. The audit log.**
  - Retention: the proposal is 12 months.
  - Erasure: the proposal is that erasing a person deletes the rows that name them.
    The alternative is to keep them for accountability.
  - Who reads it: the proposal is nobody in the app for now; you read it through the
    Django shell on request, and a later unit can add a screen.

  Are all three acceptable?
- **Q3. Who may search.** Every staff user can search every family. There are no staff
  tiers. Is that acceptable for v1?
- **Q4. Read-only confirmed.** No staff action in this unit changes a family or money.
  Each such action is a later unit that comes back to you (and to a stripe-clock run if
  it touches money).

The `hg-arabic-review` batch reviews the Arabic copy. It holds this spec's closure, not
its merge.
