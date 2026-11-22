---
name: adm-teacher-onboarding
phase: v1 (wave 2, admin stream)
modules: [identity, scheduling, platform, dashboard features/admin]
status: approved
approved: 2026-11-22
created: 2026-11-22
closed: null
---

## Goal

Teachers do not register themselves. The only way to onboard one today is a Django-admin
action (`TeacherProfileAdmin.send_password_set_email`). `identity.create_teacher_account`
has no caller outside tests. ADR-0057 limits Django admin to break-glass use.

This unit gives staff a **Teachers** page under `/staff` where they can:

- create a teacher account (full name and email);
- send the teacher the set-password link;
- put the teacher into the matching pool, or take them out.

There is one gap underneath. **`TeacherProfile.is_in_pool` is read by nothing today.**
`scheduling.matching` filters on subject, gender, preference and overlap only, so every
teacher with a subject is offered students whatever the flag says. A pool toggle that
changes nothing would be a false control. `prv-preview-mode` also depends on
`is_in_pool=False` keeping non-preview teachers away from real children. So this unit
also makes the matcher honour the flag (Q2).

## User flow

1. A staff user opens **Staff → Teachers** (`/staff/teachers`). They see a "Create a
   teacher" form and the teacher list.
2. **Create.** Staff enter the full name (required) and the email, then submit.
   - On success the new teacher appears in the list as **Invited** and **not in the
     pool**. A status line reads "Account created. A set-password link was sent to
     <email>."
   - When email delivery is not set up in this environment, the account is still
     created. The line then reads "Account created. Email isn't set up yet, so no link
     was sent. Send it from the list once email works." Nothing claims a send that did
     not happen.
   - If the email is already used by any account, as a primary address or an alias, the
     form shows a field error on Email and nothing is created.
   - An invalid email or an empty name shows a field error. A failed request shows the
     shared error state.
3. **List.** Each row shows:
   - name and email;
   - account state: **Invited** (no password yet) or **Active** (password set);
   - date joined;
   - an **In the matching pool** checkbox;
   - **Send set-password link**, on Invited rows only.

   The list is ordered by name. It shows at most 200 teachers; past that, one line says
   the list is cut short. Erased accounts are not listed. Loading, empty ("No teachers
   yet"), error-with-retry and truncated states all exist.
4. **Pool.** Ticking or clearing the checkbox saves at once. The row reflects the saved
   value, and a reload shows the same value. A failed save restores the checkbox and
   shows an inline error on that row.
   - From then on, a teacher out of the pool is shown no new match offers and cannot
     accept one.
   - Their existing assignments and booked lessons are not touched. Moving those
     students to another teacher is `adm-sessions-and-teacher-change`.
5. **Send link.** This works only while the teacher has no password.
   - On success: "Link sent to <email>."
   - When email delivery is not set up: "Email isn't set up yet."
   - If the teacher has set a password since the page loaded, the row says they are
     already active and can use *Forgot password*, then refreshes to show it.
6. **The teacher** follows the link to the dashboard's `/reset-password` page, sets a
   password and signs in. This is the existing flow. The email is already marked
   verified, because staff vouch for it. The link expires after Django's default token
   lifetime.
7. Non-staff never reach any of this. The `/staff` guard sends them to `/`, and every
   endpoint answers 403 on its own (`IsStaff`, ADR-0057).

The Django-admin action stays as the break-glass path, unchanged (ADR-0057).

## Data model delta

**None.** `TeacherProfile.is_in_pool` already exists (default `False`), and so does
`platform.StaffRead` (ADR-0069, from `adm-families-and-subscriptions`). There is no
migration and no expand/contract step.

**Personal data (ADR-0023).**

- **What staff see:** a teacher's full name, email, whether a password is set, the join
  date and the pool flag.
- **Withheld:** gender, subjects, availability, timezone, language, last login and
  `internal_notes`.
- **What is collected:** name and email only, entered by staff.
- **Why:** to onboard teachers and to decide who may be matched with students.
- **Who sees it:** `is_staff` users only.
- **How long:** the account's own lifetime. There is no new storage.
- **Audit:** every successful staff teacher endpoint writes one `StaffRead` row in the
  request's transaction, naming the teacher or teachers concerned (ADR-0069 §2 and §7).
  The row holds ids, an action name and a time only.
- **Export and erasure:** already covered by `identity.account` and
  `platform.staff_reads`. An erased teacher has `is_in_pool=False`, is not listed, and
  every endpoint answers 404 for them.

## API delta

All routes are under `/api/v1/identity/staff/teachers/` and use
`permission_classes = [IsStaff]`.

- A signed-out caller gets 403 `not_authenticated`.
- A non-staff caller gets 403 `permission_denied`.
- A refused request writes no `StaffRead`.
- Errors carry `error_code`. Messages use gettext, with Arabic entries.

| Method and route | Body | Success | Audit action |
| --- | --- | --- | --- |
| `GET staff/teachers/` | none | 200 `{"results": [Teacher], "truncated": bool}`, at most 200, ordered by `full_name`, then `id` | `identity.staff_teachers_listed`, naming the returned teachers. An empty list writes no row. |
| `POST staff/teachers/` | `{"full_name", "email"}` | 201 `{"teacher": Teacher, "password_link": "sent" \| "not_configured"}` | `identity.staff_teacher_created` |
| `PATCH staff/teachers/<user_id>/` | `{"is_in_pool": bool}` | 200 `Teacher` | `identity.staff_teacher_pool_changed` |
| `POST staff/teachers/<user_id>/password-link/` | none | 202 `{}` | `identity.staff_teacher_password_link_sent` |

`Teacher` is `{"user_id", "full_name", "email", "has_password", "is_in_pool",
"date_joined"}`.

- **Create.**
  - The name is trimmed and must be 1 to 255 characters.
  - The email is normalised the same way `create_child` does it. If the address is
    already used, as any user's email or any `EmailAddress`, the request gets 400
    `validation_error` on `email`.
  - It calls `create_teacher_account`, which is widened to apply the alias check.
  - The link is queued with `transaction.on_commit`, so a request that rolls back sends
    no mail. When `platform.email.is_delivery_configured()` is false, nothing is queued
    and `password_link` is `not_configured`.
- **Pool change.** Idempotent. Answers 404 `not_found` for an unknown id, a non-teacher
  or an erased teacher.
- **Password link.** Answers:
  - 404 on the same rule as the pool change;
  - 409 `conflict` when the teacher already has a usable password;
  - 503 `email_not_configured` when delivery is not set up. That means adding
    `EmailNotConfigured` to the platform DRF status map; `ntf-email-foundation` defines
    the exception but does not map it.

  The message itself is unchanged: `_send_set_password_link`, which links to
  `FRONTEND_URL/reset-password` and carries the credential in the fragment.
- **Matching** (`scheduling.matching`). `_passes_hard_filters` gains an `in_pool`
  input, which is false for a teacher out of the pool. Both `is_eligible` (guarding
  accept) and `list_offers_for` pass it. `list_offers_for` returns `[]` early for a
  teacher out of the pool. The flag is read through `identity.services`
  (`get_teacher_profile`).

## Frontend

- **Route:** `src/routes/_authed/staff/teachers.tsx`, a single route nested under the
  existing `staff.tsx` guard. The `/staff` layout's `loader` awaits `loadNamespace("staffTeachers")` (the route itself
  has none). That is a new lazy catalogue with `en` and `ar` twins, registered in `i18n-namespaces.ts`.
  The page component loads lazily (`autoCodeSplitting`).
- **Staff home:** a **Teachers** link next to Families. Its label is `staffTeachers:title`,
  and the `/staff` layout route's loader loads both the `staffFamilies` and `staffTeachers`
  catalogues (after the guard, so a non-staff visitor downloads neither). Nothing about the
  staff home lives in `common.json` beyond its title and description. This follows the
  families unit's own move of its label out of the entry chunk.
- **Code:** `src/features/admin/teachers/` holds `api.ts`, `queries.ts` (the list query
  and three mutations, each invalidating the list), zod `schemas.ts` and `components/`.
  The page goes in `src/routes/_authed/-pages/StaffTeachersPage.tsx`.
  `features/admin/index.ts` must not re-export any of it.
- **States:** create idle, submitting, field errors and success with either link
  outcome. List loading, empty, error with retry and truncated. Each row has its own
  pool-saving and link-sending state, with an inline error.
- **Constraints:**
  - `@/ui` primitives only (`Input`, `Field`, `Checkbox`, `Button`, `StatusChip`,
    `Alert`).
  - Tokens only.
  - Emails sit in `<bdi dir="ltr">`.
  - Dates use the viewer's locale and timezone.
  - WCAG 2.2 AA. Every checkbox has an accessible name that includes the teacher's name.
  - RTL through logical properties.
- **Bundle:** at most +3,000 bytes of initial JS against `check-bundle-budget.mjs`
  (Node 22). The hand-back reports the before and after figures.

## Module boundaries

- **identity** owns everything in `services.py`:
  - `staff_list_teachers() -> (list, truncated)`;
  - `staff_create_teacher(full_name, email) -> (User, link_sent: bool)`;
  - `set_teacher_in_pool(user_id, in_pool)`;
  - `staff_send_teacher_password_link(user_id)`;
  - the widened `create_teacher_account`.

  Views live in `identity/api/`.
- **platform:** identity calls `staff_reads.record` and `email.is_delivery_configured`,
  and this unit adds one line to the DRF status map.
- **scheduling** reads the pool flag through `identity.services`, which is already
  permitted. No import-linter contract changes and no events.
- **Seeds:** every e2e and dev seed whose teacher must receive offers calls
  `identity_services.set_teacher_in_pool(..., True)`, in the same way they already call
  `set_teacher_gender`. The staging pool seed is split in two: `seed_staging_pool_accounts`
  leaves the unit's teacher OUT of the pool (as its spec intends), and
  `seed_staging_pool_lessons` puts that unit's teacher IN, because it accepts a match
  through the pool-gated `accept_offer` and would be refused otherwise. After a full
  `seed_staging_pool` run each unit's teacher is therefore in the pool.
- **ADR:** none. This is ADR-0057 and ADR-0069 applied.

## Out of scope

- Giving an existing account (a parent or a student) a teacher profile (Q1).
- Teacher applications and vetting (`adm-teacher-application`).
- Rates (`pay-payout-runs` sets them via `set_teacher_rate`).
- Editing a teacher's name, email, gender, subjects or `internal_notes`.
- Deactivating or erasing a teacher.
- Reassigning an out-of-pool teacher's students.
- Telling a teacher, on their own pages, that they are not in the pool yet. This goes
  to ISSUES.
- Translating the set-password email. It stays English until
  `ntf-identity-emails-relayout`.
- Changes to the Django-admin action.

## Test plan

**Backend (pytest, written first):**

- **Permissions.** On all four endpoints:
  - anonymous gets 403 `not_authenticated`;
  - a parent, a student and a teacher get 403 `permission_denied`;
  - a refused request writes no `StaffRead` and changes nothing.
- **List:**
  - the fields exactly as specified;
  - `has_password` is false before the link is used and true after;
  - erased teachers and non-teachers excluded;
  - ordered by name;
  - 201 teachers give 200 results with `truncated: true`;
  - one `StaffRead` naming the returned ids, and none for an empty list;
  - no gender, notes, timezone or last login in the body.
- **Create:**
  - 201 creates a user with an unusable password, a verified primary `EmailAddress` and
    `is_in_pool=False`;
  - a duplicate primary email (any case) and an alias of another user each give 400 on
    `email`, with no rows written;
  - a blank name and an invalid email give 400;
  - the link is queued only on commit, and a request whose `StaffRead` write fails
    sends nothing and creates nothing;
  - with `EMAIL_DELIVERY_CONFIGURED=False` the account is created, nothing is queued and
    the response says `not_configured`;
  - the queued body links to `FRONTEND_URL/reset-password#uid=…&token=…` and to no
    backend URL.
- **Pool:**
  - true, then false, persists;
  - idempotent;
  - 404 for an unknown id, a non-teacher and an erased teacher;
  - one `StaffRead`.
- **Link:**
  - 202 queues one message;
  - 409 once a password is set;
  - 503 `email_not_configured`;
  - 404 on the same rule as the pool change;
  - one `StaffRead`.
- **Audit:** a failed `record` fails every endpoint (500), with no data and no write.
- **Matching:**
  - a teacher out of the pool gets `[]` from `list_offers_for`, and `is_eligible` is
    false for them;
  - `accept_offer` refuses such a teacher;
  - a teacher in the pool is unchanged;
  - an existing assignment keeps working when its teacher leaves the pool.

  The scheduling fixtures put their teachers in the pool.
- **Mutation checks:**
  - remove `IsStaff`;
  - drop a `record` call;
  - drop the `in_pool` filter from one of the two matching paths;
  - send before commit;
  - skip the alias check.

  Each must turn a test red.

**Dashboard (vitest):**

- The schemas parse each response.
- The create form: field errors, both link outcomes, and the duplicate-email error on
  the Email field.
- The list: every state.
- The pool checkbox: saves, rolls back on failure, and has the right name.
- Send link: shown on Invited rows only, with the 409 and 503 messages.
- The staff home link.
- `ar` parity covers the new catalogue.

**e2e (`e2e/staff-teachers.spec.ts`, budget 30 s):**

1. **Staff onboard a teacher end to end.** Staff create `e2e.onboard.<uuid>@kaleem.test`,
   which shows as Invited and out of the pool. They tick the pool checkbox and reload:
   the teacher is still in the pool. The set-password mail is read from mailpit, its
   link sets a password, and signing in as the new teacher succeeds. Back as staff, the
   row reads Active, and its Send-link control is gone.
2. **Non-staff are refused.** A teacher calls the list, create and pool endpoints with
   `page.request` and gets 403 `permission_denied`. Opening `/staff/teachers` as a
   teacher lands on `/`.

`seed_e2e._prune` gains the `e2e.onboard.` prefix. The new teacher has no subject or
gender, so it can never take an offer from the matching flows. `/staff/teachers` joins
the Arabic and reflow sweeps through `e2e/routes/admin.ts`. That a `StaffRead` row is
written is a backend test.

## Open questions: answered 2026-11-22 (owner approval: new product behaviour)

The owner approved this spec and answered Q1 to Q4 as recommended, including making
matching honour `TeacherProfile.is_in_pool`. Each proposal below is therefore the
decision. Extra points from the owner:

- Only new accounts become teachers: an address any account already uses is refused.
- Every staff user may create teachers and change the pool.
- The set-password link is sent on create (after commit). A resend is allowed only until
  a password is set. It answers 503 when email is not set up, through one new platform
  error-to-status mapping.
- On deploy, existing staging teachers leave the pool until staff tick them in. Every
  seed whose teacher must receive offers puts that teacher in the pool. After the deploy
  the conductor ticks the staging pool teachers back in.
- `adm-manual-match` also edits `matching.py`. Whichever lands second keeps both rules.
- Build on the local branches `feat/adm-families-and-subscriptions` (`StaffRead`) and
  `feat/ntf-email-foundation` until they are on main. This unit lands after both.

- **Q1. Who may become a teacher.** The proposal is that staff create a new account,
  with only a name and an email. An address already used by any account is refused, so
  an existing parent or student cannot be made a teacher here. That would be a later
  unit. Is that right for v1?
- **Q2. The pool gates matching.** The proposal:
  - a teacher out of the pool is offered no new students and cannot accept;
  - existing assignments and booked lessons continue;
  - there is no data migration, so on deploy every existing staging teacher is out of
    the pool until staff tick them in. That is also what `prv-preview-mode`'s isolation
    asks for.

  Agree?
- **Q3. What staff see, and who.** The proposal is name, email, Invited or Active, the
  join date and the pool flag. Every staff user may create teachers and change the
  pool, with no tiers. Acceptable?
- **Q4. The link.** The proposal:
  - creating sends the link straight away;
  - a resend is allowed only until the teacher has set a password, and after that they
    use *Forgot password*;
  - when email is not set up, the account is created and staff are told that no link
    went.

  Agree?

The `hg-arabic-review` batch reviews the Arabic copy. It holds this spec's closure, not
its merge.

**Build preconditions (conductor):** `adm-families-and-subscriptions` (which adds
`StaffRead` and touches the same identity and dashboard files) and `ntf-email-foundation`
(which adds `is_delivery_configured` and `EmailNotConfigured`) have merged to
`backend`/`dashboard` main before the build starts.
