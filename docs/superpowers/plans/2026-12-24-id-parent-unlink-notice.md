---
spec: docs/superpowers/specs/2026-12-24-id-parent-unlink-notice-design.md
status: draft
---

- Worktrees `backend-id-parent-unlink-notice` and `dashboard-id-parent-unlink-notice`, branch
  `feat/id-parent-unlink-notice`, off `origin/main` (runbook section 1).
- `id-signup-silent` is landing and edits `identity/emails.py`, `services.py`, the Arabic catalogue
  and `docs/architecture/identity.md`. New tests go in a new file; edits to shared files stay small.
- No migration, dependency, setting or floor edit.

## Steps

### Backend (`kaleem/identity`)

1. [ ] **Tests first**, new `tests/test_parent_unlink_notice.py`, on
   `django_capture_on_commit_callbacks(execute=True)` and `mailoutbox` (the pattern in
   `test_parent_change_alerts.py`). Give the student and the parent names and addresses that cannot
   appear in the copy by accident. See them red.
   - Through the endpoint: 204 and exactly one message, to the parent's address; none to the student.
   - The recipient is the primary `EmailAddress`, with `User.email` set to something else to tell
     them apart; and `User.email` when there is no `EmailAddress` row.
   - Two linked parents: only the removed one is mailed.
   - No message: under 18, no birthdate, a stranger, a second removal (one in total), a rollback
     (`transaction.set_rollback(True)`), and a parent with `is_active=False` (the link still goes).
   - No message to a parent when the student's account is erased, or when the link row is deleted
     directly (what the admin does). Erasing the parent first makes the removal a 404 with no message.
   - Nothing is queued before the commit: with callbacks captured and not executed, `mailoutbox` is
     empty.
   - `send_templated_email.delay` raising: the endpoint still answers 204 and the link is gone.
   - `EMAIL_DELIVERY_CONFIGURED = False`: 204, empty outbox.
   - Language, en and ar: `lang`/`dir`, subject, both sentences and the button label in the text and
     HTML parts; no Latin words left in the Arabic parts apart from the links and the support address.
     The parent's language wins over the student's; a parent with none gets English.
   - Both parts: `{FRONTEND_URL}/family` alone on its line in the text and as the button's `href`, and
     no other URL; neither person's name, address or id anywhere, the subject included.
   - What is queued is JSON-safe, and its context holds only `action_url`.
2. [ ] **`emails.py`:** `send_family_link_removed(*, to: str, locale: RecipientLocale)`, calling
   `queue_email` with template `family_link_removed` and `action_url` `{FRONTEND_URL}/family`. Add the
   kind to the module docstring.
3. [ ] **Templates** `templates/identity/email/family_link_removed.{subject.txt,txt,html}`, in the
   shape of `set_password.*`: the two sentences and the button from the spec, `context "email"`.
4. [ ] **`services.remove_parent_link`:** add `select_related("parent__user")` (the lock is already
   `of=("self",)`). After the refusals, delete the link; when the parent `is_active`, read
   `_current_primary_email` and `emails.mail_locale` and send with
   `transaction.on_commit(..., robust=True)`, as `delete_account` does. Update the docstring.
5. [ ] **Arabic** `msgstr`s for the four strings in `locale/ar/LC_MESSAGES/django.po`, from the spec,
   appended by hand (no `makemessages` rewrite). Commit no `.mo`.
6. [ ] Full `_tools/backend-gate.sh`.

### Dashboard

7. [ ] **Test first:** in `LinkedParentsCard.test.tsx`, "says what follows before removing", add
   `/we'll email Pat Parent that the link was removed/i` to the consequences. See it red.
8. [ ] `removeLinkBody` in `src/locales/{en,ar}/family.json`: insert the sentence after "Their
   subscription does not change."
9. [ ] Full `_tools/dashboard-gate.sh`.

### Close-out (meta)

10. [ ] `docs/architecture/identity.md`: the kind in "Account mail"; "An adult student ends a link"
    says who is told and when nobody is. If `id-signup-silent` has landed, count the kinds from the
    merged file.
11. [ ] Text for the conductor: in the D3 row `identity`, who manages a child's sign-in, "the two
    student mails" becomes "the two student mails and the parent's link-removed mail"; a journal line;
    the four Arabic mail strings and the dialog sentence for `hg-arabic-review`.
12. [ ] Merge `origin/main` in every repo, rerun both full gates,
    `_tools/gitleaks-range.sh "${WT}" origin/main..HEAD` in each worktree, then
    `_tools/semgrep-unit.sh id-parent-unlink-notice` on the committed branches.
13. [ ] Mark the spec shipped and this plan done.

## Migrations

None. `makemigrations --check` in the gate confirms it.

## Risks

- **Conflicts with `id-signup-silent`** at the end of the `.po` file, in the `emails.py` docstring and
  in "Account mail". Keep both sides. After the merge, check that the catalogue has no duplicate
  `msgid`: `compilemessages` fails on one.
- **An address or name reaching a log.** `queue_email` already uses the address-free task. Add no log
  line.
- **The dialog promises an email that is not sent** to a deactivated parent, or before mail is
  configured. Accepted: the student must not learn the first, and the second ends at the setup step,
  before launch.
- **Rollback:** revert backend and dashboard in either order. Nothing is stored.

## Verification

- Mutation checks, each seen red and then restored: drop the `is_active` test; send directly instead
  of `on_commit`; drop `robust=True`; send to `User.email`; use the student's locale; send before the
  adult check; put the student's name in the context and the template; remove the dialog sentence.
- Each step has its own tests; both full gates cover the whole. CI runs the e2e suite, including the
  two `parent-link.spec.ts` flows, and is the authority.
- Staging (D9, dec-d9-substitute): the dialog as an adult pool student, in both themes, in Arabic and
  at 320px; confirm, reload, and the link is gone. The email itself waits for the mail credentials.
