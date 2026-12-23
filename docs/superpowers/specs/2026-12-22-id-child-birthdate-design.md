---
name: id-child-birthdate
phase: v1 (wave 5, identity stream)
modules: [identity]
status: shipped
created: 2026-12-22
closed: 2026-12-23
---

## Goal

A parent gives a child's date of birth when adding the child, and can fill it in once for a
child who has none. Today a child a parent adds never gets one. Messaging, attachments and the
leaderboard read a missing birthdate as "under 18", so those children stay under 18 for ever,
while the marketing site says a parent reads a child's messages until the child turns 18.

**Decided by the owner on 2026-12-22:**

- The date is required on the add-child form, with the sign-up rules: not in the future, not
  more than 120 years ago. No minimum or maximum age (`rch-d-minors`); a child of 18 or older
  may be added.
- Parents of existing children are asked for it. Until they answer, the child counts as under 18.

**Defaults the owner set, kept here:** only a linked parent sets it, and only while it is empty;
a later correction goes to staff; it is never shown to a teacher or another family.

Code read: backend `origin/main` 4512be2, dashboard 9cfdf82, marketing 1c71f18, meta 64e0cc4.

## User flow

**Adding a child** (`/family`)

1. The form asks for the child's name, email, date of birth and an optional password.
2. A hint beside the date says that it decides which under-18 protections apply, that the parent
   can read the child's messages until the child turns 18, and that the parent cannot change
   the date later.
3. The child is added with the date.

**A child with no date**

1. On Home, one notice in the Family section says a child has no date of birth and counts as
   under 18 until it is added. It links to `/family`.
2. On `/family`, that child's row says the same and has an **Add date of birth** button.
3. The button opens a dialog with the date field and the same hint. After Save, a toast
   confirms it, the prompt leaves the row, and focus moves to the row.
4. The Home notice goes when every child has a date.

| Case | Result |
| --- | --- |
| Empty, in the future, or over 120 years ago | an error under the field; nothing is sent |
| The server refuses the date | the server's message under the field |
| The date was set meanwhile (second tab, second linked parent) | 409 with a message that only staff can change it; the list is refetched, so the prompt goes |
| Not this parent's child, or no such child | 404, the same for both |
| The date makes the child 18 or older | accepted; the adult rules apply from the next request |
| A child who linked by invite code | the same prompt, only if they have no date |
| Network failure | a message in the dialog; the date typed is kept |

**What an adult date changes** (existing rules, not changed here): the parent stops reading the
child's chats; the child can join the leaderboard without a parent; and a child who sits in an
under-18 group reads it but no longer posts (ADR-0072).

**A wrong date** is corrected by staff in the Django admin, where the user record already has
the field and every edit is logged. Staff screens still do not show a birthdate.

## Data model delta

None. `User.birthdate` already exists and is nullable (identity 0004). It stays nullable: "no
date yet" is a real state. No data migration: a date cannot be guessed.

**Personal data (ADR-0023).**

- *What:* a child's date of birth, given by their parent. It is the same field sign-up fills.
- *Why:* to apply the under-18 rules, and to stop applying them at 18.
- *How long:* the life of the account. `identity.account`'s erase hook already clears it.
- *Who sees it:* nobody on a screen. The parent's API gets only a yes or no (`has_birthdate`).
  The child finds the date in their own data export, as today. It is never logged or emailed,
  and never reaches a teacher or another family.

## API delta

All under `/api/v1/identity/`. Session auth and CSRF as for the other child endpoints.

| Endpoint | Change |
| --- | --- |
| `POST children/` | takes `birthdate` (ISO date), checked by the sign-up rule. Required after the second landing below |
| `GET children/` | each child gains `has_birthdate` (boolean). The date itself is not returned |
| `POST children/<student_profile_id>/birthdate/` (new) | body `{birthdate}`. 200; 400 on `birthdate`; 404 not the caller's child; 409 `conflict` when a date is already recorded |

**Two landings, because of the deploy window.** An open tab still runs the previous dashboard,
which does not send the field, and the programme requires the API to accept the previous bundle.

1. *Expand:* the API accepts and checks `birthdate` but does not insist on it. The new form
   requires it. A child added from an old tab has no date, so they count as under 18 and the
   parent is prompted.
2. *Contract:* a small backend PR after the first has deployed makes it required in the API.

The unit is shipped only when both have landed. The dashboard treats an absent `has_birthdate`
as "do not prompt", so it also works against the previous API.

## Frontend

- `/family` (parents): the field in `AddChildForm`; the prompt and `SetChildBirthdateDialog` in
  `ChildrenCard`.
- `/` (parents): `MissingBirthdateNotice` at the top of the Family section. It reads the
  existing children list and renders nothing while loading, on an error, or when no date is
  missing.
- Text goes in the existing `family` and `familyHome` catalogues, in English and Arabic (the
  Arabic is a draft until `hg-arabic-review`). The label is a new key, "Child's date of birth".
- The native date input, as on sign-up. No new route, primitive or dependency.

## Module boundaries

Identity owns all of it. Messaging and engagement already read the age through
`identity.services` at request time and need no change. No new event, edge or contract.

## Out of scope

- An age gate, or any change to sign-up or to the under-18 rules themselves.
- Letting a parent or a child change or see a recorded date, or showing it on staff screens.
- An email or bell notice asking parents for the date.

## Test plan

- **Backend:** the create and set endpoints for every row of the table above; the date rule at
  its edges (today, tomorrow, 120 years); two parents setting it, first one wins; the date is
  absent from every parent response; a child given an adult date is an adult to
  `get_adult_user_ids` and the parent stops reading that child's chat.
- **Dashboard:** the form, dialog, row and notice in every state, focus after Save, axe.
- **e2e (D3), about 25 s more:**
  - `family.spec.ts` and `inbox.spec.ts` fill in the date; the first also asserts, after a
    reload, that the new child's row has no prompt.
  - New `child-birthdate.spec.ts`: a parent follows the Home notice, is refused a future date,
    saves a valid one, and both prompts are still gone after a reload.
  - `/family` as `guardian`, whose child has no date, joins the Arabic, axe and reflow sweeps.
- **Not covered by e2e:** the 409 and 404 (backend and unit tests), a child turning 18 (it needs
  a clock; the existing policy tests cover it), and Safari's date picker (no Apple device).

## Open questions

None. Everything here is inside the owner's answers of 2026-12-22.
