---
spec: docs/superpowers/specs/2026-11-22-ntf-billing-notifications-design.md
status: approved
---

Repos: backend (code) and meta (docs, the pin, the harness dispatch). Backend worktree:
`/home/abdulkhalek/Projects/kaleem-worktrees/backend-ntf-billing-notifications` on
`feat/ntf-billing-notifications`, created from `origin/main` as runbook section 1 says. No
dashboard change.

## Steps

0. [ ] **Base.** Create the backend worktree. Then merge the **local** branch
   `feat/ntf-email-foundation` into it (it is not on `origin/main` yet), and run the focused
   notifications tests green:
   `"${R}/_tools/backend-gate.sh" "${WT}" kaleem/notifications`.

1. [ ] **Kinds (test first).** Write `kaleem/billing/tests/test_notices.py::test_billing_kinds_are_registered_and_mandatory`.
   It checks that the three keys are in `list_kinds()` and `mandatory` is true,
   `get_preferences` reads them as enabled, `set_preference(..., enabled=False)` raises
   `ValidationError(field="enabled")`, and only `billing.subscription_ended` declares
   `access_until: datetime`.
   Then:
   - add `kaleem/billing/notices.py::register_kinds()`, with `pgettext_lazy("billing notice", ...)` titles;
   - call it from `BillingConfig.ready()`;
   - add draft entries to `kaleem/billing/locale/ar`.

2. [ ] **Transition rule (test first).** Write a pure-function test,
   `test_transition_kind[...]`, parametrised over every (previous, new) pair of
   `Subscription.Status`. Exactly the three spec rows map to a kind, and everything else
   maps to `None`. Implement `_kind_for(previous, new)` and `_dedupe_key(subscription)`,
   and test the key format, including `0` for a missing period end.

3. [ ] **Webhook wiring (test first).** Write these tests in `kaleem/billing/tests/test_notices.py`.
   Each goes through `services.handle_webhook` with `FakePaymentProvider` events, the way
   `test_services_webhook.py` does:
   - `test_payment_failed_notifies_payer_once`: `invoice.payment_failed` on an active row
     gives one notification with link `/billing`, the key, and one email delivery. A second
     `invoice.payment_failed`, then a `customer.subscription.updated` carrying `past_due`,
     add nothing.
   - `test_unpaid_notifies_access_paused` and `test_deleted_notifies_subscription_ended`.
     The second asserts `access_until == current_period_end`.
   - `test_no_notice_when_status_unchanged`, `test_no_notice_for_incomplete_to_canceled`,
     `test_no_notice_for_out_of_order_event`, `test_no_notice_when_keep_canceled_drops_status`,
     `test_no_notice_on_integrity_error` and `test_no_ended_notice_when_payer_has_another_live_subscription`.
   - `test_family_plan_notifies_only_the_parent`.
   - `test_next_period_failure_notifies_again`.
   - `test_dispatch_waits_for_commit`, using `django_capture_on_commit_callbacks`: nothing
     is dispatched before the commit.
   - `test_rollback_writes_nothing`: patch a step after the save so it raises, then assert
     no notification row and no dispatch.

   Then capture `previous_status` in `_apply_to_existing` and call
   `notices.notify_transition` after the successful save.

4. [ ] **Reconciler wiring (test first).** Write
   `test_reconcile_correction_notifies` (a lost `deleted` corrected nightly gives one
   `subscription_ended`), `test_reconcile_repeat_is_deduped` and
   `test_reconcile_created_row_does_not_notify`. Then call `notify_transition` inside
   `_reconcile_one`'s `atomic()` block, for existing rows only.

5. [ ] **Containment (test first).** Write `test_notice_error_does_not_block_status`. With
   `notify` patched to raise `InvalidNotificationError`, the row is still `past_due`, an
   ERROR `billing.notice.failed` is logged, and no notification exists. Do the same for
   `UnknownKindError`. Then catch exactly those two types in `notify_transition`. A bare
   `except` is forbidden.

6. [ ] **Email bodies (test first).** Write `test_notice_email_renders[en-UTC|ar-Asia/Riyadh]`
   for each kind. It sends through `kaleem.notifications.email.send_delivery` with locmem.
   The message must:
   - contain the kind's body, not "Open kaleem to see the details.";
   - be in Arabic in both parts, with `dir="rtl"`, for `ar`;
   - show `access_until` in the reader's zone;
   - carry no address, name or amount.

   Then add the templates
   `kaleem/billing/templates/notifications/email/kinds/billing.{payment_failed,access_paused,subscription_ended}.{txt,html}`
   (`{% translate %}`/`{% blocktranslate %}`, inline styles as in `_generic.html`) and the
   Arabic catalog entries. Run `makemessages -l ar` for billing only and review the diff.

7. [ ] **Beat entries, only if the conductor says this unit is the first producer to
   merge.** Write a test in `tests/` asserting that `notifications-purge-expired` and
   `notifications-sweep-pending-email` are in `CELERY_BEAT_SCHEDULE`, at the slots the
   conductor gives. Then add them to `config/settings/base.py`. Otherwise skip this step.

8. [ ] **Harness (test first, cannot run locally).** In
   `tests/stripe_clock/test_renewal_dunning.py`, add `wait_for_notice(user, kind, timeout_s=30)`.
   It polls for the notification and its email delivery reaching `sent`, and fails by
   naming the observed state. Then:
   - the `past_due` test asserts one `billing.payment_failed`, `sent`, and one locmem
     outbox message to the harness address;
   - the `unpaid` test asserts one `billing.payment_failed` (unchanged by the retries) and
     one `billing.access_paused`.

   `tests/` may import `kaleem.notifications.models`: it is outside the import contracts,
   as the harness's billing model imports already are. Run `pytest --collect-only -m stripe_clock`
   in the gate to prove it imports. Never read the Stripe key. The conductor dispatches the
   harness.

9. [ ] **Mutation checks.** For each one, revert the fix, see red, then restore:
   - the status-change guard, against `test_no_notice_when_status_unchanged`;
   - the payer-only recipient (add the linked children), against the family test;
   - the reconciler call, against `test_reconcile_correction_notifies`;
   - the `translation.override` in the body path (use a fixed `en`), against the `ar`
     render test.

   Record each red in the hand-back.

10. [ ] **Full gate, then freshness.** Run `"${R}/_tools/backend-gate.sh" "${WT}"`
    (migrate, `makemigrations --check`, pytest with coverage, ruff, format, lint-imports)
    and `mypy .`, as backend CI does. Then merge `origin/main` into the branch right before
    hand-back and re-run the full gate. Run `"${R}/_tools/gitleaks-range.sh"` over
    `origin/main..feat/ntf-billing-notifications`. Do not touch the coverage floor.

11. [ ] **Docs (meta).**
    - `docs/architecture/billing.md`: billing is a notifications producer, with the
      transition table.
    - `docs/architecture/notifications.md`: billing's three kinds.
    - `docs/runbook/stripe-billing.md`: the "who sends which email" table and the Stripe
      settings to switch off, by name, in test mode now and in live mode at
      `lb-prod-stripe-config`.
    - `ISSUES.md`: replace the "Dunning UX ... deferred" line with what remains (no
      mid-retry reminder, Stripe's emails not bilingual).
    - The D3 harness paragraph in `CLAUDE.md`, if the conductor agrees, gets one clause:
      "the harness also asserts the dunning notices".

## Risks

- **`ntf-email-foundation` is not on `origin/main`.** If its review changes the adapter or
  the template path (`notifications/email/kinds`), steps 6 and 8 follow it. This unit must
  not merge in the same deploy as `ntf-email-foundation` (task deployed a release first).
- **The `stripe-clock` harness is slow and outside the merge path.** Locally there is only
  `--collect-only`. A harness that is red for a Stripe reason (for example a CLI change)
  is escalated, not retried blindly. The conductor may also dispatch a deliberate red, with
  step 3's call reverted, to show that the new assertion can fail.
- **Locmem outbox across the live-server thread.** If the outbox is not visible from the
  test thread, the harness asserts only the `Delivery` status. That is still proof that
  the send ran.
- **Blue-green window:** a webhook served by the old colour saves its status with no
  notice. This gap is accepted and recorded. The banner still shows.
- **3-D Secure path:** unverified until the owner's test-mode check (spec, Open
  question 1).
- **A shared file:** `kaleem/billing/services.py`. Keep the edits to the two call sites,
  with no refactor (D10).

## Verification

- Every step's tests are green, and the mutation checks in step 9 went red with their fix
  reverted.
- The full backend gate and mypy are green after freshness. The CI-measured floor is set by
  the conductor.
- A green `stripe-clock` dispatch of this unit's meta branch, run by the conductor before
  the merge.
- Owner gates:
  - `hg-stripe-customer-emails`: Stripe's emails confirmed off in test mode before the
    merge;
  - `hg-arabic-review`: holds spec closure, not the merge;
  - `hg-mail-client-render`: covered with the foundation's session.
- Staging (dec-d9-substitute): there is no UI change. The check is that the banner still
  renders for `e2e.pastdue@`. Real email delivery waits for the final credentials step.
