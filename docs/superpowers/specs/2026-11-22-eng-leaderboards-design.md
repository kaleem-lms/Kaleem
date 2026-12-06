---
name: eng-leaderboards
phase: v1 (wave 5, engagement stream)
modules: [engagement, identity (one read service)]
status: approved
approved: 2026-11-22
created: 2026-11-22
closed: null
---

## Goal

Let a student who chooses to take part compare their month's points with other students who
also chose to, under a generated alias and never under their name. This is roadmap D2's
`get_leaderboard(scope)` and the v1 scope decision's "cohort and global" boards
(`docs/decisions/2026-10-17-v1-scope-supersedes-product-spec.md`, line 216).

Today nobody but the student sees their points: the owner's rule for `eng-points-levels` (its Q5).
A leaderboard ends that rule for the students who join. Many students are children.
**The owner approved this spec on 2026-11-22 and answered every open question** (see
"Owner answers" at the end). `dec-eng-leaderboard` and `dec-safeguarding-under-18` are decided
for this unit.

Read for this spec: backend `origin/main` 86140c5 (`eng-points-levels` merged), dashboard
`origin/main` c7bce31, and meta `origin/master` 1c4d492.

## User flow

**Students: joining.** The new `/leaderboard` page is in the nav for anyone with a student
profile. It explains the board before anything is shared: what others see (an alias, a rank,
the month's points), what they never see (a name, a photo, a teacher, a subject), and that the
student can leave at any time.

1. **An adult joins.** An adult is a user whose recorded birthdate makes them 18 or older
   today. The student presses **Join**. They get an alias such as "Falcon 427" and are on the
   board straight away.
2. **A minor with a linked parent asks to join.** A minor is a user under 18, *or anyone
   with no birthdate*. Children a parent creates have no birthdate today. **Join** becomes
   **Ask my parent**. The membership is `pending_consent`, and the student sees "Waiting for
   your parent's approval", with a way to cancel the request.
3. **A minor with no linked parent** cannot join, because nobody can consent for them. The
   page says so and points to the Family page's invite code. The API returns 403
   `leaderboard_needs_parent`.
4. **Leaving.** **Leave the leaderboard** (with a confirmation) ends the membership at once.
   The student disappears from every board and the alias is released. Joining again gives a
   new alias, and a minor needs consent again.

**Students: viewing.** Only an active member can read a board. Anyone else gets 403
`leaderboard_not_member`, and a pending child is treated as not a member. The read is
reciprocal: you only see other people's rows if you show your own.

5. There are two tabs. **Everyone** lists every active member. **My level** lists members on
   the caller's current level, which is the cohort (Q4). Each board shows the current
   calendar month (UTC): the top 10, then the caller's own rank if they are below 10th.
   - Each row is a rank, an alias and the month's points. The caller's row says "You".
   - Ties share a rank (1, 2, 2, 4) and are listed by alias.
   - A member with no points this month is listed with 0.
6. **A board with fewer than 5 counted members shows no rows.** It says "Not enough people
   have joined yet". This stops a tiny cohort from turning an alias into a person (Q6).

**Parents.** On the Family page, each child has a "Leaderboard" line:

7. If the child asked to join, the parent sees **Approve** and **Decline**. Approving makes
   the child an active member. Declining ends the request.
8. If the child is a member, the parent sees **Remove from leaderboard**, with a
   confirmation. It ends the membership straight away. Any one linked parent can approve or
   remove.
9. Otherwise it shows "Not on the leaderboard". A parent cannot join a child who did not ask.
   Both the child and a parent must agree.

A parent does not see the board itself unless they are a member as a student. No teacher sees
the board or anyone's membership. Staff get no screen in this unit.

**Consent that lapses.** A minor's membership counts only while the parent who consented is
still linked to them. Today a link disappears only when an account is erased. The parent's
erase hook clears `consented_by`, and the board's own check drops the child at once, before
any new unlink feature exists.

## Data model delta

There is one new table, `engagement/0003_leaderboardmembership`. The migration number is the
conductor's to allocate, and `eng-streaks` may also want 0003. The migration is purely
additive: the old release never reads the table, so it is safe in the blue-green window. A
membership is something that happens over time, so it is many rows over time, never a
`OneToOne` (don't-do item 7).

```
User 1──* LeaderboardMembership
  student        FK User, CASCADE
  alias_noun     char(32)    drawn only from ALIAS_NOUNS (a closed list), by construction
  alias_number   PositiveSmallInteger, CHECK 100..999
  status         char: pending_consent | active | ended
  needs_consent  bool        (fixed at join: the student was a minor)
  requested_at   datetime
  consented_by   FK User, SET_NULL, null   (the parent; null for an adult)
  consented_at   datetime null
  ended_at       datetime null
  ended_reason   char blank: left | declined | removed_by_parent
  UNIQUE (student)                    WHERE status <> 'ended'
  UNIQUE (alias_noun, alias_number)   WHERE status <> 'ended'
  CHECK  status <> 'ended' OR ended_at IS NOT NULL
  INDEX  (status)
```

- **Aliases are generated, never typed.** A free-text alias would let a child type their name
  or a phone number, and it would need moderation. An alias is one noun from a closed list of
  about 30 nature words, plus a number from 100 to 999. That makes about 27,000 aliases. The
  server stores the noun's key. The dashboard renders it in the viewer's language
  ("Falcon 427", "صقر 427"). A noun, not an adjective and a noun, avoids Arabic gender
  agreement. The list goes through `hg-arabic-review`.
- **Points are not copied.** A board is computed when it is read. It takes `PointsEntry.amount`
  summed over `occurred_at` in the month, for counted members only. The level cohort reuses
  `points.state_for`'s level rule on each member's all-time total. There is no cache, so
  nothing can go stale after a member leaves.

**Personal data (ADR-0023).**

- *What:* that a student is on the leaderboard, their alias, the dates they asked, were
  approved and left, and which parent consented. The board shows the month's points, which
  are 10 per delivered lesson, so the points equal the lessons that month.
- *Why:* to show the board the student chose to join, and to keep a record of the parent's
  consent for a minor.
- *How long:* the account's lifetime, as for the rest of engagement
  (`dec-retention-new-domains`). Ended rows are kept as the consent record until erasure.
- *Who sees it:*
  - Other active members see the alias, the rank and the month's points.
  - The student sees their own membership.
  - A linked parent sees their child's status.
  - No teacher sees any of it, and no screen shows staff the link between alias and person.

The registry entry is `engagement.leaderboard`, covering `engagement.LeaderboardMembership`:

- **Export:** as a student, each row as
  `{status, alias, requested_at, consented_at, ended_at, ended_reason}`. As a parent, the
  consents they gave, as `{alias, consented_at}`. No ids appear in either.
- **Erase:** deletes the student's rows, and sets `consented_by = null` on rows where the
  user is the consenting parent. The child then drops off the board through the lapse rule.
  Default order. Idempotent.

## API delta

Everything below is under `/api/v1/engagement/`, uses session auth with real CSRF on writes,
and puts `error_code` on every error. Messages go through `pgettext_lazy` and each has an
Arabic catalogue entry.

| Method and path | Who | Result |
| --- | --- | --- |
| `GET leaderboard/membership/` | student | `{status: none\|pending_consent\|active, alias, can_join, blocked_reason: null\|"needs_parent", needs_consent}` |
| `POST leaderboard/membership/` | student | 201 (`active` or `pending_consent`). 403 `leaderboard_needs_parent`. 409 `leaderboard_already_member`. |
| `DELETE leaderboard/membership/` | student | 204. It leaves or cancels a request, and is idempotent. |
| `GET leaderboard/?board=all\|level` | active member | `{board, month, too_few, entries: [{rank, alias, points, is_me}], me: {rank, points}\|null}`. 403 `leaderboard_not_member`. 400 `validation_error` for an unknown board. |
| `GET children/<student_profile_id>/leaderboard/` | that child's parent | `{status, alias, requested_at}` |
| `POST children/<id>/leaderboard/consent/` | that child's parent | 200 active. 409 `leaderboard_no_request`. |
| `DELETE children/<id>/leaderboard/consent/` | that child's parent | 204. It declines a request or removes the child, and is idempotent. |

- `alias` is always `{noun, number}`. **No response in this unit carries a name, an email,
  a user id or a profile id of anyone other than the caller.**
- A user with no student profile gets 403 `permission_denied`, as `me/` does. A parent asking
  about a child who is not theirs gets 404, the same answer as a child that does not exist,
  mirroring `identity.services._get_own_child`.
- Joining runs in `transaction.atomic`, with a `select_for_update` on the caller's open row.
  The alias is drawn at random, and an `IntegrityError` on the alias constraint is retried up
  to 5 times. A sixth clash returns 503 `leaderboard_alias_unavailable`. The pool would need
  about 27,000 members to exhaust it.

**Identity gets one new public service**, `get_adult_user_ids(user_ids, *, today) -> set[int]`.
It returns the ids whose birthdate is recorded and is at least 18 years before `today`.
Engagement never sees a birthdate, only this yes-or-no answer. A user with no birthdate is not
an adult. The other identity reads already exist: `get_student_profile`, `is_parent_of`,
`get_parents_of_students` and `get_children`.

## Frontend

- **Route `/_authed/leaderboard`.** It is code-split automatically (`autoCodeSplitting`). Its
  loader awaits `loadNamespace("leaderboard")`, a new catalogue with `en` and `ar` twins and
  one line in `FEATURE_CATALOGUES`.
- **Nav.** One item in `src/features/shell/nav.ts` (a shared file): `requires: "student"`,
  with lucide's `Trophy` icon. That icon is the only addition to the entry chunk. It must fit
  this unit's +3,000-byte initial-JS allowance (`check-bundle-budget.mjs`).
- **States:**
  - Loading uses `Skeleton`. Errors use `Alert`, with the message chosen by `error_code`.
  - Not a member: an explainer plus **Join** or **Ask my parent**. If joining is blocked: an
    explainer, with a link to `/family`.
  - Pending: a status plus **Cancel request**.
  - Member: two tabs, a ranked list, "Not enough people have joined yet" when there are too
    few rows, and **Leave** behind a `Dialog` confirmation.
- **Family page.** A `ChildLeaderboardConsent` component (in `src/features/engagement/`)
  shows one line per child in the parent's view. The `/family` route's loader also loads the
  `leaderboard` namespace.
- **Accessibility and RTL.**
  - The board is a `<table>` with a caption naming the board and the month.
  - The caller's row carries a visible "You" label, not colour alone.
  - The tabs are buttons with `aria-pressed`.
  - Logical properties only. Numbers go through `Intl.NumberFormat` in the active locale.
  - Every target is at least 24×24.
  - Styles come from tokens only.
- Calls go through `src/lib/api.ts` with relative paths (ADR-0029). Schemas use zod, in
  `src/features/engagement/schemas.ts`.

## Module boundaries

Engagement owns the membership. It imports `kaleem.identity.services` and `kaleem.platform`
(`exceptions`, `personal_data`). The existing contracts allow both, so **no import contract
change and no ADR**. No events are published or subscribed to, and no Celery task or beat
slot is added. Identity gains one read function and no model change.

## Out of scope

- Notifying a parent of a request. They see it on the Family page (`ntf-*` units).
- Per-teacher or per-subject cohorts (Q4).
- An all-time board (Q5).
- Free-text or re-rollable aliases.
- A staff view.
- Boards for teachers.
- Badges or streaks on the board.
- Any change to how points are earned.
- The DPIA and privacy-notice text. That is `msg-privacy-docs`, which this unit merges after,
  together with `ana-foundation`.

## Test plan

**Identity** (`identity/tests/test_services.py`). `get_adult_user_ids` at these boundaries:

- the 18th birthday today counts as adult;
- one day before does not;
- a null birthdate is never adult;
- a 29 February birthdate is checked on 28 February and 1 March of a non-leap year;
- one query for many ids.

**Membership** (`engagement/tests/test_leaderboard_membership.py`):

- An adult joins active.
- A no-birthdate child with a parent goes to pending, and a parent's approval makes it
  active.
- A minor with no parent gets `leaderboard_needs_parent`.
- Joining twice gets 409.
- Leaving is idempotent.
- A parent declining or removing ends the row with the right `ended_reason`.
- An alias clash is retried, and the sixth clash gives 503.
- Both partial unique constraints hold in the database, bypassing the service.

**Board** (`engagement/tests/test_leaderboard_board.py`):

- Only this month's points count, at the UTC month boundary, one microsecond either side.
- Ranking: ties share a rank and are ordered by alias.
- The top 10 plus the caller's own row when they are below 10th.
- Zero-point members are listed.
- A board with 4 counted members has `too_few`; with 5 it does not.
- The level board holds only members on the caller's level.
- Pending members never appear, and left or ended members never appear.
- A minor whose consenting parent was erased (`consented_by` null) or unlinked is dropped.

**API** (`engagement/tests/test_leaderboard_api.py`):

- Every row of the table above, including each `error_code`.
- A parent of another child gets 404.
- A teacher-only user gets 403.
- CSRF is enforced on the writes.
- **The response body of every endpoint contains no seeded `full_name` and no email.** The
  test serialises the body and searches it.

**Personal data:**

- `assert_hooks_honour_contract("engagement.leaderboard", ...)`.
- The export has no ids.
- Erasing the parent nulls `consented_by` and drops the child from the board.
- Erasing the child deletes their rows only.

**Dashboard (vitest):**

- The page in each state, and each `error_code` message.
- The nav item shows for students only (`nav.test`).
- `ChildLeaderboardConsent`'s three states.
- The `en`/`ar` parity and key-usage tests cover the new catalogue.

**e2e** (`dashboard/e2e/leaderboard.spec.ts`, 2 flows, under 20 s together). Fixtures:
`seed_e2e_engagement` (listed in `config/e2e_seeds.txt`), with its accounts in `seed_e2e` and
`e2e/accounts/engagement.ts`.

1. **Opt in and appear.** An adult student joins. Their alias appears on **Everyone**
   alongside 5 seeded members. The page's DOM contains no seeded member's `full_name`, and
   the board region does not contain the student's own.
2. **Consent.** A seeded child asks, and sees the pending state. Their parent approves on
   `/family`. After a reload, the child sees the board.

D3 gets an "`engagement` — leaderboards" row saying exactly this.

## Open questions (owner) - answered 2026-11-22

The answers decide `dec-eng-leaderboard` and `dec-safeguarding-under-18` for this unit. Each
question gives the recommendation, which is the most privacy-preserving option offered.

1. **Do leaderboards ship in v1 at all?** (`dec-eng-leaderboard`.) The options are:
   - none in v1;
   - opt-in with aliases only, as above;
   - on by default with first names.

   *Recommended, as the most privacy-preserving: none in v1.* The unit would close as
   "abandoned" and the cut would be recorded. The 2026-10-17 scope decision lists
   leaderboards as built. If you want them, the rest of this spec is the most protective
   design we found, and Q2 to Q7 apply.
2. **Who counts as a minor?** *Recommended: anyone under 18 by recorded birthdate, and anyone
   with no birthdate.* Parent-created children have none. This is
   `dec-safeguarding-under-18`'s "by age" option, applied to the board.
3. **What does a minor need?** *Recommended: their own request and a linked parent's
   approval, both. A minor with no linked parent cannot join.* Any one linked parent may
   approve or remove. Consent lapses when that parent's link ends.
4. **What is the cohort, given there are no classes?** *Recommended: the student's current
   level.* It uses only engagement's own data. A per-teacher cohort would show a teacher's
   students to one another and make aliases easy to guess. A per-subject cohort would
   publish which subjects a person studies.
5. **What period does a board cover?** *Recommended: the current calendar month (UTC) only,
   with no all-time board.* An all-time total is 10 points per lesson ever delivered, which
   reveals how long a family has paid and roughly on what plan.
6. **What is the minimum board size?** *Recommended: 5 counted members. Below that, the board
   shows no rows.*
7. **Who can see the board?** *Recommended: active members only.* Not parents (unless they are
   members themselves), not teachers, and no staff screen.

Conductor allocations needed: migration `engagement/0003`, e2e accounts and the
`seed_e2e_engagement` seed slot, and the `leaderboard` locale namespace. No ADR and no beat
slot. Human gates: `hg-arabic-review` (the alias nouns and all copy). The merge also waits for
`msg-privacy-docs` (the DPIA addendum, `hg-counsel-review`).

## Owner answers (2026-11-22)

- **Q1 (`dec-eng-leaderboard`): ship in v1, opt-in with generated aliases only.** This is not
  the "none in v1" recommendation. The rest of this spec is the design.
- **Q2 to Q7 (`dec-safeguarding-under-18`): as recommended.**
  - A minor is a user under 18 by recorded birthdate, or with no birthdate.
  - A minor needs their own request and a linked parent's approval. Any one linked parent may
    approve or remove, consent lapses when that link ends, and a minor with no linked parent
    cannot join.
  - The cohort is the student's current level.
  - Only the current UTC calendar month is shown, and there is no all-time board.
  - The minimum is 5 counted members. Below that the board shows no rows.
  - Only active members see a board: no parent, teacher or staff view.
- **Owed, not blocking.** The DPIA addendum (`msg-privacy-docs`, counsel review) is owed. Legal
  work is deferred by the owner, so this unit does not wait for it. It is recorded in
  `ISSUES.md` and on the programme's setup-and-deployment checklist.
- **Ordering.** `ana-foundation` (Home sections, nav changes) is landing: whichever unit lands
  second merges `nav.ts`. The migration number follows the same rule against `eng-streaks`:
  whichever lands second renumbers.
- **Bundle.** The dashboard's initial-JS allowance for this unit is +3,000 bytes (the lazy
  `/leaderboard` route and the lazy `leaderboard` namespace). The gate runs on Node 22.

## Amendments made while building

- **`needs_consent` on `GET` and `POST leaderboard/membership/`.** The flow says **Join** becomes
  **Ask my parent** for a minor, but the response in the first draft could not say who is a
  minor (`can_join` is true for both). The field is the caller's own age band as a boolean,
  true when the student is under 18 or has no birthdate. It adds no one else's data and no
  birthdate. Without it the page would have had to guess from the response to a join it had
  not made yet.
- **A minor's lapsed membership reads as `pending_consent`.** When the consenting parent is
  erased or unlinked, the row keeps `status = active` in the table but both the student's and
  the parent's views read it as `pending_consent`, and a linked parent may approve it again.
  The board never counts it. This is the lapse rule above, spelled out.
- **Where the alias nouns live.** The nouns are in `locales/{en,ar}/leaderboard.json`
  under `alias.<key>`; the closed list lives in `engagement/leaderboard.py::ALIAS_NOUNS`. The
  dashboard falls back to the key as sent for a noun its build does not know, so adding a noun
  to the list never shows a raw `alias.xyz`. Adding one still needs its Arabic entry
  (`hg-arabic-review`).
