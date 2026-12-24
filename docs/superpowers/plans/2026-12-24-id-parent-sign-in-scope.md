---
spec: docs/superpowers/specs/2026-12-24-id-parent-sign-in-scope-design.md
status: draft
---

- Worktrees `backend-id-parent-sign-in-scope` and `dashboard-id-parent-sign-in-scope`, branch
  `feat/id-parent-sign-in-scope`, off `origin/main` (runbook section 1).
- TDD loop: `_tools/backend-gate.sh "${WT}" <test file>` and
  `_tools/dashboard-gate.sh "${WT}" <test file>`. Write each step's tests first and see them red.
- Commit messages, comments and test names state the rule (spec, "The rule"), nothing else.

## Steps

### Backend (`kaleem/identity`)

1. [ ] **`ParentStudent.origin` and migration `0011_parentstudent_origin`** (AddField, then
   RunPython with a no-op reverse, `dependencies` on 0010). Put the classification in a plain
   function taking the model: `origin=""`, and `created_at` from `student__user__date_joined` up
   to 5 seconds later, becomes `added`. Tests, new `tests/test_parent_link_origin.py`:
   - `create_child` stores `added`; `accept_invite` stores `invite`; a raw SQL insert without the
     column stores `""` (the `db_default`).
   - Classification: same moment and 4 s become `added`; 6 s, a day, and a link older than the
     account stay `""`; a row that already has an origin is untouched; a second run changes
     nothing.
   - The admin shows, filters and edits `origin`.
   - The export's `children[]` and `parents[]` carry `origin` (`personal_data.py`).
2. [ ] **The rule.** `SignInControl` (a `StrEnum`: `parent`, `needs_birthdate`, `student`) and
   `get_sign_in_controls(parent_user_id, *, today=None) -> dict[int, SignInControl]` by child
   user id, using `get_adult_user_ids`. Constant query count. Tests, new
   `tests/test_sign_in_control.py`: every row of the spec's table; the day before, on and after
   the 18th birthday, and 29 February; two parents of one child with different origins; the same
   number of queries for one child and five.
3. [ ] **Enforce it** in `_get_child_to_sign_in`: `_get_own_child` (404), the self/staff check
   (404, unchanged), then `PermissionDeniedError` unless `parent`. Tests: the three services and
   three endpoints x each non-`parent` case give 403, with the password, email, `EmailAddress`
   rows and outbox unchanged.
   Existing tests that manage a child created without a birthdate (`test_services.py`,
   `test_api_children_invites.py`, `test_password_validation.py`, `test_password_policy.py`,
   `test_account_throttles.py` and others the run shows) get an under-18 birthdate and an `added`
   link in their fixtures. Do not weaken an assertion. `test_account_links.py` stays as is.
4. [ ] **Adding an adult.** `create_child` refuses a password when `birthdate` makes the child 18
   or older (`ValidationError`, `field="password"`), before any row is written. Tests: 400 and no
   user; the same without a password gives 201 and one activation email; under 18 with a password
   still works.
5. [ ] **`sign_in_control` in `GET children/`** and `ChildResponseSerializer`. Tests: each value,
   and that a child whose value is not `parent` is refused by the endpoint (one parametrized test
   over both, so they cannot drift).
6. [ ] **The two alerts.** Actions `password_changed_by_parent` (link `/forgot-password`) and
   `email_changed_by_parent` (no link) in `emails._ALERT_LINKS` and `security_alert.{txt,html}`,
   with Arabic `msgstr`s. `set_child_password` and `set_child_email` read the recipient, locale
   and "used" state (`last_login` set, or primary verified) **before** changing anything, and send
   through `transaction.on_commit(..., robust=True)`, as `delete_account` does. Tests:
   - Password: one alert to the primary address of a used account; none for an unused one; none
     when the validators refuse; still sent for an account that signed in and whose address a
     parent has since changed.
   - Address: one alert to the old address only, beside the activation to the new one; none for
     the same address in another case, for an address in use, or for an unused account.
   - Neither body holds a name or an address; en and ar render in both parts.
   - A rolled-back change sends nothing.
7. [ ] **Linked parents.** `list_parents(student_user_id)` and
   `remove_parent_link(student_user_id, parent_user_id)`: lock the link row, `NotFoundError` when
   absent, `PermissionDeniedError` unless `get_adult_user_ids` says adult, delete. Views and
   serializer for `me/parents/` and `me/parents/<int:parent_user_id>/`. Tests, new
   `tests/test_parent_link_removal.py`: 204 and gone; 403 for a minor and an undated student; 404
   for a stranger, the parent, and a second call; `can_remove` agrees with the endpoint; another
   parent's link stays; a new invite can be accepted afterwards and is `invite`; signed out is
   refused.
8. [ ] **What removal switches**, in `backend/tests/test_parent_link_removal_effects.py` (above
   the modules, like `test_invite_accept_race.py`). One adult student on a parent's family plan
   with a booked lesson. After removal: not entitled; the `Subscription` row is identical and the
   fake provider got no call; the booked `Session` and weekly time remain and the nightly
   generation adds none; `is_linked_child` is false and an individual checkout is allowed; the
   parent's schedule, reports and children list are empty; a leaderboard row consented by that
   parent stops counting, and the student can leave and join again as an adult.
9. [ ] **Access matrix** (`tests/test_object_access_matrix.py`). In the world: `grown` (added
   under 18, birthdate then moved past 18), `joined` (signs up alone under 18, accepts `parent`'s
   code), beside `undated` and `outsider_child` (adult, invite-linked). Cases:
   - Each of the three sign-in routes for `grown`, `joined` and `undated`: nobody allowed,
     `also={"parent": 403}`, others 404; for `outsider_child`: `also={"outsider_parent": 403}`.
   - `DELETE me/parents/<outsider_parent>/`: `outsider_child` 204, others 404.
   - `DELETE me/parents/<parent>/`: nobody allowed, `minor` and `sibling` 403, others 404.
10. [ ] **Seeds state the origin.** `seed_e2e._link_guardian`, `seed_load_accounts` and
    `seed_staging_pool_accounts` converge their links to `added` (`update_or_create`, and an
    update for the bulk one). `seed_e2e` gains `e2e.link.parent`, `e2e.link.child` (added, under
    18) and `e2e.link.student` (adult, `invite`), the link re-created on every run. The count goes
    from 77 to 80; recount at the freshness step.
11. [ ] Arabic `msgstr`s for new messages; full backend gate.

### Dashboard (`src/features/identity`)

12. [ ] **Schema, API, queries.** `Child.sign_in_control?`, `LinkedParent`, `listParents`,
    `removeParent`, `useLinkedParents`, `useRemoveParent` (refetches `me` and the parents list on
    success and on a 404). `useAcceptInvite` also refetches the parents list.
13. [ ] **`ChildrenCard`.** Change email, Set password and Resend only for `parent`; the line of
    text for the other two values; an absent flag shows neither controls nor text. Tests for all
    four, that preferences and the birthdate prompt stay in every case, and that the controls
    appear after a birthdate is saved and the list refetched. Existing fixtures gain the flag.
14. [ ] **`AddChildForm`:** the hint, and the server's `password` error under the field.
15. [ ] **`LinkedParentsCard` and `RemoveParentDialog`** on `Family.tsx` for students, per the
    spec. Tests: loading, error, none, `can_remove` both ways, success, 403, 404, network failure,
    focus on the heading, the parent's name in the button's accessible name, axe.
16. [ ] **Text** in `family.json`, en and ar (parity and key-usage tests are the gate). The dialog
    says: lessons paid by this parent's plan stop being added, booked lessons stay, the parent's
    subscription does not change, and the parent stops seeing the student's lessons and reports.
17. [ ] **e2e** `parent-link.spec.ts`: serial, `retries: 0` (a removal cannot be undone from the
    UI; a re-run needs `seed_e2e`), accounts in `e2e/accounts/identity.ts`. Flow 1 anchors on the
    added child's visible controls before asserting none on the other row, then posts to the
    set-password route with a CSRF token and expects 403 `permission_denied`. Flow 2 removes,
    reloads, anchors on the invite-code card before asserting the parents card is gone, then
    checks the parent's list in a second context. `{ path: "/family", as: "linkStudent" }` is not
    added to the sweeps, because flow 2 changes that page; the spec runs axe on the card itself,
    in Arabic at 320px, before removing.
18. [ ] Full dashboard gate.

### Close-out (meta)

19. [ ] `docs/architecture/identity.md`: the rule, `origin`, the two endpoints, the alerts, the
    staff correction. `docs/decisions/2026-12-16-dpia-draft.md` row 19 and question 9 of
    `2026-12-16-legal-drafts-index.md`: an adult student can end the link. Text for the conductor:
    the D3 `identity`, family row and a journal line. Mark the spec shipped.

## Migrations

`identity/0011` only: one additive column with a `db_default`, and one bounded update of
`identity_parentstudent`. If another identity unit lands a migration first, merge main and
renumber (no merge migration).

## Risks

- **An added child classified as not recorded.** The parent loses the sign-in controls for that
  child. Staff set `origin` in the admin. The same goes for a child added through the previous
  release during the deploy. Accepted: the restrictive side, and production is not live.
- **An adult child whose activation email is lost** cannot have it resent by the parent. Staff
  handle it. The add form's birthdate comes first, so the parent is told before saving.
- **A parent keeps paying a family plan that covers nobody** after the last student leaves. The
  spec moves no money; the Billing page shows the plan and its cancel control.
- **Fixtures.** Many tests manage an undated child. A test that turns red in step 3 needs a
  birthdate, not a looser rule.
- **Shared files:** `identity/services.py`, `api/views.py`, `api/urls.py`, `seed_e2e.py` and its
  count. `id-staff-second-factor` edits the sign-in view; this unit does not.

## Verification

- Mutation checks, each seen red and then restored: drop the origin test from the rule; drop the
  adult test; treat no birthdate as under 18; drop the adult test from `remove_parent_link`; make
  the removal return 204 without deleting (e2e flow 2 must fail after the reload); send the
  address alert to the new address; render the controls whatever the flag says (e2e flow 1).
- Gates: both full gates, then `_tools/gitleaks-range.sh "${WT}" origin/main..HEAD` in each
  worktree. Floors are the conductor's. CI runs the e2e suite and is the authority.
- Staging (D9, dec-d9-substitute), with the unit's pool accounts: `/family` as parent and as
  student in both themes, in Arabic and at 320px; the pool link reads `added` in the admin; remove
  a link as an adult student and reload both sides.
