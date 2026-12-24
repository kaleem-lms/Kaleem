---
name: id-signup-silent
phase: v1 programme (wave 5, sec stream)
modules: [identity]
status: approved
created: 2026-12-24
closed: null
---

## Goal

Sign-up gives one answer for every address: "check your email". The page never says whether the
address has an account. If it has one, its holder gets an email that says so, with links to sign in
and to reset the password.

Owner decision, 2026-12-24. Per `rch-d-security-disclosure` this document describes the control only.

Grounded in backend `c6d6dc1`, dashboard `652363f`, meta `8909c03`.

## User flow

1. A person fills in the sign-up form. A format or password-policy error shows under its field, as
   now, and reads the same whether or not the address has an account.
2. They land on "Check your email": "Look for a message from kaleem at a@b.com. It lets you finish
   signing up, or sign in if you already have an account." Below it: resend, "Already have an
   account? Sign in", "Forgot your password?".
3. **New address:** the verification email arrives, as now.
4. **Address with an account:** an email arrives there: "You already have a kaleem account", with
   links to sign in and to reset the password. Nothing in the account changes.

## Which email goes out

The address is looked up without regard to letter case, first among verified addresses (primary or
alias), then among the accounts' own emails.

| The address is | What happens |
| --- | --- |
| on no account | new account, verification email |
| a verified primary or alias | "already have an account" email, to that address |
| the email of an account not yet verified, with a password (an adult's, or a child's whose parent set one) | the verification email again |
| the email of an account with no password yet (a child added by a parent, a teacher added by staff) | its set-password link again |
| an **unverified alias** on another account | not held: new account, verification email |
| the former address of an erased account | not held (erasure removes it): new account |
| the email of a deactivated account, or of one with no address record | "already have an account" email |

- When the address is held, everything typed in the form is dropped: password, name, birthdate,
  account type, language.
- An unverified alias proves nothing about who holds the mailbox, so it does not stop the holder from
  signing up. Whichever account confirms the address first keeps it (allauth allows one verified row
  per address).
- Mail goes to the **stored** address, never to the spelling that was typed.
- A new account's address is stored in lower case. The database's unique constraint then covers two
  simultaneous sign-ups in different case, and sign-in accepts any case. The one that loses such a
  race is treated as a held address and gets the same answer.

## The same answer

- **Response:** 201 in both cases, with a body built only from the request: `email`, `full_name`,
  `account_type`. The account `id` is no longer returned. Same headers.
- **Errors:** every check runs before the lookup, against an unsaved account made from the form: field
  formats (an email is at most 254 characters), birthdate, time zone, password policy. The serializer
  no longer looks the address up.
- **Time:** the slow step is the Argon2 hash. It runs once, before the lookup, in the same code for
  both cases; for a held address the result is discarded. Both cases then queue one email, which the
  worker renders and sends, so mail time is never in the response. What is left is three small inserts
  for a new account. A new address can be timed only once, because that request makes it held. No
  artificial delay (ADR-0080 rejects one: it holds a worker).
- **Without email set up:** the request is the same; the worker logs that email is not configured and
  sends nothing. The page wording changes because the current one, "We've sent a verification link",
  is only right for a new account with email working. The new one tells the person where to look and
  claims nothing was sent. (Read from `production.py` and `platform/tasks.py`; staging was not
  opened.)

## Limit per recipient

New scope `register-email`, a row in ADR-0080's table:

| Scope | Counts | Per | Limit | While the cache is away |
| --- | --- | --- | --- | --- |
| `register-email` | valid sign-ups | email | 3 a day | 503 |

- `AttemptLimit`, strict, keyed on the typed email through `normalise_email`. It is counted after
  validation and before the lookup, so correcting a form costs nothing and the count and the 503 are
  the same for every address.
- Over the limit the answer does not change; the email to a held address is skipped. A new account
  always gets its one verification email.
- 3 a day matches `teacher-application-email`. Resend and reset keep their own 5 an hour.

## Data model delta

None. No migration.

## API delta

- `POST identity/register/`: no "already exists" error; `id` leaves the 201 body; 503
  `rate_limit_unavailable` during a cache outage. The dashboard bundle now in use reads only `email`,
  so both releases work during a deploy, in either order.
- `POST identity/resend-verification/`: same contract. When an address has two unverified rows it
  picks an account's primary one, so the button on the page serves the new account and not another
  account's alias.

## Email

`identity/email/account_exists.{subject.txt,txt,html}`, on the platform layout, in the **account
holder's** language (`mail_locale`), not the requester's. It holds no name, no address and nothing
typed in the form.

| | English | Arabic (draft, `hg-arabic-review`) |
| --- | --- | --- |
| Subject | You already have a kaleem account | لديك حساب في كَلِيم بالفعل |
| Body | Someone tried to sign up for kaleem with this email address. It already belongs to an account, so nothing was created or changed. | حاول أحدهم إنشاء حساب في كَلِيم بهذا البريد الإلكتروني. هذا البريد مرتبط بحساب بالفعل، لذلك لم يُنشأ أي حساب ولم يتغيّر شيء. |
| | If it was you, sign in. If you forgot your password, reset it here: | إن كنت أنت من حاول، فسجّل الدخول. وإن نسيت كلمة المرور، فأعد تعيينها من هنا: |
| | If it wasn't you, you can ignore this email. | إن لم تكن أنت، فيمكنك تجاهل هذه الرسالة. |
| Button | Sign in | تسجيل الدخول |

Links: `/forgot-password` in the body, `/login` on the button. Neither carries a credential.

## Frontend

No new route.

- `RegisterForm`: moves on with the email that was typed; the API's answer is not read. The generic
  field-error handling stays for format and policy errors.
- `/verify-pending` (signed out; also reached from sign-in): title "Check your email", the new body,
  and two links under the resend button, "Already have an account? Sign in" (replacing "Back to sign
  in") and "Forgot your password?". Both strings exist in en and ar. New Arabic body, a draft:
  «ابحث عن رسالة من كَلِيم في بريد {{email}}. من خلالها تُكمل إنشاء حسابك، أو تسجّل الدخول إن كان لديك حساب بالفعل.»

Done = on staging, both cases show the same page (D9, agent Playwright). Reading the email there waits
for the mail credentials.

## Personal data (ADR-0023)

- **What:** a count under a keyed digest of the email. No new stored field.
- **Why:** to limit mail to one recipient.
- **How long:** one day, in the cache.
- **Who sees it:** nobody. Log lines name the scope or the template, never an address.

## Module boundaries

`identity` only, using `platform.throttling` and `platform.tasks`. No event, no cross-module call.

## Out of scope

- A parent adding a child or changing a child's address, staff creating a teacher, and a person adding
  an alias still see that an address is in use: those callers are signed in, and the routes are
  limited or staff only.
- Sign-in, password reset and email verification.
- Asking the person to sign in from the sign-up page, or merging accounts.

## Test plan

- **Backend:** every row of the table above (mail kind, recipient, account unchanged); status, body and
  headers equal for a new and a held address; the same field errors for both; one hash and one queued
  email in both; letter case; the race; the limit, the outage; the email in en and ar.
- **Dashboard unit:** the form moves on with the typed email; the page's copy, both links, axe.
- **e2e (1 flow, about 12 s, in `inbox.spec.ts`):** sign up, verify from the inbox, sign up again with
  the same address and another password: same page text and same API answer; the second email is the
  "already have an account" one; its link leads to sign-in, where the first password works.
- **Existing e2e:** none relied on the old answer. `/verify-pending` is already in the contrast,
  landmark and target-size sweeps, which will cover the new links.
- **Not covered by e2e:** response time, the limit (raised in `local.py`), the Arabic email in a real
  inbox (rendered in unit tests), and delivery by a real provider.

## Open questions

None.
