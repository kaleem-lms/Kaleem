---
spec: docs/superpowers/specs/2026-11-22-msg-group-chats-design.md
status: built 2026-11-22 (both releases; owed after landing: the D9 staging click-through, the journal line and `STATE.md`, and the CLAUDE.md D3 row, all by the conductor)
---

Backend paths are under `backend/kaleem/messaging/` and dashboard paths under
`dashboard/src/features/messaging/` unless they say otherwise. Worktrees are
`backend-msg-group-chats` and `dashboard-msg-group-chats`, both on branch
`feat/msg-group-chats` (runbook section 1). Every step writes its failing test first, sees it
red, then writes the code. Every regression test is mutation-checked: revert the fix and see
red.

## Steps

### 0. Unblock (meta)

1. [x] The owner answered Q0 to Q3 on 2026-11-22, all as proposed, and Q3 also binds
   `group_access` (an adult member of a group with a current minor member reads only). Recorded
   in the spec.
2. [x] ADR-0072 (number allocated by the conductor) amending ADR-0046 section 3: group chats without a class
   entity, teacher-owned, and the Q2 and Q3 answers.

### Release 1: expand and read (one backend PR and one dashboard PR, landed together)

3. [x] **Migration.** Test first in `tests/test_models.py`:
   `test_group_chat_has_no_counterpart`, `test_direct_chat_needs_a_counterpart` (both
   `IntegrityError` on the check constraint), `test_title_defaults_in_the_database` (a raw
   insert that omits `title`), `test_membership_left_at_defaults_to_null`. Then `models.py`:
   `Kind.GROUP`, nullable `counterpart`, `title` with `db_default=""`, `left_at`, and the
   constraint. `makemigrations messaging --name group_chats` gives `0002_group_chats`, and
   nothing in it is destructive.
4. [x] **Policy.** `tests/test_policy.py` gets one parametrized table, `test_group_access`,
   with these rows: the teacher with a taught member (post) and with none (read); a current
   student linked (post), with the link ended (read), a minor without a parent (read); a former
   member (none); a parent of a current minor member (read); a parent of an adult member
   (none); an adult member of a group that has a current minor member (read); an adult member
   of an all-adult group (post); a parent of a former member (none); an outsider (none). Then `policy.py`:
   a frozen `GroupFacts` and `group_access()`, still free of queries.
5. [x] **Read path in services.** In `tests/test_services.py`:
   `test_list_chats_includes_group_with_title_and_members`,
   `test_group_summary_has_no_counterpart_or_student`,
   `test_group_parent_visible_when_a_minor_member_has_a_parent`,
   `test_parent_lists_childs_group_read_only`, `test_former_member_does_not_list_group`,
   `test_group_unread_counts_other_members_messages`, `test_send_and_mark_read_in_a_group`,
   `test_former_member_gets_not_found`. Then `services.py`: `_load` and `list_chats` branch on
   kind, `_group_facts_for` batches the lookups like `_facts_for`, `ChatSummary` gains `title`
   and `members`, and the parent query also covers groups through the child's live membership.
   Direct-chat behaviour is untouched, and the existing tests stay green unchanged.
6. [x] **Serializer and contacts.** In `tests/test_api.py`:
   `test_chat_payload_has_title_and_members`, `test_direct_chat_payload_title_empty_members_null`,
   `test_contacts_carry_age_group_for_teacher_student_contacts`. Then `api/serializers.py`
   (`title`, `members`, nullable `counterpart` and `student`) and `Contact.age_group`.
7. [x] **Access matrix.** Extend `tests/test_access_matrix.py` with a group fixture in
   `tests/conftest.py`, and every caller from step 4 by list, read, post and mark-read through
   the real endpoints, either side of an 18th birthday.
8. [x] **Personal data.** In `tests/test_personal_data.py`:
   `test_export_includes_group_title_and_left_at`, `test_erase_sets_left_at_on_group_seats`,
   `test_erase_leaves_other_members_seats`. Then `personal_data.py`.
9. [x] **Dashboard reads groups.** Tests first:
   - `chatTitle.test.ts` (new): `a group is called by its title`.
   - `ChatList.test.tsx`: `lists a group with its title and member count` and
     `renders a group whose counterpart is null`.
   - `ChatThread.test.tsx`: `names the author of another member's message`,
     `shows a removed author as Former member`, `lists the members in the header disclosure`,
     `shows the parent-visible notice for a group`.

   Then `schemas.ts` (`ChatKind` adds `group`, `counterpart` and `student` nullable, `title`,
   `members`, `Contact.age_group`), `chatTitle.ts`, `ChatList.tsx`, `ChatThread.tsx`,
   `ParentVisibleNotice.tsx`, and `en`/`ar` keys in `src/locales/*/messaging.json`.
10. [x] **Gates and land release 1.** Run `backend-gate.sh` and `dashboard-gate.sh` in full,
    plus `gitleaks-range.sh`. Merge `origin/main` into each branch (never rebase) and hand back.
    Release 2 does not merge until release 1 is live on staging.

### Release 2: create and manage (stacked branch `feat/msg-group-chats-manage`, branched from release 1)

11. [x] **Services.** In `tests/test_services.py`:
    `test_teacher_creates_group_of_taught_students`, `test_create_refuses_a_non_teacher`,
    `test_create_refuses_a_student_not_actively_taught`,
    `test_create_refuses_a_guardian_required_student`,
    `test_create_refuses_mixing_minors_and_adults`, `test_create_refuses_more_than_20_students`,
    `test_create_refuses_an_empty_or_long_title`, `test_teacher_adds_a_taught_student`,
    `test_add_existing_member_is_idempotent`, `test_remove_sets_left_at_and_ends_access`,
    `test_readd_clears_left_at`, `test_teacher_cannot_remove_themself`,
    `test_only_the_group_teacher_manages_members`,
    `test_manage_unreadable_group_is_not_found`. Then `create_group`, `add_member` and
    `remove_member`, each in `transaction.atomic()` with typed platform exceptions and gettext
    messages.
12. [x] **Endpoints.** In `tests/test_api.py`: the status code and `error_code` of every
    response in the spec's API delta, plus `test_group_create_is_csrf_protected` and
    `test_group_routes_are_versioned` (the global versioning test also covers it). Then
    `api/views.py` (`GroupListView`, `GroupMemberListView`, `GroupMemberView`) and
    `api/urls.py`. Add the `ar` entries to `locale/ar/LC_MESSAGES/django.po` and compile them.
13. [x] **Dashboard dialogs.** Tests first:
    - `NewGroupDialog.test.tsx`: `a teacher picks taught students and creates the group`,
      `a guardian_required student is disabled with the reason`,
      `ticking a minor disables adults`, `a 400 on member_ids shows in the field`,
      `not offered to someone who is not a teacher`.
    - `GroupMembersDialog.test.tsx`: `adds a student`, `remove asks for confirmation`,
      `the teacher's own row has no remove`, `a 404 closes the dialog and says the group is gone`.
    - `api.test.ts`: `createGroup`, `addMember` and `removeMember` paths are relative to the
      versioned base.

    Then `api.ts`, `queries.ts`, both components, the "New group" action in
    `MessagesLayout.tsx`, the members button in the thread header, and the locale keys.
14. [x] **Seeds.** A teacher who actively teaches two students of one age group, and one
    outsider student, on accounts the conductor allocates. Put them in a seed command
    registered in `platform/management/commands/seed_e2e_all.py`, with a test beside it as the
    other seed modules have (`test_seed_e2e_*.py`).
15. [x] **e2e.** `dashboard/e2e/messaging-groups.spec.ts`, serial, with per-run body suffixes
    as `messaging.spec.ts` uses:
    - `a teacher creates a group, a student posts, and the other student sees it after a reload`
    - `a student outside the group is told it isn't available`
    - `a removed student loses the group after a reload`

    Q2 stands, so add `a parent of a minor member reads the group and cannot post`. Mutation-
    check each flow by breaking the policy row it depends on. Then add its row to the CLAUDE.md
    D3 table.
16. [x] **Docs.** Update `docs/architecture/messaging.md` (the group kind, its endpoints, its
    tests, and the "Not here" line). Add the D9 click-through, the journal entry and
    `STATE.md`.
17. [x] **Gates and land release 2**, as in step 10.

## Gates

- TDD loop: `_tools/backend-gate.sh <wt> kaleem/messaging/tests/<file>.py` and
  `_tools/dashboard-gate.sh <wt> src/features/messaging/<file>.test.tsx`.
- Before each hand-back: both full gates. These cover migrate, `makemigrations --check`,
  coverage at the floor, ruff, mypy, import-linter, tsc, Biome, vitest coverage, the build, and
  the bundle budget (+3,000 bytes of initial JS). Also run `gitleaks-range.sh`. Never edit a
  coverage floor.
- e2e: CI is the authority; a local slot run is optional.

## Risks

- **Blue-green.** An old colour that cannot read groups would crash on a group with a null
  counterpart. The release split rules this out: no group can exist before release 1 is the
  old colour. A tab left open across both deploys still runs the pre-release-1 bundle; it
  could fail on a group row until reloaded. This needs two deploys with no reload between them,
  and is accepted.
- **Fan-out of parent reads (Q2).** Batched lookups keep `list_chats` at a fixed number of
  queries. `test_group_list_query_count_is_constant` asserts it with 1 and 20 members.
- **Other messaging units in flight** (`msg-moderation`, `msg-attachments`,
  `msg-notifications`) each change `services.py`, `policy.py` or the migrations. Merge
  `origin/main` before each hand-back, and keep their functions untouched. The landing
  conditions this puts on whichever unit lands second are in "Landing conditions" below.
- **Scope.** A request for renaming, leaving, staff groups or classes is new scope: escalate,
  do not build it.

## Verification

Each step's named tests are red before the code and green after it, and mutation-checked. Each
release passes both full gates. Release 2 adds the e2e spec green in CI, a staging
click-through as teacher, student, outsider and (if Q2 stands) parent, in Arabic at 320px in
both themes, and the D9 list via `/ship`.

## As built (2026-11-22)

- **Release 1** (`feat/msg-group-chats`): migration `0002_group_chats` and the read path, as
  planned. One addition: `test_group_list_query_count_does_not_grow_with_groups`, because the
  planned test varied a group's size but not the number of groups.
- **Release 2** (`feat/msg-group-chats-manage`, stacked on release 1): create and manage as
  planned, with these differences, each small:
  - The chat summary gained `can_manage` (true for a group's own teacher only), so the
    dashboard offers Manage members to nobody else. The summary has no teacher id to infer it
    from, and a person can hold both a teacher and a student profile.
  - `New group` sits in `ChatList` beside `New message`, where New chat already lives, rather
    than in `MessagesLayout`. The members control sits in the `ChatThread` header.
  - The shared `Checkbox` primitive takes an optional `aria-describedby`, so a disabled student
    can say why.
  - The seeds: the six accounts are in `seed_e2e` (as every other area's are), the teaching
    links in `seed_e2e_message_groups` (scheduling module, as `seed_e2e_rebook` is, because it
    calls `scheduling.matching`).
  - The e2e spec has five flows, not four: the Arabic 320px both-themes axe flow every
    messaging area carries is added. The outsider flow also calls the API, because the page
    alone cannot tell a refused outsider from a policy that lets one in (the page asks the
    chat list, which never holds the group). Found by mutation, see the hand-back.

## Landing conditions (a unit that lands after group chats, or before it)

Group chats change two assumptions every other messaging unit may have made: a chat can have no
counterpart (`counterpart` is null for `kind="group"`), and a chat can have more than two
members. A messaging unit that lands second must, before its own hand-back:

1. **One migration leaf.** Two units that both add `messaging/0002_*` leave two leaf nodes and
   turn `makemigrations --check` red. Whichever lands second renumbers to the next free number,
   depends on the one already on main, and re-runs both full gates.
2. **No unguarded `chat.counterpart`.** Every use of `chat.counterpart` or `chat.counterpart_id`
   is guarded with `chat.kind != "group"` (or reads `ChatMembership` instead), and each guard
   has a test on a group chat.
3. **Moderation.** The suspension input goes into `GroupFacts` and `group_access`: a suspended
   current member reads but cannot post. Member checks use the membership rows, not the pair
   `{teacher_id, counterpart_id}`.
4. **Notifications.** A group message notifies every `ChatMembership` row with `left_at` null
   other than the author, with a test on a group.
5. **Attachments.** Access to an attachment follows the same read and post policy as its
   message, so a group member who may read may fetch it and a former member may not.

Release 1 is correct against `origin/main` as of 2026-11-22 (only `0001_initial` in
`messaging`). These conditions are not defects in it, and nothing in this unit changes the other
units' code.
