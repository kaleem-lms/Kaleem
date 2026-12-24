# identity — architecture

The foundational module: one `User` plus optional profile tables, email-based auth via
django-allauth, and the parent↔child relationship. Every other module depends on it.

Spec: `docs/superpowers/specs/2026-06-08-identity-module.md` · Status: shipped (Phase A).

## Data model

```mermaid
erDiagram
    User ||--o| StudentProfile : has
    User ||--o| TeacherProfile : has
    User ||--o| ParentProfile : has
    ParentProfile ||--o{ ParentStudent : "children_links"
    StudentProfile ||--o{ ParentStudent : "parent_links"
    ParentProfile ||--o{ ParentInvite : issues
```

- **User** — single identity. Email is the username (`USERNAME_FIELD = "email"`), no
  `username` field. Roles are *not* on the user; they are expressed by which profile
  tables exist. `is_staff=True` ⇒ admin. A user may hold multiple profiles. `language`
  (`""` = never chosen, else a `settings.LANGUAGES` code; `db_default` so the previous
  release's inserts still work) and `timezone` (IANA name, default `UTC`) are the
  recipient's locale: work done with no request in hand (mail, reminders) reads them.
  `erased_at` (nullable, no default) is set once when the account is erased; see Account
  deletion below.
- **StudentProfile / TeacherProfile / ParentProfile** — `OneToOne` to User. Carry
  role-specific data (student: time + teacher-gender preferences; teacher: availability,
  `is_in_pool`; parent: none yet, a marker).
- **ParentStudent** — many-over-time link, one parent → many children (`unique_together`).
  Deliberately a FK link table, not a `OneToOne`. `origin` says how the link was made:
  `added` (`create_child`), `invite` (`accept_invite`) or `""`, not recorded. See "Who
  manages a child's sign-in".
- **ParentInvite** — a 24h code (`INVITE_TTL`) a parent gives an existing student so the
  student self-links. Issuing a new invite expires any prior unused one.

## Public API (`identity/services.py`)

All inter-module calls enter here — no other module may import identity's models
(enforced by import-linter, contract in `pyproject.toml`).

| Function | Purpose |
| --- | --- |
| `sign_up(full_name, email, password, account_type, birthdate=None, language="", timezone="UTC")` | The public sign-up. Returns nothing: it tells its caller nothing about the address. See "Sign-up". The view passes the request language reduced to its primary subtag, and the browser's zone |
| `register_user(...)` (same fields) | The direct form of the same checks and writes: returns the new adult student or parent with their first profile, and fails on a taken address. For code that needs the account back; no route calls it |
| `create_child(parent_user_id, full_name, email, password=None, preferences=None, *, birthdate=None)` | Child User with a **real parent-provided email** + StudentProfile + link; sends an activation email (verification link if a password was set, else a set-password link that also verifies) |
| `set_child_birthdate(parent_user_id, student_profile_id, birthdate)` | A linked parent records a child's birthdate **only while none is recorded** (one conditional update, so of two parents saving at once one gets `ConflictError`). Not the caller's child: `NotFoundError`. See "A child's birthdate" |
| `get_sign_in_controls(parent_user_id, *, today=None)` | `{child_user_id: SignInControl}` (`parent`, `needs_birthdate` or `student`), the one rule behind both the refusal and the flag the dashboard reads. See "Who manages a child's sign-in" |
| `set_child_password(parent_user_id, student_profile_id, password)` | A parent who manages the child's sign-in sets their password; else `PermissionDeniedError` |
| `set_child_email(...)` / `resend_child_verification(...)` | The same rule: change the child's email (re-sends activation) or re-send a pending activation |
| `set_child_preferences(...)` | Any linked parent edits a child's onboarding preferences |
| `list_parents(student_user_id)` / `remove_parent_link(student_user_id, parent_user_id)` | The parents linked to a student, as `LinkedParent(id, full_name, can_remove)`; an adult student ends a link (`PermissionDeniedError` under 18 or with no birthdate, `NotFoundError` for no such link) |
| `create_invite(parent_user_id)` / `accept_invite(student_user_id, code)` | Parent↔child self-linking |
| `verify_email_address(request, confirmation)` | Confirm the address a verification key names; refused on `email` when another account holds it. See "Email addresses" |
| `resend_confirmation(email)` / `address_to_resend_verification(email)` | Send an unconfirmed address its next step, silent otherwise; the second picks the row, or `None`. See "Auth & HTTP" and "Email addresses" |
| `set_student_profile(...)` | Onboarding preferences |
| `create_teacher_account(email, full_name)` | Staff-driven; unusable password, email pre-verified, `is_in_pool=False`. Refuses any address another account holds (its sign-in address, or one it has verified). The set-password email is the caller's job (`staff_create_teacher`, or the Django-admin break-glass action) |
| `staff_list_teachers()` / `staff_create_teacher(full_name, email)` / `set_teacher_in_pool(user_id, *, in_pool)` / `staff_send_teacher_password_link(user_id)` | The staff teacher tools (adm-teacher-onboarding), below. Reads and writes return the `StaffTeacher` allow-list, never a model |
| `add_email_address(user_id, email, current_password)` | Add a new **unverified** address (password re-auth, uniqueness + cap checks); alerts current primary |
| `set_primary_email(user_id, email_id, current_password)` | Promote a **verified** address to primary (swaps `User.email`); alerts previous primary |
| `remove_email_address(user_id, email_id)` / `list_email_addresses(user_id)` | Remove a non-primary address / list addresses |
| `export_account_data(user_id, current_password)` | The person's own data export: password re-check, then the personal-data registry's `export_user` inside a versioned envelope; alerts the primary address |
| `delete_account(user_id, current_password)` | The person's own account deletion: staff refused, password re-check, then the personal-data registry's `erase_user` (anonymize in place); the `account_deleted` alert is queued after commit. A hook's refusal (a live subscription) propagates unchanged |
| `set_language(user, code)` / `set_timezone(user, tz)` | Save the account's language (`en`/`ar`; blank refused) or IANA zone; unsupported values raise `ValidationError` on the `language` / `timezone` field |
| `get_recipient_locale(user_id)` / `get_recipient_locales(user_ids)` | The `(language, timezone)` `RecipientLocale` to use for work done on a person's behalf. A blank language resolves to `en`, so callers always get a supported code. The bulk read is one query and skips unknown ids; the singular raises `NotFoundError` |
| `staff_search_families(q)` | Staff search (adm-families-and-subscriptions): parents whose name or email, or a linked child's, contains `q` (3 to 100 characters after trimming, else `ValidationError` on `q`). At most 20 results plus a `truncated` flag, ordered by name then id, with each parent's child count. Erased accounts never match; a student with no parent is not a family. Returns `StaffFamilyMatch` rows |
| `staff_get_family(parent_user_id)` | One family for staff: the parent and children as `StaffPerson` (name, email, primary-address verified flag, join date), and the newest 10 invites as `StaffInvite` (state `active` / `used` / `expired`, expiry; the code is not a field of the type). `NotFoundError` for an unknown id, a non-parent and an erased account. Birthdate, `StudentProfile.notes` and preferences are withheld |
| `staff_get_family_user_ids(parent_user_id)` | `(parent_id, [child_ids])` under the same not-found rule, for another module's staff read (billing's family view) |
| `get_profile_types`, `get_children`, `is_parent_of`, `get_*_profile`, `get_user` | Reads |

Errors are typed (`platform.exceptions.ValidationError` / `NotFoundError`) — never bare
`Exception`. Write operations are `@transaction.atomic`.

## Auth & HTTP (`identity/api/`)

- Session cookies + real CSRF, same-site across `app-`/`api-` (ADR-0019). The cookie names are
  per environment (`DJANGO_SESSION_COOKIE_NAME` / `DJANGO_CSRF_COOKIE_NAME`: Django's defaults
  off production, required in production), and the dashboard reads the CSRF name at runtime from
  `/env.js` (ADR-0019 amendment). No JWT. The auth surface is this API only: allauth is the
  library behind `services.py` and mounts no HTTP views (ADR-0010, amended; nothing is served
  under `/accounts/`). Email verification (mandatory) and password-reset links point at the
  dashboard (`/verify-email`, `/reset-password`). Native allauth sign-up is closed in
  `CeleryAccountAdapter.is_open_for_signup`; `LOGIN_URL` is the dashboard login.
- Operator emails also go through services: the admin's "Send password-set email" for
  teachers calls `services.send_password_set_link` (the same dashboard set-password link as
  child activation). A first password on an account with no usable password sends no
  "password changed" alert (ADR-0023).
- Every identity email goes through `kaleem/identity/emails.py` and is rendered in the
  worker: see "Account mail".
- URL-path versioned under `/api/v1/` (ADR-0017). Endpoints: `register/`,
  `resend-verification/`, `verify-email/`, `login/`, `logout/`, `me/` (GET+PATCH),
  `me/emails/` (GET+POST), `me/emails/<id>/primary/`, `me/emails/<id>/` (DELETE),
  `me/student-profile/`, `me/export/` (POST), `me/delete/` (POST), `me/parents/` (GET),
  `me/parents/<parent_user_id>/` (DELETE), `children/`, `children/<id>/birthdate/`, `children/<id>/set-password/`,
  `invites/`, `invites/accept/`, and the two staff reads below. Browsable docs at `/api/v1/docs/` (staff-only off local dev).
  `PATCH /me/` updates `full_name` only — it cannot change the email (see below).
- `GET /me/`, `PATCH /me/` and the login response share one body (`_me_payload`), which
  carries `is_staff`: the caller's own flag, read-only. A `PATCH` that sends `is_staff`
  changes nothing. The dashboard uses it to show the Staff section and guard `/staff`;
  the server control for staff endpoints is `platform.permissions.IsStaff` (ADR-0057).
- **Staff family reads** (`IsStaff`, GET only, ADR-0057; adm-families-and-subscriptions).
  `staff/families/?q=` returns `{results: [{user_id, full_name, email, child_count}],
  truncated}`; `staff/families/<parent_user_id>/` returns `{parent, children, invites}` and
  404 `not_found` when the id is not a live parent. A signed-out caller gets 403
  `not_authenticated`, a non-staff caller 403 `permission_denied`. Each successful read
  writes one `platform.StaffRead` row before it answers (ADR-0069): `identity.staff_family_search`
  naming the returned parents, `identity.staff_family_viewed` naming the parent and the
  children. A search that finds nobody names nobody and writes no row. If the write fails the
  request fails (500) and returns no data. The response serializers are an allow-list: no
  invite code, birthdate, notes or preference field exists in them. The query string is never
  logged (ADR-0053).
- **Limits** (ADR-0080). Refusals are 429 `throttled` with `Retry-After`.

  | Route (POST) | Scope | Keyed on |
  | --- | --- | --- |
  | `login/`, and the Django admin's sign-in | `login`; `login-address` when address limits are on | email and client network; client network |
  | `register/` | `register-address`, when address limits are on | client network |
  | `register/`, a valid form | `register-email` | email |
  | `me/password/`, `me/emails/`, `me/emails/<id>/primary/` | `password-check` | user |
  | `children/`, `children/<id>/email/`, `children/<id>/resend-verification/` | `family-mail` | user |
  | `invites/accept/` | `invite-accept` | user |

  Only unsuccessful sign-ins stay counted: an attempt is given back when the sign-in is
  accepted (`identity/throttling.py`; `identity/admin_login.py`
  wraps `admin.site.login` and is mounted ahead of it). The dashboard turns `Retry-After` into
  one sentence in the person's language (`useThrottleMessage`) on every form above, and on
  forgot password, verification resend, data export and account deletion.
- **Sign-in gives one answer for every refusal** (id-signin-silent). An unknown address, a
  wrong password, an account with no password yet, a right password on an address that is not
  confirmed (staff included) and a deactivated account are all 400
  `{"non_field_errors": [<message>], "error_code": "validation_error"}`: the email or password
  is wrong, or the email is not confirmed yet. `LoginSerializer.validate` refuses in one place.
  The limits count each the same, and a refusal costs the same whether or not the password was
  right: when no account has the typed address confirmed, the authentication backends are given
  a password that matches nobody, and when another account has confirmed it, the backends after
  the one that accepted are asked too. Sign-in sends no mail. The dashboard offers to send the confirmation email after any refusal, to the address
  in the field. The Django admin's sign-in form is not part of this.
- Authenticated mutations require a
  CSRF token (403 without). The signed-out posts (`register/`, `resend-verification/`,
  `verify-email/`, `login/`, `password/reset/`, `password/reset/confirm/`) carry no token and
  check the request's `Origin` instead (`platform.permissions.TrustedOrigin`): 403
  `permission_denied` from an origin that is not this host or in `CSRF_TRUSTED_ORIGINS`.
- **Parent links.** An invite code makes one link: accepting locks the invite and the student's
  row. A changed child address gets a new `EmailAddress` row, so
  an older confirmation key confirms nothing.
- **Credential links.** Email links that carry a single-use credential put it in the URL
  fragment, never the query string: `{FRONTEND_URL}/verify-email#key=…` and
  `{FRONTEND_URL}/reset-password#uid=…&token=…` (password reset and child activation). The
  dashboard reads the fragment (falling back to the query string for links sent before the
  switch), POSTs the credential in the request body, and strips it from the address bar.
  Decision: `docs/adr/0053-access-log-policy.md`.
- **Resend verification** (`POST resend-verification/`, `{email}`): sends an unconfirmed
  address its next step (`services.resend_confirmation`, table below). When an address has
  several unverified rows, the account that signs in with it comes first, then one that has it
  as its primary address, and an address another account holds gets nothing. Always returns 200
  (never reveals whether an email is registered) and is throttled per-email
  (`EmailScopedThrottle`, 5/hour) so it can't be used to email-bomb a recipient.
- **The next step of an unfinished account** (id-signin-silent). The person who reads the
  mailbox chooses the password. One function decides it for the resend and for a sign-up that
  reaches an existing account:

  | The unconfirmed address is | Email |
  | --- | --- |
  | the account's own, and no parent manages its sign-in | set-password link, which also confirms the address |
  | a child's own, with a password the parent set | confirmation link |
  | an account's own, with no password yet | set-password link |
  | an alias, or on a deactivated account | resend: confirmation link |

  "A parent manages it" is `get_sign_in_controls` answering anything but `student` for a linked
  parent. The first email after a sign-up is the confirmation link. A parent's own resend for a
  child is unchanged.
- **Error codes and language** (ADR-0058). Messages follow `Accept-Language`; every error
  body carries `error_code`. One body is written by hand and sets its own: a bad verify-email
  key returns `invalid_verification_key`.

## Who manages a child's sign-in (id-parent-sign-in-scope)

A child's password, sign-in email and activation link are a parent's to change only for a
child **that parent added**, and only **until the child turns 18**. A student who signed up
alone and accepted an invite code keeps their own sign-in; the linked parent still sees
lessons and pays.

`get_sign_in_controls` answers per (parent, child), first match wins:

| Answer | When |
| --- | --- |
| `student` | the link was not made by the parent adding the child, or how it was made is not recorded; or the account is staff or the caller's own |
| `needs_birthdate` | the parent added the child and no birthdate is recorded |
| `student` | the child is 18 or older (the `get_adult_user_ids` rule) |
| `parent` | the parent added the child, who is under 18 |

- The three sign-in routes (`children/<id>/set-password/`, `email/`,
  `resend-verification/`) answer 403 `permission_denied` unless the answer is `parent`.
  Somebody else's child, the caller's own account and a staff account are 404.
  `GET children/` returns it as `sign_in_control`, and the dashboard shows the controls only
  for `parent`, never by the viewer's role.
- `POST children/` refuses a `password` when the birthdate makes the child 18 or older (400
  on `password`): that student chooses their own from the activation email.
- Lessons, booking, availability, preferences, reports, payment and recording a missing
  birthdate do not depend on it.
- **Staff correction.** `origin` is shown, filterable and editable on `ParentStudent` in the
  Django admin (edits are logged): the way out for an added child whose link is not recorded.
- **Links made before `origin`.** Migration `0011` marks a link `added` when it was created
  within 5 seconds after the student's account (the parent's add writes both in one
  transaction) and leaves every other one `""`, which counts as not added. It never writes
  `invite`.
- Personal data (ADR-0023): how a family link was made, used to decide who manages a child's
  sign-in; lives as long as the link and is deleted with it; the parent sees its effect,
  staff see it in the admin, and both people find it in their own data export. Never logged
  or emailed.

### A parent changes how a student signs in

The student gets a security alert when a parent changes the password (to the primary
address) or the address (to the **old** one, with no link). It is queued after the change
commits, only for an account that has been **used** (it has signed in, or its primary address
was verified), and names nobody. Saving the same address again sends none.

### An adult student ends a link

`DELETE me/parents/<parent_user_id>/` deletes the link row and nothing else. Every module
reads links at request time, so from the next request: the family plan no longer covers the
student (no money moves; the parent's subscription is unchanged), booked lessons and the
weekly time stay but no new lessons are generated until the student is covered again, the
parent no longer reads the student's lessons, reports or progress, and a leaderboard
membership that rested on that parent's consent stops counting. There is no undo except a new
invite code. `tests/test_parent_link_removal_effects.py` pins this.

**The parent is told** (id-parent-unlink-notice). After the removal commits,
`emails.send_family_link_removed` queues one email to the parent's primary address, in the
parent's language. It says a family link was removed, that a subscription the parent has is
not changed by it, and links to `/family`. It names nobody. There is no in-app notice:
identity is not a notifications producer (ADR-0059). Nobody is told when the removal is
refused or rolls back, when the parent's account is deactivated, or when the link goes
another way (staff in the admin, either account's erasure): only this service sends it. An
email that cannot be queued is logged and the removal stands.

## The second step for staff (id-staff-second-factor, ADR-0084)

A staff account (`is_staff` or `is_superuser`) is nobody until its session has passed a second
step: a code from an authenticator app, or a one-time backup code. No other account is
affected.

| Piece | Does |
| --- | --- |
| `middleware.SecondStepMiddleware` | The one enforcement point, right after `AuthenticationMiddleware`: a staff session without a mark naming the person's current device is anonymous, for the API, the docs and the admin alike |
| `second_step.py` | Everything about codes and devices; the only importer of allauth's `mfa` internals |
| `mfa_adapter.py` | Encrypts device secrets and backup-code seeds (Fernet, key derived from `SECRET_KEY`, fallbacks read) |
| `api/second_step_views.py` | The routes below |
| `admin_login.py` | The admin's sign-in form has a third field, the code |
| `manage.py staff_second_step` | `status`, `reset`, `prepare`, `enrol` (staging only); `docs/runbook/staff-second-step.md` |

For staff, `POST login/` answers **403** `{detail, error_code: "second_step_required", step:
"code" | "setup"}`, empties the browser's session and signs nobody in. The pending sign-in it
stores lasts 15 minutes, is void on a password change or deactivation, and opens only the
`second-step/` routes.

| Route (under `/api/v1/identity/`) | Who | Does |
| --- | --- | --- |
| `GET second-step/` | pending | `{step}` |
| `POST second-step/verify/` `{code}` | pending | Signs in; answers the `me/` payload |
| `POST second-step/setup/` | pending | `{secret, otpauth_url, qr_svg}` for a first device, the same on a reload |
| `POST second-step/setup/confirm/` `{code}` | pending | Signs in; `{me, backup_codes}`, the ten codes shown once; 409 if a device exists |
| `GET me/second-step/` | staff | `{set_up_at, backup_codes_left}`; 404 for anyone else |
| `POST me/second-step/replace/` `{current_password, code}` | staff | A new secret |
| `POST me/second-step/replace/confirm/` `{code}` | staff | Swaps the device, new codes, other sessions stop working |
| `POST me/second-step/backup-codes/` `{current_password, code}` | staff | New codes |

The `second-step/` posts always check CSRF. Responses carrying a secret are `no-store`. Wrong
codes are limited to 5 in 15 minutes per person (ADR-0080), 503 while the cache is away. There
is no "turn off" and no trusted browser.

**Records.** `StaffSecondStepEvent` (action, reason, operator id, time; no secret) for set up,
replaced, codes renewed, backup code used, reset, enrolled and prepared. Kept 365 days
(`apply_retention`), exported with the device's dates and the number of codes left, erased with
the account. The primary address gets a security alert when a device is set up, replaced or
reset, when codes are renewed and when a backup code is used.

## A child's birthdate (id-child-birthdate)

`User.birthdate` (nullable) decides the under-18 rules: messaging, attachments and the
leaderboard read a missing one as under 18, at request time, so recording one needs no
event. A parent gives it on the add-child form and can fill it in once for a child who has
none; a correction is staff's, in the Django admin (the user change form, with its edit
log). There is no age gate: an adult child may be added, and the adult rules then apply.

- `POST children/` requires `birthdate`, checked by the same rule as sign-up
  (`api/serializers.validate_birthdate`: not in the future, not more than 120 years ago).
- `GET children/` returns `has_birthdate` only. No parent, teacher, other-family or staff
  response returns the date.
- `POST children/<student_profile_id>/birthdate/` `{birthdate}`: 200; 400 on `birthdate`;
  404 not the caller's child; 409 `conflict` when a date is already recorded.
- Personal data (ADR-0023): a child's date of birth, given by their parent, used to apply
  the under-18 rules; kept for the life of the account (the erase hook clears it); shown on
  no screen (the person finds it in their own data export; staff can edit it in the admin);
  never logged or emailed.

## Sign-up (id-signup-silent)

`POST register/` gives one answer for every address: 201 with `email`, `full_name` and
`account_type`, all taken from the request. There is no account `id` in it. The dashboard then
shows "Check your email", with links to sign in and to reset the password. What differs is the
email that goes to the address.

1. Every check that can refuse runs first, against an unsaved account made from the form: field
   formats (an email is at most 254 characters, also in lower case), birthdate, time zone,
   account type, password policy. The password is hashed here, once, whatever follows.
2. The `register-email` count is taken for the typed email.
3. The address is looked up without regard to case: verified `EmailAddress` rows first, then
   `User.email`. An unverified alias holds nothing.

| The address is | What happens |
| --- | --- |
| on no account | new account in lower case, verification email |
| a verified primary or alias | "you already have an account" email, to the stored address |
| the email of an account not yet verified, with a password | its next step: the set-password link, or the verification email for a child whose parent manages the sign-in (see "The next step of an unfinished account") |
| the email of an account with no password yet (a child added by a parent, a teacher added by staff) | its set-password link again |
| an unverified alias on another account | not held: new account, verification email |
| the former address of an erased account | not held: new account |
| the email of a deactivated account, or of one with no address record | "you already have an account" email |

For a held address everything typed is dropped and nothing about the account changes. Two
sign-ups for one free address at once are settled by the unique constraint on the lower-case
address: the second is answered as held.

Over `register-email` (3 a day) a held address is sent nothing and the answer is the same; a new
account always gets its verification email. While the count cannot be kept, sign-up answers 503
`rate_limit_unavailable` for every address (ADR-0067).

Signed-in callers who add an address (a parent adding or changing a child, staff creating a
teacher, a person adding an alias) are still told when it is in use.

## Language and time zone (ntf-recipient-locale-tz)

`GET /me/` (and `login/`) return `language` and `timezone`; `PATCH /me/` accepts either,
through `set_language` / `set_timezone`, inside one transaction with `full_name`, so a bad
zone cannot leave a name half-saved. No new endpoint.

**The rule: this device's own choice wins, and the account seeds a device that has none.**
The dashboard keeps `kaleem-locale` in `localStorage`, and only an explicit change writes
it (the first render of a device with no choice no longer does). `AccountLocaleSync`
(mounted for the whole signed-in app) adopts `me.language` when the device holds no choice,
and saves an explicit change to the account; a device that already chose keeps its choice
and writes nothing, so a stale browser cannot overwrite a newer choice made elsewhere.
Before sign-in the toggle changes the device only; `register` records the negotiated
request language and the browser's zone. Account mail is written in the recipient's
language (see "Account mail" below); notification mail calls `get_recipient_locale(s)`.

Personal data (ADR-0023): a language code and a zone name per account, children included
(a parent-created child starts at `""` / `UTC`); kept for the account's lifetime; visible to
the user (`/account`, `GET /me/`, the data export) and to staff (Django admin); neither is
logged.

## Client-side validation messages (lb-zod-i18n)

The dashboard's identity forms (login, register, password reset, account, family, invite)
validate with zod through `zodResolver`. Their messages are not written in the schema:
`schemas.ts` imports `z` from `@/lib/zod`, whose global error map resolves each issue to a
key in the lazily loaded `validation` catalogue, in the page's language when validation runs.
The one refine here (`birthdateSchema`, used by sign-up and the two child forms) names its key with `params: { key }`. Server
field errors are separate and already localized by the backend (ADR-0058). The developer
guide (`docs/developer-guide/i18n.md`, "Validation messages") has the rules.

## Account mail

Seven kinds go out (spec `docs/superpowers/specs/2026-11-22-ntf-identity-emails-relayout-design.md`):
the email verification, a set-password link (a child's activation, a teacher's onboarding),
the password reset, the notice that an address already has an account (`account_exists`, sent
by sign-up, with links to sign in and to reset the password, neither carrying a credential),
the security alert (eight actions: address added, primary changed,
password changed or reset, data exported, account deleted, and a password or sign-in address
changed by a parent), and the notice to a parent that a student removed the link to them
("An adult student ends a link"). All are mandatory account mail,
so there is no preference and no `List-Unsubscribe`, and none is a `notifications` kind
(`D-ntf-template-ownership`: the copy stays with its module).

- **Queued, not rendered, in the request.** `emails.py` is the one place identity mail is
  queued from. It calls `platform.tasks.send_templated_email.delay` with a template name
  (`identity/email/<name>`) and a JSON-safe context of plain strings, plus the recipient's
  language and zone. The worker renders `.subject.txt`, `.txt` and `.html` on the platform
  layout, so no request, site or active language reaches the copy. Each email has one action
  link: on its own line in the text part, a 44px button in the HTML part. `account_exists` adds
  a second, plain link in its body (the password reset), also on its own line in the text part.
- **No one is named.** A body holds no address and no name (ADR-0023); the one address in
  the message is the support address in the layout's footer. The credential in a link rides
  the URL fragment (ADR-0053). The queued task's `argsrepr` and `kwargsrepr` are address-free
  too (`platform.md`).
- **Which language** (`emails.mail_locale`): the recipient's own `User.language`; else, for
  a child who never chose, their parent's, the lowest parent id when there are two (a
  parent-created child's language stays blank until they pick one, so an Arabic-speaking
  family's child would otherwise always get English); else English. Nothing is written to
  the child's row, and the zone is always the user's own. A deleted account's locale is read
  before `erase_user`, which resets it.
- **allauth sends nothing of its own.** `CeleryAccountAdapter.send_confirmation_mail` queues
  `verify_email` (the signup, a new address, a child's and a resend that sends the
  confirmation link all say the same, and it reads nothing from `request`, which is `None` on
  the child path; "The next step of an unfinished account" says when a resend sends the
  set-password link instead). `send_mail` refuses
  every other allauth template and logs ERROR naming the template, never the address. That
  closes the three templates that echo an address (`account_already_exists`,
  `unknown_account`, `email_changed`) and any template a later allauth release adds.
  `ACCOUNT_EMAIL_SUBJECT_PREFIX` no longer affects anything sent.
- **Failure.** The request never fails because of mail. Not configured (production before
  the setup step): the worker logs ERROR naming the template. A suppressed domain: INFO.
  Transient SMTP failure: three retries with backoff. A permanent one: logged, not retried.
  An unknown security-alert action raises `ValueError` before anything is queued.
- **Blue-green.** `send_templated_email` shipped in `ntf-email-foundation`'s deploy, one
  release before identity called it, so an old-colour worker never receives a task name it
  does not know. `send_email_message` stays for one release for an old-colour web process.
- **Not verifiable here:** how Gmail, Outlook and the Android mail app lay out the
  right-to-left table and size the button, whether a client keeps the `#uid=…&token=…`
  fragment intact when the link is tapped, dark-mode inversion, the Arabic font fallback and
  deliverability (`hg-mail-client-render`). The Arabic copy is a draft until
  `hg-arabic-review`.

## Password policy (lb-password-policy)

Every password kaleem stores meets Django's standard validator set, configured in
`AUTH_PASSWORD_VALIDATORS` (`config/settings/base.py`): `UserAttributeSimilarityValidator`
(on `email` and `full_name`, the fields this `User` has), `MinimumLengthValidator` at 10,
`CommonPasswordValidator` and `NumericPasswordValidator`. The one place that applies it is
`services._set_new_password(user, password, *, field)`, which `register_user`, `create_child`,
`set_child_password`, `change_password` and `confirm_password_reset` (so the reset, child
activation and teacher first-password links) all call. A refusal is the platform
`ValidationError` on the field the person typed (`password`, or `new_password` for change
and reset), `error_code: "validation_error"`, in the request language; nothing is written.
The serializers carry no minimum of their own, so there is one length rule and one wording.

The policy applies when a password is **set**, never at sign-in: an existing password keeps
working until its owner next changes it, and there is no migration or forced reset. allauth
mounts no HTTP route here, so its forms are not a path; Django admin and `createsuperuser`
run the same validators. Seeds write hashes directly, so each is covered on its own:
`seed_e2e`'s password is asserted against the validators for every seeded account (a test),
and `seed_staging_pool` runs `validate_password` on the password it reads from stdin and
refuses without ever printing it. The dashboard refuses fewer than `PASSWORD_MIN_LENGTH`
(10) characters in the five new-password schemas before sending; every other refusal comes
from the server and shows under the field.

## Email addresses (ADR-0022)

A user may hold multiple `EmailAddress` rows (allauth's table — no new model). `User.email`
(unique, the `USERNAME_FIELD`) is **derived state**: it always tracks the `primary`
address and is mutated only by allauth's `set_as_primary()`, never by a manual write.

Lifecycle — "change my email" is **add → verify → set-primary**:

1. `POST /me/emails/` adds a new address **unverified** and non-primary. It requires the
   current password (re-auth), rejects duplicates / addresses another account holds, and
   is capped (`ACCOUNT_MAX_EMAIL_ADDRESSES`, default 5). Existing addresses are untouched,
   so login and the verification gate keep working off the old verified address.
2. The new address is verified through the existing `verify-email/` confirm-by-key flow.
   Confirming only sets `verified=True`; it does **not** auto-promote.
3. `POST /me/emails/<id>/primary/` promotes a **verified** address to primary (password
   re-auth), swapping the login identity. The previous primary remains a verified
   secondary address that still authenticates.

**Which account holds an address.** An address is taken when it is some account's sign-in
address (`User.email`) or a verified address of some account. **An unverified extra address
reserves nothing**: listing an address does not stop its owner from signing up, being added
as a child or being created as a teacher. Sign-up (which answers the same either way, see
"Sign-up"), add-a-child, change-a-child's-address, create-a-teacher and add-an-address all
apply this one rule, so two accounts can hold the
same address as long as at most one of them holds it in the sense above. Consequences:

- A later **verify**, **set primary** or **password set by link** for an address another
  account holds answers 400 with `email`: "This email is already in use.", and changes
  nothing. The same answer covers a race that only the database constraint catches.
- **Resend** mails the account that signs in with the address before one that only lists it,
  and sends nothing for an address another account holds. The answer is always 200.
- The database constraints are unchanged: one sign-in address, one verified row per
  address, one primary per account, one row per account and address.

A **security alert** email goes to the current primary on add, and to the *previous*
primary on promotion (so the real owner is warned of an unauthorised change). The primary
address cannot be deleted (`DELETE /me/emails/<id>/`); promote another first. The old
insecure `PATCH /me/ {email}` path was removed — email changes go only through these
endpoints.

## Data export (lb-gdpr-data-export, ADR-0023, ADR-0048)

`POST /api/v1/identity/me/export/` with `{current_password}` downloads the signed-in person's
own data as one JSON attachment (`kaleem-data-export-<date>.json`): the envelope and
per-module sections are described in `platform.md`. Session auth with CSRF; a wrong password
is the same 400 as add-email and change-password; `ScopedRateThrottle` scope `data-export`,
`10/hour` per user, wrong guesses counted. Success sends the `data_exported` security alert
to the current primary address (English, like the others). Nothing is stored, and the log
line records the user id, section names and byte size, never content. Staff have no view of
it. A parent exporting for a child who cannot sign in is out of scope (lb-parent-acts-for-
child). The `identity.account` hook exports email, name, birthdate, timezone, language, dates, the
person's allauth addresses (address, primary, verified), which profiles exist with their
preference fields, and family links as `{user_id, linked_at, origin}`; allauth's `mfa` and
`socialaccount` tables are not written by any product flow yet, so they are not exported.

## Account deletion (lb-gdpr-erasure, ADR-0023, ADR-0048)

`POST /api/v1/identity/me/delete/` with `{current_password}` erases the signed-in person's
account by anonymizing it in place, ends the session and answers 204. Session auth with CSRF;
a wrong password is the same 400 as the export; staff get 403 (an admin removes staff);
a live subscription is 409 `subscription_active`; `ScopedRateThrottle` scope
`account-delete`, `5/hour`, wrong guesses counted. The alert (`account_deleted`, English)
goes to the primary address the account had, once, after the erasure commits; if it cannot
be queued that is logged and the deletion stands. The log line is
`identity.account_deleted user_id=<id>`.

`identity.User.erased_at` (nullable, set once) marks an erased account. It is also the closure
clock lb-gdpr-retention-jobs reads. The `identity.account` erase hook (order 900, last):
deletes the allauth `EmailAddress`, `mfa` and `socialaccount` rows, both sides of every family
link and the person's invites; sets `email` to `erased-<id>@erased.invalid` (unique, never
deliverable, so the address can register again), blanks the name, birthdate, language and
`last_login`, sets `timezone` to UTC, makes the password unusable (which ends every other
session) and sets `is_active=False`, clears groups and permissions; resets the profiles'
notes and preferences (a teacher leaves the pool); rewrites admin `LogEntry.object_repr`
values that name one of the person's addresses as a whole address (never as a part of a longer one) to `erased user <id>`. Erasing a parent
unlinks their children, who keep their accounts; no one but the erased person is told.

A later sender that mails an inactive user hits an undeliverable `.invalid` address:
notification code should skip `is_active=False` recipients.

## Retention jobs (`identity/retention.py`, lb-gdpr-retention-jobs)

`identity.tasks.apply_retention` (a thin wrapper over `services.apply_retention(*,
now=None) -> {"sessions": n, "admin_log": n, "second_step_events": n}`) runs nightly at **03:29** UTC (beat entry `identity-apply-retention`) and deletes three
things. Staff second-step events older than 365 days (the staff-read window); and, per
lb-dec-retention ("logs 30 days"), expired session rows (the configured session
engine's `clear_expired()`, what `clearsessions` runs, always judged against the real clock),
and Django admin `LogEntry` rows whose `action_time` is more than 30 days old, in batches of
1000. It never touches the anonymised `User` and profile rows: other people's lessons, chats
and reports point at them, and erasure already removed everything personal from them. The
12-month clock on a closed account is billing's (see `billing.md`, "Retention purge"), which
asks `services.erased_before(user_ids, cutoff)` which of its candidates were erased in time.
Idempotent, so both blue-green colours dispatching it is harmless. Application and container
logs are not this job's: an infra unit (`lb-server-log-retention`) bounds them.

## Staff teacher onboarding (adm-teacher-onboarding)

`/api/v1/identity/staff/teachers/`, all `IsStaff` (ADR-0057), every success audited through
`platform.staff_reads` (ADR-0069) with ids only. The Django-admin action stays as break-glass.

| Route | Does | Audit action |
| --- | --- | --- |
| `GET staff/teachers/` | Live teachers by `full_name`, at most 200 plus `truncated`. An empty list writes no row | `identity.staff_teachers_listed` |
| `POST staff/teachers/` | `{full_name, email}` creates the account and queues the set-password link on commit. `password_link` is `sent`, or `not_configured` when `platform.email.is_delivery_configured()` is false (the account still exists) | `identity.staff_teacher_created` |
| `PATCH staff/teachers/<id>/` | `{is_in_pool}`, idempotent. 404 for an unknown id, a non-teacher or an erased teacher | `identity.staff_teacher_pool_changed` |
| `POST staff/teachers/<id>/password-link/` | 202. 409 `conflict` once a password is set; 503 `email_not_configured` when email is not set up (the platform status map carries `EmailNotConfigured`); same 404 rule | `identity.staff_teacher_password_link_sent` |

Staff see name, email, whether a password is set, the join date and the pool flag. Gender,
subjects, availability, timezone, language, last login and `internal_notes` are withheld by the
`StaffTeacher` dataclass. Only new accounts become teachers here: an address any account already
uses is refused on `email`, so a parent or student cannot be turned into a teacher by this tool.
`is_in_pool` gates matching; see `scheduling.md`. Teachers an e2e run creates carry the
`e2e.onboard.` prefix, which `seed_e2e` prunes.

## e2e fixtures

`seed_e2e` (dev/CI only, refuses with `DEBUG=False`) converges a fixed set of accounts on
every run, including `is_staff`: it is set on each account every time, so a fixture that
drifted to staff goes back. There are three staff accounts and none holds a role profile.
`e2e.staff@kaleem.test` is the one every staff flow signs in as; `e2e.staff.code` and
`e2e.staff.new` belong to `staff-second-step.spec.ts`. The first two get a device with a fixed
fixture key on every run (`STAFF_TOTP_SECRET`; `dashboard/e2e/support/totp.ts` computes the
code), and `e2e.staff.new` has its device removed. `login(page, "staff")` signs in through the
real form once per run and reuses that session, because a code works once.
`e2e.locale@kaleem.test` is a parent owned by `account-locale.spec.ts`, which stores a
language and a zone on it; every run converges every account's `language` back to `""` and
this one's `timezone` to `UTC`, so a stored `ar` cannot reach a shared account.
`e2e.erase@kaleem.test` is a bare student owned by `account-delete.spec.ts`, which erases it;
the next seed finds no row under that address and creates a fresh account.
`e2e.link.parent`, `e2e.link.child` (added by the parent, under 18) and `e2e.link.student`
(adult, linked by invite) are owned by `parent-link.spec.ts`, which removes the student's
link; every run links them again. Every other seeded guardian link is `added`.

## v1 decisions worth knowing

- **Children have a real, parent-provided email and can log in.** `create_child` takes an
  email (uniqueness-checked), creates an unverified `EmailAddress`, and sends an activation
  email — the standard verification link when the parent set a password, or a set-password
  link (which also verifies the email on use) when they didn't. The parent manages the
  child's preferences from `/family`, and the email, password and activation while "Who
  manages a child's sign-in" says so; a Verified/Pending badge reflects state. Legacy children created before this change (with a
  `child.<uuid>@placeholder.kaleem` placeholder) are migrated the first time the parent sets
  a real email via `set_child_email`. (Superseded the earlier v1 "children have no email"
  design — see the Phase A retrospective, ADR-0024.)
- **Teachers are admin-created**, not self-registered, and start out of the matching pool
  (`is_in_pool=False`). Admin UX lives in the React dashboard, not Django admin
  (ADR-0013); Django admin is internal-only.
