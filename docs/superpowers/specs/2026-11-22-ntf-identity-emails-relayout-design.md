---
name: ntf-identity-emails-relayout
phase: v1 (wave 4, notifications stream)
modules: [identity, platform]
status: approved (owner, 2026-11-22)
created: 2026-11-22
closed: null
---

## Goal

identity sends five kinds of mail: email verification, password reset, a child's
activation, a teacher's password-set link, and security alerts. All five are English plain
text, rendered in the web request, and handed to `platform.tasks.send_email_message`.
This unit moves all five onto the bilingual layout from `ntf-email-foundation`. Each is
rendered in the worker in the recipient's stored language (`ntf-recipient-locale-tz`), with
an HTML part, and the body names no one.

It also closes allauth's own mail. That is the ISSUES "Blocks launch" item: three allauth
templates echo an email address in the body. Today they are unreachable, and after this
unit kaleem sends no allauth-rendered mail at all.

It rests on these, all landed or answered:

- `ntf-email-foundation`: `render_email`, the layout, `send_templated_email`, and the
  address-free send errors. It lands before this unit, in an earlier deploy.
- `ntf-recipient-locale-tz`: `User.language`, `User.timezone` and
  `identity.services.get_recipient_locale`.
- `lb-allauth-surface-lockdown`: native signup is closed, and every link carries its
  credential in the URL fragment and opens a dashboard page.
- `lb-access-log-redaction`: ADR-0053, credentials stay out of URLs that reach a server.
- The owner's 2026-10-25 rule: mail credentials come in the final setup step. Until then
  production reports delivery as "not configured".

## User flow

Each email reaches the recipient as one `multipart/alternative` message, text part first.
An Arabic reader gets `lang="ar" dir="rtl"`, the Arabic wordmark and Arabic copy in both
parts. Each email has one action link, which sits on its own line in the text part and is
a ≥44px button in the HTML part. The body names no person and holds no address
(ADR-0023). The one address in the message is the support address in the layout's footer.

| Email | Trigger (unchanged) | Subject (English) | Link |
| --- | --- | --- | --- |
| Verify your address | register, resend verification, add an address, a child with a parent-set password | **Confirm your kaleem email address** (was allauth's `[Kaleem] Please Confirm Your Email Address`) | `/verify-email#key=…` |
| Set your password | a child without a password, `set_child_email`, `resend_child_verification`, the operator's teacher action | Set your kaleem password | `/reset-password#uid=…&token=…` |
| Reset your password | `request_password_reset` (verified address only, silent otherwise) | Reset your kaleem password | `/reset-password#uid=…&token=…` |
| Security alert | address added, primary changed, password changed or reset, data exported, account deleted | Security alert: a change was made to your kaleem account | `/account`, `/forgot-password`, or none for a deleted account |

The English body copy stays as it is today. The allauth greeting ("Hello from !", an ISSUES
item) and sign-off go, because the layout's header and footer replace them. The Arabic
copy is a draft for `hg-arabic-review`, which holds spec closure but not the merge.

**Which language:**

1. The recipient's own `User.language`, through `get_recipient_locale`.
2. **A child who never chose a language** gets mail in their parent's language, with the
   lowest parent id if there are two. This is new and the owner approved it on
   2026-11-22 (see Open questions). The parent-created child is the common case: their `language` is
   `""` until they choose one, so without this rule an Arabic-speaking family's child
   always gets English activation mail. Nothing is written to the child's row.
3. Otherwise English (`render_email`'s fallback).

For a deleted account the locale is read **before** erasure, because erasure resets
`language` to `""`, in the same way that `former_address` is read before it today.

**allauth's own mail.** `CeleryAccountAdapter.send_mail` sends nothing. It logs ERROR with
the template prefix and no address. The only allauth mail kaleem uses is the email
confirmation, and that now goes through `send_confirmation_mail`, which this unit
overrides. So every other allauth template, including the three that echo an address,
has no path to a mailbox. Leaving them unreachable is the control. Overriding each one by
hand would leave the next allauth upgrade's new template live.

**Failure cases.** None is new, and the request path never fails because of mail:

| Case | What happens |
| --- | --- |
| Delivery not configured (production before the setup step) | the worker logs ERROR naming the template; the request has already succeeded. This is how every identity mail behaves until the setup step |
| The recipient's domain is suppressed (staging pool, erased placeholder) | logged at INFO, not sent |
| Transient SMTP or connection failure | retried 3 times with backoff by the foundation task |
| Permanent SMTP failure, refused recipient | logged, not retried |
| An unknown security-alert action | `ValueError`, raised before anything is queued, as today |
| allauth tries any other mail | nothing is sent; ERROR with the prefix |

## Data model delta

None. No migration. The unit reads `User.language`, `User.timezone` and the parent link,
all of which exist already.

**Personal data (ADR-0023):**

- **What:** the recipient's address, language and zone, and for a child with no language
  the parent's language. Nothing new is stored.
- **Why:** to deliver the account mail the person or their parent asked for, in a
  language they read.
- **How long:** for one send. The address and the link travel in the broker message for
  as long as it waits, as they do today with `send_email_message`. The task is
  `ignore_result=True`, so neither reaches the result backend. **New control:** the
  task message's `argsrepr` and `kwargsrepr`, which Celery's worker uses in its log
  records, events and error integrations, hold only the template name and the language.
  They never hold the address or the link. This closes the ISSUES line the foundation
  left for this unit.
- **Who sees it:** the recipient, and the mail provider as processor.

**Expand/contract (blue-green).**

- `send_templated_email` ships in the foundation's deploy. This unit's deploy is its first
  caller, so an old-colour worker never receives a task name it does not know. **This unit
  must not ride the same deploy as `ntf-email-foundation`.**
- `send_email_message` stays. An old-colour web may still enqueue it during the window, and
  the CI worker probe uses it. After this unit nothing in identity calls it, and its
  removal is an ISSUES line for a later release.
- The removed `kaleem/templates/account/email/*` overrides were only read by the web
  process, so removing them is not a cross-colour concern.

## API delta

There is no HTTP change. Endpoints, status codes and response bodies are identical. The
Python changes:

**identity**

- New private module `kaleem/identity/emails.py`. identity's mail is queued from here and
  nowhere else:
  - `RecipientLocale` is defined here and re-exported by `services` (built as: `services`
    imports `emails`, so the dataclass could not stay in `services` without an import
    cycle; `services.RecipientLocale` still resolves).
  - `mail_locale(user) -> RecipientLocale`: the rule above.
  - `queue_email(*, to, template, context, locale) -> None`: calls
    `send_templated_email.delay(...)`. `context` is JSON-safe: plain strings only, with
    no lazy string and no model.
  - `send_verification(confirmation, *, link)` (built as: the adapter has already built
    the link, and the signup and the resend say the same, so the `signup` flag is not
    carried), `send_set_password_link(user)`,
    `send_password_reset_link(user, to)` and
    `send_security_alert(*, to, action, locale)`. The last keeps today's exhaustive
    `action` check, which raises on an unknown action.
- `CeleryAccountAdapter`:
  - `send_confirmation_mail(request, emailconfirmation, signup)` builds the link with the
    existing `get_email_confirmation_url` and calls `emails.send_verification`. It reads
    nothing from `request`, which is `None` on the child path.
  - `send_mail(...)` refuses, as described above.
- `services.py`: `_send_set_password_link`, `request_password_reset` and
  `_send_email_security_alert` call `emails.*`. Their signatures and callers are
  unchanged, except that the alert takes the locale (or the user) beside the address, and
  `delete_account` reads it before `erase_user`.
- Templates go in `kaleem/identity/templates/identity/email/`: `verify_email`,
  `set_password`, `password_reset` and `security_alert`, each as `.subject.txt`, `.txt` and
  `.html` extending `platform/email/layout.*`. `security_alert` branches on `action`.
- `kaleem/templates/account/email/email_confirmation{,_signup}_message.txt` are deleted,
  because nothing renders them now.
- `identity/locale/ar/LC_MESSAGES/django.po` gains the new msgids with Arabic drafts.

**platform** (two small additive changes on top of the foundation):

- `send_templated_email` gets a task base whose `apply_async` always sets
  `argsrepr="()"` and a `kwargsrepr` naming only `template` and `language`. It lives on
  the task, not in identity, so a future caller cannot forget it.
- `layout.txt` and `layout.html` wrap the button text in
  `{% block action_label %}{{ action_label }}{% endblock %}`. Identity's templates then
  translate their label in the worker, in the recipient's language, instead of shipping a
  pre-translated string through the broker. The default output is unchanged, so the
  notification notice is unaffected.

`ACCOUNT_EMAIL_SUBJECT_PREFIX` stops affecting any sent mail. It is left in settings, and
an ISSUES line records that it is now dead.

## Frontend

There is no product UI change: no route, component or API call. The dashboard repo changes
only in `e2e/`:

- `e2e/support/inbox.ts`: `waitForMail` also returns the HTML part (mailpit's `HTML`
  field).
- `e2e/inbox.spec.ts`:
  - the registration flow's expected subject becomes "Confirm your kaleem email address";
  - one new flow, "an Arabic reader gets the verification email in Arabic, right to left".

## Module boundaries

- **identity** owns the copy, the templates, the locale rule and the queueing. It calls
  `kaleem.platform.tasks.send_templated_email`, an existing identity → platform edge with
  no new contract.
- **platform** gains only the task base and the layout block. It still imports no
  business module.
- No notifications import. These are account mails: `D-ntf-template-ownership` keeps
  their copy in the owning module, and they are mandatory, so there is no preference and
  no `List-Unsubscribe`. No events.

## Out of scope

- The brand raster in the header (`inf-brand-email-header`).
- Moving identity sends to `transaction.on_commit` (the ISSUES item). The dispatch point
  stays where it is today, because changing it would rewrite ~130 existing mail
  assertions.
- Removing `send_email_message` and changing the CI worker probe (a later release).
- A language picker for a child on the family screens.
- The SMTP credentials, SES, and SPF/DKIM (the final setup step).
- Notification kinds and `notify()` producers.

## Test plan

Every render test runs in **en and ar**.

- **Per email (4 templates × 2 languages):**
  - the subject is as in the table;
  - `lang`/`dir` are right, and the Arabic copy appears in both parts;
  - the link is absolute and on its own line in the text part, the credential sits after
    `#`, and there is no `?key=` and no `/accounts/`;
  - the body holds neither the recipient's address nor their full name.
- **Security alert:** each of the six actions renders its own sentence and the right link
  (none for `account_deleted`). An unknown action raises and queues nothing.
- **Locale rule:**
  - a user's own `ar` wins;
  - a child with `""` and an Arabic parent gets `ar`;
  - two parents: the lowest id wins;
  - an adult with `""` gets `en`;
  - an account deletion alert uses the pre-erasure language.
- **Flows** (existing API tests, re-pointed): register, resend, add address, a child with
  and without a password, `set_child_email`, the admin teacher action, reset (a verified
  address mails, an unknown one is silent), and every alert trigger. Each yields one
  message with the expected subject.
- **allauth closed:** `adapter.send_mail` for `account_already_exists`, `unknown_account`,
  `email_changed`, `password_reset_key` and `login_code` sends nothing and logs ERROR with
  the prefix and no address.
- **Celery repr:** with eager mode off and `app.send_task` captured,
  `send_templated_email.delay(to="someone@example.com", context={"action_url": "…#token=…"})`
  passes an `argsrepr` and a `kwargsrepr` that contain no `@` and no `token`.
- **Layout block:** the notification notice still renders its label, and an override
  replaces it.
- **Regression mutation checks:**
  1. Remove the task base's `kwargsrepr`, and the repr test goes red.
  2. Drop the parent fallback, and the child-locale test goes red.
  3. Make `queue_email` pass `language="en"` instead of the locale's language, and the
     Arabic flow tests go red.
  4. Let `send_mail` fall through to `super()`, and the allauth test goes red.
- **Catalogs:** `tests/test_translation_catalogs.py` stays green, with no untranslated
  and no fuzzy entries.
- **Gates:** `ruff`, `mypy .`, `lint-imports` (no new edge), and the coverage floor
  unchanged.

**e2e** (`dashboard/e2e/inbox.spec.ts`, time budget ≤15 s): with `kaleem-locale=ar` set
before the page loads, the flow registers through `/register`, finding the fields by
`name`, because the labels are Arabic. It then waits in mailpit for the Arabic subject
and asserts:

- the HTML part has `<html lang="ar" dir="rtl">`;
- the text part has the `/verify-email` link;
- following the link verifies the account, and the account signs in.

The three existing inbox flows stay green with the one subject change.

**`hg-mail-client-render`: what can and cannot be verified here.**

- **Can be verified** by the tests above and mailpit:
  - MIME structure and part order;
  - `lang`/`dir` and the Arabic text;
  - escaping, and that there are no remote resources;
  - absolute fragment links;
  - that no address or name appears in the body;
  - that a real worker sends through real SMTP to mailpit.
- **Cannot be verified** without the owner's devices and the final setup:
  - how Gmail (web and Android), Outlook and the Android mail app lay out the RTL table
    and size the button;
  - whether a client's link handling keeps the `#uid=…&token=…` fragment intact when the
    link is tapped;
  - dark-mode inversion and the Arabic font fallback;
  - spam placement and deliverability.
- The owner's session takes place after the setup step. It also closes the **Phase A
  real-inbox residual (ADR-0024)**: register, child activation and reset are clicked
  through from a real inbox on staging, in both languages.

## Open questions

None open. The owner approved this spec on 2026-11-22 (dec-spec-approval: new user-facing
behaviour, and children's data is read), taking both recommendations:

1. **A child with no language of their own gets mail in their parent's language**, with
   the lowest parent id if there are two. Everyone else gets their own language, else
   English. The alternative, English until the child chooses, was declined.
2. **The verification subject changes** to "Confirm your kaleem email address", which
   matches the other three and drops the `[Kaleem] ` prefix.

The Arabic copy stays a draft until `hg-arabic-review`, which holds spec closure but not
the merge.
