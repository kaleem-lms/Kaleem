---
spec: docs/superpowers/specs/2026-11-22-ntf-identity-emails-relayout-design.md
status: approved
---

Repos: `backend` (all code) and `dashboard` (`e2e/` only), each on
`feat/ntf-identity-emails-relayout` in `kaleem-worktrees/<repo>-ntf-identity-emails-relayout`
(runbook §1). Before step 1, merge the local `feat/ntf-email-foundation` into the backend
branch (`git merge --no-edit feat/ntf-email-foundation`). Before hand-back, merge
`origin/main` (runbook §3). No migration. No new dependency. No floor is edited.

## Steps

TDD throughout: write each test, see it fail, then make it pass. Use focused gate runs
(`_tools/backend-gate.sh <wt> <test path>`).

1. [ ] **platform: address-free task repr.** Test first, in
   `kaleem/platform/tests/test_email_tasks.py`:
   `test_queued_message_repr_names_no_address_or_link`.
   - Set `app.conf.task_always_eager = False` and restore it after.
   - Patch `send_templated_email.app.send_task`.
   - Call `.delay(to="someone@example.com", template="t", context={"action_url": "https://x/#token=abc"}, language="ar", timezone="UTC")`.
   - Assert `argsrepr == "()"`, that `kwargsrepr` contains `'t'` and `'ar'`, and that it
     contains neither `@` nor `token`.

   Then add a `Task` subclass in `kaleem/platform/tasks.py` whose `apply_async` sets both
   reprs, and pass it as `base=` on `send_templated_email`. Mutation check: drop the
   override and the test goes red.
2. [ ] **platform: `action_label` block.** Tests in `test_email_render.py`:
   - the notification notice still shows its label;
   - a template that overrides `{% block action_label %}` shows the override in both parts.

   Edit `platform/email/layout.txt` and `layout.html`.
3. [ ] **identity templates and copy.** Add
   `kaleem/identity/templates/identity/email/{verify_email,set_password,password_reset,security_alert}.{subject.txt,txt,html}`.
   The English copy comes from today's strings in `services.py` and the
   `email_confirmation_message.txt` override. Tests go in a new
   `kaleem/identity/tests/test_email_templates.py`, parametrised over 4 templates × `en`/`ar`
   through `render_email`:
   - the subject;
   - `lang`/`dir`, and the Arabic text in both parts;
   - the link alone on its line;
   - no address and no name;
   - for `security_alert`, six actions and the right link each (none for `account_deleted`).

   Run `makemessages -l ar --no-location --ignore '*/tests/*'` in `kaleem/identity` (inside
   the gate image), and fill in the Arabic drafts. `tests/test_translation_catalogs.py`
   stays green.
4. [ ] **identity `emails.py`: locale rule and queueing.** Tests first, in
   `test_email_templates.py` or a new `test_emails.py`:
   - `mail_locale`: own `ar`; a child `""` with an `ar` parent gives `ar`; two parents, the
     lowest id wins; an adult `""` gives `en`.
   - `queue_email` passes the locale's language and zone to `send_templated_email` and a
     JSON-safe context (`json.dumps` succeeds).

   Then write `mail_locale`, `queue_email` and the four `send_*` helpers. Mutation checks:
   drop the parent fallback (red); hard-code `language="en"` (red).
5. [ ] **Re-point services.** In `_send_set_password_link`, `request_password_reset` and
   `_send_email_security_alert`, call `emails.*`. The alert gets the locale.
   `delete_account` reads `mail_locale(user)` before `personal_data.erase_user`. Tests:
   - a new one, `test_account_deleted_alert_uses_pre_erasure_language`;
   - an Arabic-user variant for reset and for one alert;
   - the unknown-action test still raises, and nothing is queued.

   Update these existing tests:
   - `test_async_email.py` patches `send_templated_email.delay`;
   - subjects and body asserts in `test_password_management.py`,
     `test_email_management.py`, `test_services.py`, `test_admin.py`,
     `test_account_delete.py`, `test_data_export.py` and
     `tests/test_account_deletion_refusal.py` follow the copy, which is unchanged except
     for the verification subject.

   Only assertions on the verification subject and allauth's old greeting text should need
   editing. Any other diff is a copy regression.
6. [ ] **Adapter.** Tests in `test_email_branding.py` and `test_async_email.py`:
   - the signup and resend confirmations arrive with the new subject, the
     `/verify-email#key=` link and no address;
   - `send_confirmation_mail(None, …)` works (the child-with-password path);
   - new `test_allauth_native_mail_is_never_sent`, parametrised over
     `account_already_exists`, `unknown_account`, `email_changed`, `password_reset_key` and
     `login_code`: nothing in `mailoutbox`, one ERROR record with the prefix and no `@`.

   Override `send_confirmation_mail`, make `send_mail` refuse, and delete
   `kaleem/templates/account/email/email_confirmation{,_signup}_message.txt`. Rewrite
   `test_confirmation_subject_is_kaleem_branded` for the new subject, and drop the
   `[Kaleem] ` prefix assertion. Mutation check: `send_mail` calls `super()` (red).
7. [ ] **Full backend gate:** `_tools/backend-gate.sh <wt>`. It runs migrate,
   makemigrations --check, pytest with coverage at the floor, ruff, ruff format,
   lint-imports and mypy.
8. [ ] **dashboard e2e.**
   - `e2e/support/inbox.ts`: `Mail` gains `html`, and `waitForMail` returns
     `message.HTML`.
   - `e2e/inbox.spec.ts`: change the registration subject.
   - Add the flow "an Arabic reader gets the verification email in Arabic, right to left":
     - `addInitScript` sets `kaleem-locale=ar`;
     - fill `/register` through `input[name=…]` and `select[name=account_type]`, then
       submit;
     - `waitForMail` with the Arabic subject literal from the catalog;
     - assert that `mail.html` matches `<html lang="ar" dir="rtl">`;
     - `linkIn(mail, "/verify-email")`, then sign in.

   Run the focused vitest gate (there are no unit changes), plus an optional e2e slot run
   (runbook §2). CI is the authority.
9. [ ] **Docs (meta).**
   - `docs/architecture/identity.md`: the mail section covers worker render, the locale
     rule, and allauth mail being closed.
   - `ISSUES.md`:
     - mark these FIXED: the allauth templates item, "Hello from !", and the foundation's
       `kwargsrepr` line;
     - add these: `send_email_message` and the CI worker probe are to be removed in a later
       release, and `ACCOUNT_EMAIL_SUBJECT_PREFIX` is dead.
   - CLAUDE.md D3 table: an `identity`/emails row for the Arabic inbox flow.

## Risks

- **The foundation's API moves before it lands.** Re-merge `feat/ntf-email-foundation`,
  then `origin/main`, before hand-back. If `send_templated_email`'s signature changes,
  steps 1 and 4 follow it.
- **Same-deploy landing with the foundation** would let an old-colour worker get an
  unknown task. The conductor lands this unit strictly after the foundation's deploy,
  which is in the hand-back `needs:` line.
- **The Arabic subject is a draft.** When `hg-arabic-review` changes it, the e2e literal
  changes in the same PR. The flow names the subject in one constant to keep that a
  one-line edit.
- **The eager-mode repr test proves the message, not the worker.** Celery's worker reads
  exactly these header fields (`celery/app/trace.py`, `worker/request.py` in 5.7). No
  Playwright check sees the worker's log.
- **Existing tests assert old copy.** Step 5 limits the edits to the verification subject
  and the allauth greeting. A wider diff means the copy drifted.
- **allauth adds a mail path later.** `send_mail` refuses by default and logs ERROR, so a
  new path fails loudly and closed.
- **A coverage dip** from deleting templates and code is unlikely. If the floor goes red,
  add tests. Never lower the floor (dec-floor-ownership).

## Verification

- Each step: the focused test is red before and green after, and the mutation checks in
  steps 1, 4 and 6 are reproduced in the hand-back block.
- The whole unit:
  - `backend-gate.sh` full rc=0;
  - `gitleaks-range.sh` CLEAN on both repos;
  - CI green, including `inbox.spec.ts` (four flows) in the meta proof run;
  - a staging deploy, after which a staging request shows "not configured" logged with
    no address. Real delivery waits for the setup step.
- **Owed, owner** (they hold spec closure, not the merge):
  - `hg-arabic-review` of the new Arabic msgids;
  - `hg-mail-client-render` on Gmail, Outlook and Android, in the same session as the
    ADR-0024 Phase A real-inbox click-through, once SMTP credentials exist.
- Hand-back `needs:` this unit lands after `ntf-email-foundation`'s deploy (blue-green).
  There is no env var and no migration.
