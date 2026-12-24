---
name: id-signin-silent
phase: v1 programme (wave 5, sec stream)
modules: [identity]
status: approved
created: 2026-12-24
closed: null
---

## Goal

Every refused sign-in gives one answer. The page says that the email or password is wrong, or that
the email is not confirmed yet, and always offers to send the confirmation email again.

Owner decision, 2026-12-24. Per `rch-d-security-disclosure` this document describes the rule only.

Grounded in backend `340c115`, dashboard `dec81e4`, meta `2d4d1ea`: the heads of
`feat/id-signup-silent`, which holds `id-staff-second-factor` and was not on the trunks yet.

## User flow

1. A person submits `/login` and it is refused. An alert says: "The email or password is wrong, or
   the email is not confirmed yet." Under it is a button, "Resend verification email".
2. They press it. The page stays, and says: "If that account needs verification, a new link is on
   its way." The button sends the address now in the email field; if that is not a valid address,
   the field says so and nothing is sent.
3. They follow the link in the email, then sign in.
4. After too many attempts the alert says how long to wait, as now, with the same button under it.
   If the resend itself is over its limit, its wait is shown.
5. Staff with a right password and a confirmed address go on to the second step, as now.

## The same answer

| Refused because | Answer |
| --- | --- |
| no account has the address | the one answer |
| the password is wrong, or the account has none yet | the one answer |
| the password is right, the address typed is not confirmed (staff included) | the one answer |
| the account is deactivated | the one answer |

- **Response:** 400, `{"non_field_errors": [<message>], "error_code": "validation_error"}`, the same
  headers apart from the per-request `X-Request-ID`. The confirmed-address rule moves from `LoginView`
  into `LoginSerializer.validate`, so there is one line that refuses. No session is touched.
- **Limits (ADR-0080):** an attempt is given back only when the sign-in is accepted: signed in, or
  passed on to the second step. Every row above counts, for `login` and `login-address` alike.
- **Time:** the slow step is the password hash, and a refusal costs the same whether or not the
  password was right. When no account has the typed address confirmed, nobody can sign in with it,
  so the authentication backends are given a password that matches nobody. When another account has
  confirmed it and a backend accepts, the backends after that one are asked too and their answer is
  ignored. In the usual case, at most one account per address, every row costs two hashes, one per
  backend. The backend list does not change: a session names its backend, so editing the list would
  sign everyone out. No artificial delay (ADR-0080 rejects one).
- **Mail:** sign-in sends none.

## Which email the resend sends

Decision: **the person who reads the mailbox chooses the password.** A mail that finishes setting up
an account carries the set-password link, which also confirms the address, unless a parent manages
that sign-in. One small function decides it for the resend and for a sign-up that reaches an existing
account (`id-signup-silent`):

| The unconfirmed address is | Email |
| --- | --- |
| the account's own, no parent manages its sign-in | set-password link |
| a child's own, with a password the parent set | confirmation link, no change |
| any account's own, with no password yet | set-password link |
| an alias, or on a deactivated account | resend: confirmation link, no change |

- "A parent manages it" is `get_sign_in_controls` answering anything but `student` for a linked
  parent. An added child with no birthdate recorded therefore keeps today's mail, and one who has
  turned 18 chooses their own password, as in `id-parent-sign-in-scope`.
- Why yes for an adult: it is one rule for every unfinished account, it reuses the link, page and
  template that exist, and it serves whoever forgot the password they first typed. The cost: a person
  who only lost the first email chooses a password again. That first email's link still works.
- Why not for a child: the parent chose the password and the parent's own resend sends the
  confirmation link. Both paths must say the same.
- The first email after a sign-up is still the confirmation link.

The set-password email's sentence has to fit all three readers (child, teacher, own sign-up):

| | English | Arabic (draft, `hg-arabic-review`) |
| --- | --- | --- |
| Email | Choose a password to finish setting up your kaleem account. This also confirms your email address. | اختر كلمة مرور لإكمال إعداد حسابك في كَلِيم. وبذلك يتأكد بريدك الإلكتروني أيضًا. |
| Sign-in | The email or password is wrong, or the email is not confirmed yet. | البريد الإلكتروني أو كلمة المرور غير صحيحة، أو لم يتم تأكيد البريد الإلكتروني بعد. |

## Nobody is stranded

- **Own sign-up, unconfirmed:** the button, or signing up again, sends the link.
- **Child without a password:** the button now sends the set-password link, as the parent's own
  resend does.
- **Child with a parent-set password:** the confirmation link, from the button or the parent.
- **Teacher added by staff:** their address is recorded as confirmed, so the resend sends nothing.
  "Forgot your password?" on the same page works for them, and staff can send the link again.
- **`/verify-pending`** still follows every sign-up. Sign-in no longer leads there.

## Data model delta

None. No migration.

## API delta

- `POST identity/login/`: the `email_not_verified` code is retired and not reused. The refusal's
  message is new and still follows `Accept-Language`.
- `POST identity/resend-verification/`: same request, answer and limit; the email follows the table.

Either release order works: an older dashboard shows the new message as text, and the new one shows
an older API's message with the button.

## Frontend

No new route, `/login` (signed out).

- `LoginForm`: the not-verified branch, `onNotVerified` and `root.notVerified` go. Whenever the form
  shows a refusal, the resend control follows it, without looking at the status or code. The second
  step is not a refusal.
- `ResendVerification`: the button, the sent message and the refusal, taken out of
  `VerifyPendingPage` and used by both pages.
- Accessibility: the message is an `alert` and is announced again on each refusal; the button is the
  next thing after it in reading order and outside it, so it is not read as part of the message; the
  sent message is a `status`. Logical layout only, so it mirrors in Arabic. Target at least 24px.
- Copy removed: `auth.notVerified` and the unused `auth.invalidCredentials`, en and ar.

Done = on staging, a refused sign-in in both themes, in Arabic and at 320px (D9, agent Playwright).
Reading the email there waits for the mail credentials.

## Personal data (ADR-0023)

Nothing new is stored, logged or shown.

## Module boundaries

`identity` only. No event, no cross-module call.

## Out of scope

- The Django admin's sign-in form, password reset, and the parent's resend for a child.
- Confirmation of an address a signed-in person adds.
- Limits: no rate changes.

## Test plan

- **Backend:** status, body, headers, hash count and limit count equal for every row of the first
  table, in en and ar; no mail; staff confirmed and unconfirmed; every row of the email table from
  both the resend and the sign-up; following the set-password link confirms the address and the
  chosen password signs in, the earlier one does not.
- **Dashboard unit:** message and button for a 400, a 429 and a network failure, none before a
  refusal, on field errors or for the second step; the address sent; sent, limited and invalid-address
  states; announced again on a second refusal; axe, en and ar.
- **e2e, 2 flows (about 17 s):** (1) in `inbox.spec.ts`: sign up, do not confirm, sign in with the
  right password, a wrong one, and an unknown address, all answered alike; press the button, follow
  the email, choose a password, sign in with it. (2) In `identity.spec.ts`: a refused sign-in in
  Arabic at 320px, axe in both themes, no sideways scroll, button at least 24px.
- **Existing e2e:** `identity.spec.ts` already has one flow on an unconfirmed sign-in ("refuses to
  log in an unverified account", the seeded `e2e.unverified`); it asserts that an alert shows and
  still passes. The new `inbox.spec.ts` flow adds that the status, body and message are identical to
  the other refusals, and that the button finishes the account. Three flows assert the old sentence
  and change: `login-throttle`, `account-delete`, `server-strings`.
- **Not covered by e2e:** response time (measured once by hand), deactivated and staff rows, the
  child and alias emails (backend tests), the Arabic wording, delivery by a real provider.

## Open questions

None. The owner answered the product question; the second email rule was left to this spec.
