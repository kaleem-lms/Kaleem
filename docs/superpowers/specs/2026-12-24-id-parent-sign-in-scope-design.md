---
name: id-parent-sign-in-scope
phase: v1 (wave 5, sec stream)
modules: [identity]
status: shipped
created: 2026-12-24
closed: 2026-12-24
---

## Goal

A parent manages how a child signs in only for a child they added, and only until the child
turns 18. A student who signed up alone keeps their own sign-in. A student is told when a parent
changes their password or address, and an adult student can end the link to a parent.

**Decided by the owner on 2026-12-24:**

- A parent may set the password, change the sign-in email or resend the activation **only** for a
  child the parent **added**, and **only until the child turns 18**.
- The student is emailed when a parent changes the password or the address. For a changed
  address, the mail goes to the old one.
- An **adult** student can remove the link to a parent themselves.
- A student who signed up alone and accepted an invite code keeps their own sign-in. That parent
  still sees lessons and pays.

Code read: backend `origin/main` 649985f, dashboard 652363f, meta 9c2d682.

## The rule

`identity.services` answers one question per (parent, child), the **sign-in control**:

| Answer | When (first match wins) | What the parent can do |
| --- | --- | --- |
| `student` | the link was not made by the parent adding the child, or how it was made is not recorded; or the account is staff or the caller's own | nothing about sign-in |
| `needs_birthdate` | the parent added the child, and no birthdate is recorded | nothing until a birthdate is recorded |
| `student` | the child is 18 or older | nothing about sign-in |
| `parent` | the parent added the child, who is under 18 | password, address, activation |

- **One function decides both** the refusal and the flag the dashboard reads, so they agree.
- **18** is `get_adult_user_ids`' existing rule: adult on the 18th birthday (UTC date), and
  1 March for a 29 February birthdate in a non-leap year.
- **Unknown birthdate** is the restrictive side here, and has a way out: the parent records the
  date once (`id-child-birthdate`), or staff do.
- **Two linked parents** are judged by their own links.
- **Adding a child of 18 or older** stays allowed, without a password: the add form's password is
  refused for an adult birthdate, and the student chooses their own from the activation email.
- Everything else a linked parent does (lessons, booking, availability, preferences, reports,
  payment, recording a missing birthdate) does not depend on the sign-in control.

## User flow

**Parent, `/family`.** Each child's row shows the sign-in controls (Change email, Set password,
and Resend verification while pending) only when the server says `parent`. Otherwise one line
replaces them: "{{name}} manages their own sign-in.", or "Add a date of birth to manage
{{name}}'s sign-in." beside the existing Add date of birth button.

**Student, mail.** Two new security alerts, in the student's language, naming no person and no
address (ADR-0023):

| Event | To | Link |
| --- | --- | --- |
| a parent changed the password | the primary address | the reset page |
| a parent changed the address | the **old** primary address | none: that address no longer signs in |

They are sent after the change commits, and only for an account that has been **used** (it has
signed in, or its primary address was verified). Before that nobody holds the account, and the
old address may be a typing mistake belonging to someone else. Saving the same address again
sends no alert.

**Adult student, `/family`.** A "Linked parents" card lists each parent by name with **Remove
link**. The confirm dialog says what follows (next section). After it, a toast confirms, the row
goes and focus moves to the card's heading. The invite code form below is offered again, also
when the code was accepted earlier in the same visit. A student under 18, or with no birthdate, sees the
names and "You can remove this link when you are 18."

| Case | Result |
| --- | --- |
| A sign-in change on a linked child whose control is not `parent` | 403 `permission_denied`, nothing changed, nothing mailed |
| The same on somebody else's child, the caller's own account or a staff account | 404, as for an unknown id |
| A password while adding a child of 18 or older | 400 on `password`, no account created |
| Removing a link under 18, or with no birthdate | 403 `permission_denied` |
| Removing a link that is not there (second tab, stranger) | 404; the card refetches |
| After the last link is removed | The card stays for that visit, saying there are no linked parents, so focus has its heading; it is gone on the next load |
| Network failure | a message in the dialog; the link stays |

## What removing a link does

The link row is deleted. Everything below already reads links at request time, so it follows with
no new code, and there is no undo except accepting a new invite code (a new `invite` link).

| Area | Effect |
| --- | --- |
| Money | **Nothing is charged, refunded, changed or cancelled.** The parent's family subscription is one flat price, not per seat, so it runs on until the parent changes it. No existing rule covers this case; this is the choice that moves no money |
| Cover | The student stops being covered by the family plan at once and may buy an individual plan. Credits already owed to the student stay theirs |
| Lessons | Booked lessons, the weekly time and the teacher stay. No new lessons are generated until the student is covered again, as when a plan lapses. If they buy a plan in the same cycle, lessons already booked still count (the existing quota rule) |
| Chats | The student's own chats do not change (a parent never reads an adult's). The parent's own chat with the teacher becomes read-only unless another of their children has that teacher, and follows the existing 12-month retention |
| Leaderboard | A membership that rested on that parent's consent stops counting (the existing lapse). The student cancels the pending request and joins again as an adult |
| Parent reads | Lessons, reports, progress, curriculum, notices and the family list stop including the student from the next request |
| Mail language | A student who never chose a language is written to in English instead of the parent's |

## Data model delta

`ParentStudent.origin`: `CharField(max_length=10, blank, default="", db_default="")`, choices
`added` and `invite`; `""` means not recorded. `create_child` writes `added`, `accept_invite`
writes `invite`. Blue-green safe: additive, and a row the previous release inserts during the
deploy gets `""`.

**Existing links.** `create_child` writes the account and the link in one transaction, while a
self-registered student has to verify an email and sign in before accepting a code. So the
migration marks a link `added` when it was created within 5 seconds after the student's account,
and leaves every other link `""`, which counts as "not added". It never writes `invite`, because
that cannot be shown from the data.

Staff can correct one link in the Django admin (`origin` is shown, filterable and editable
there, and edits are logged): that is the way out for an added child whose link is not recorded.

**Personal data (ADR-0023).** `origin` says how a family link was made; it decides who manages a
child's sign-in. It lives as long as the link and is deleted with it (removal or erasure). The
parent sees its effect, staff see it in the admin, and it joins both people's own data export
(`children[]` and `parents[]`). It is never logged or emailed.

## API delta

All under `/api/v1/identity/`, session auth and CSRF as for the other endpoints.

| Endpoint | Change |
| --- | --- |
| `GET children/` | each child gains `sign_in_control`: `parent`, `needs_birthdate` or `student` |
| `POST children/` | 400 on `password` when `birthdate` makes the child 18 or older |
| `POST children/<id>/set-password/`, `.../email/`, `.../resend-verification/` | 403 unless the control is `parent` |
| `GET me/parents/` (new) | `[{id, full_name, can_remove}]`; `id` is the parent's user id; empty for someone with no linked parent |
| `DELETE me/parents/<parent_user_id>/` (new) | 204; 403 under 18 or no birthdate; 404 no such link |

The previous dashboard bundle ignores the new field and shows the API's refusal. The new bundle
hides the controls when the field is absent.

## Frontend

- `/family`, parents: `ChildrenCard` reads `sign_in_control`, never the viewer's role.
  `AddChildForm`'s password hint says to leave it blank for a child of 18 or older.
- `/family`, students: `LinkedParentsCard` with `RemoveParentDialog` (the `RemoveEmailDialog`
  pattern), above the existing `AcceptInviteCard`. It renders nothing with no linked parent, a
  spinner while loading, an alert on error. Success refetches `me` (`is_linked_child` chooses the
  billing navigation) and the parents list.
- Text in the `family` catalogue, en and ar; mail text in identity's `en`/`ar` templates and
  catalog. The Arabic is a draft until `hg-arabic-review`. No new route, primitive or dependency.

## Module boundaries

Identity owns all of it. Billing, scheduling, messaging, engagement and the rest keep reading
links through `identity.services`. No new import edge, event, contract, setting or throttle scope.

## Out of scope

- A parent, or a student under 18, ending a link in the app.
- Mailing the parent when a student removes the link: the owner named only the student's mails.
  The Family page and Billing show the result.
- Asking again for consent, or narrowing what a linked parent sees, when a student turns 18
  (counsel question 9 in the legal drafts index).
- Changing the leaderboard's pending text for an adult whose consent lapsed.
- The sign-in view (`id-staff-second-factor`).

## Test plan

- **Backend:** the rule table for all three actions; the day before, on and after the 18th
  birthday; both mails, and every case that sends none; the removal and its effects on cover,
  parent reads and the leaderboard; the migration's classification at its edges.
- **`tests/test_object_access_matrix.py`:** every sign-in route against an added child who is
  under 18, adult and undated, and an invite-linked child who is under 18 and adult; the removal
  route for an adult, a minor and strangers.
- **Dashboard:** each value of the flag and its absence; the card and dialog in every state, focus
  after removal, axe.
- **e2e (D3), about 25 s, `e2e/parent-link.spec.ts`:**
  1. A parent with one added child under 18 and one invite-linked student sees the sign-in
     controls on the first row (the positive control) and none on the second, and the API answers
     403 for the second.
  2. The adult student removes the link; after a reload the card is gone, and the parent's
     reloaded list still has the first child and not the student.
- **Not covered by e2e:** a child turning 18 (it needs a clock), the two mails (backend tests),
  the effect on a paid family plan (backend tests) and Safari (no Apple device).

## Open questions

None. The owner answered the product questions on 2026-12-24.
