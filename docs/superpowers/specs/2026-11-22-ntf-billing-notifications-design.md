---
name: ntf-billing-notifications
phase: v1 (wave 4, notifications stream)
modules: [billing, notifications]
status: approved
created: 2026-11-22
closed: null
---

## Goal

When a renewal payment fails or a subscription ends, kaleem tells the payer in only two
places: the `past_due`/`unpaid` banner (`lb-billing-state-gaps`) and the `/billing` page. No
message reaches the payer outside the app. Under **dec-dunning: "kaleem only"**, kaleem must
be the one sender of these notices, in the payer's language, and Stripe's own failed-payment
customer emails stay off (`hg-stripe-customer-emails`). `ISSUES.md` still lists "Dunning UX
beyond mirroring `past_due` (retry/notice flow) is deferred." This unit closes that line.

billing becomes a producer for `ntf-core`. It registers three mandatory kinds and calls
`notify()` when a subscription's status crosses into a dunning or ended state. Each notice
is an in-app item plus a bilingual email (`ntf-email-foundation`), and each links to
`/billing`, where the existing **Update payment method** button opens the Stripe portal.
The weekly Stripe test-clock harness (`stripe-clock.yml`) is extended to assert the
notices on a real failing renewal.

**Decisions it rests on:** `dec-dunning` (kaleem only), `D-ntf-mandatory-kinds` (payment and
cancellation notices are mandatory), `D-ntf-channels`, `D-ntf-template-ownership` (copy in
code with gettext) and `dec-retention-new-domains` (notification log 90 days). All are
answered. The split of every billing email between kaleem and Stripe is set below for the
owner to approve.

## User flow

The recipient is the **payer**, `Subscription.user`. A child covered by a parent's family
plan gets nothing, because only the payer can fix the payment. The banner follows the same
rule.

| Transition (local row) | Kind | What the payer reads (en; ar for `hg-arabic-review`) |
| --- | --- | --- |
| `active` → `past_due` | `billing.payment_failed` | **"Your payment didn't go through."** We couldn't take your subscription payment. Your lessons continue while we try again over the next couple of weeks. Update your payment method on the Billing page to keep them. |
| `active` or `past_due` → `unpaid` | `billing.access_paused` | **"Your subscription is on hold."** We still couldn't take your payment, so your subscription no longer covers lessons. Update your payment method on the Billing page to restore it. |
| `active`, `past_due` or `unpaid` → `canceled` | `billing.subscription_ended` | **"Your subscription has been cancelled."** Your lessons are covered until {access_until}. After that you can choose a plan again on the Billing page. |

1. The status change arrives as a webhook (`invoice.payment_failed`,
   `customer.subscription.updated` or `customer.subscription.deleted`), or as a correction
   from the nightly reconciler when a webhook was lost.
2. In the same transaction that saves the new status, billing calls `notify()`. On commit,
   the in-app item exists and the email goes to the worker. The email is rendered in the
   payer's language and time zone, with the text part first and `dir="rtl"` for Arabic.
3. The email's button and the in-app item open `/billing`. The page already shows the
   recovery alert and the portal button.

**One notice per transition.** The dedupe key is
`subscription:<id>:<status>:<period end as a Unix timestamp, or 0>`. The following
therefore produce nothing more:

- Stripe's retries. Every retry sends another `invoice.payment_failed`, but the row is
  already `past_due`, so the status does not change.
- The `customer.subscription.updated` that follows the same failure.
- A webhook that Stripe redelivers. `StripeEventLog` drops it before any handler runs.
- A reconciler run that repeats a correction.

A new billing period that fails again has a new period end, so it gets a new notice.

**No notice** in these cases:

- A row created by checkout or by the reconciler, because there is no previous status.
- `incomplete` → `canceled`: the subscription was never paid for.
- A change dropped by the ordering guard (`_is_out_of_order`) or by `keep_canceled`.
- A save that fails on the duplicate-live constraint.
- `subscription_ended` while the payer already holds a different live subscription. The
  old row ending is not news to someone who has already re-subscribed.
- Recovery to `active` and successful renewals. Stripe's receipt covers those (see the
  table below).

`access_until` is the row's `current_period_end`. If that is missing, the value is the time
of the transition: a `canceled` row with no period end is not paid-through
(`_is_paid_through`), so access ended then.

**Failure cases:**

- `UnknownKindError` and `InvalidNotificationError` are programming errors. If `notify()`
  raises one, billing catches only those two types and logs ERROR
  `billing.notice.failed kind=<k> subscription=<id>`. The status change still commits.
  `notify()` runs in its own savepoint, so none of its writes survive the error. A notice
  bug must not block the billing state that entitlement depends on.
- Every send failure (not configured, suppressed, refused, expired) ends in a terminal
  `Delivery` row with an `error_code`. That handling is in `ntf-email-foundation`, and this
  unit adds no path of its own.

### Who sends each billing email (`hg-stripe-customer-emails`)

The rule is one sender per message type, so no customer is told the same thing twice.

| Message | Sender | Stripe's own email |
| --- | --- | --- |
| A renewal payment failed (card declined) | kaleem: `billing.payment_failed` | **Off**. This is `hg-stripe-customer-emails` |
| Retries exhausted, subscription `unpaid` | kaleem: `billing.access_paused` | Off (the same setting) |
| Subscription cancelled or ended | kaleem: `billing.subscription_ended` | Off, if the account sends one |
| A renewal needs the customer to confirm (3-D Secure) | kaleem's `billing.payment_failed`, because the row also goes `past_due` | **Owner question**, see Open questions |
| Payment receipt, refund receipt | Stripe, unchanged. kaleem sends none | On, as configured. These carry Stripe's invoice and receipt numbers |
| Upcoming-renewal and expiring-card reminders | Stripe, if the owner turns them on. kaleem sends none in v1 | Owner's choice. There is no overlap either way |

The owner confirms the "Off" rows in Stripe **test mode before this unit merges**, and again
in live mode at `lb-prod-stripe-config`. The runbook (`docs/runbook/stripe-billing.md`)
records the settings by name.

## Data model delta

None. There is no migration. The notices are `ntf-core` rows: `Notification` plus one email
`Delivery`. billing adds no field and no incident kind.

**Personal data (ADR-0023):**

- **What:** which payer received which billing notice and when. The link is `/billing`, and
  there is at most one datetime parameter (`access_until`). There is no amount, plan name or
  card detail, because `params` cannot hold text. The payer's address, language and zone are
  read when the email is sent and are not stored. Some payers may be students, and some
  students are children.
- **Why:** to tell the payer about a payment problem or the end of their cover, which is
  their way to keep their lessons.
- **How long:** 90 days, through `ntf-core`'s purge. The erase and export hooks are
  `ntf-core`'s.
- **Who sees it:** the payer, in the in-app feed (`ntf-inapp-feed`) and in their inbox, and
  the mail provider as the processor that delivers the message. There is no staff surface.

**Expand/contract.** Nothing here is a schema change. The kinds register in
`BillingConfig.ready()`. The tasks this unit enqueues (`send_email_delivery`) and the sweep
ship with `ntf-email-foundation`, which must have **deployed in an earlier release** before
this unit merges. That is the "task deployed one release before it is enqueued" rule.

During a blue-green window, a webhook served by the old colour saves its status without a
notice, and nothing later re-sends it. The window is minutes long and the banner still
shows. This is an accepted gap, recorded in Risks.

If this is the first producer unit to merge, it adds the two beat entries `ntf-core` and
`ntf-email-foundation` left for the first producer: `notifications-purge-expired` and
`notifications-sweep-pending-email`. The conductor assigns the slot and confirms at
freshness.

## API delta

There is no HTTP change. Internally:

- New `kaleem/billing/notices.py`:
  - `register_kinds()` is called from `BillingConfig.ready()`. It registers the three kinds
    with `mandatory=True` and the default channels (in-app and email). Titles use
    `pgettext_lazy("billing notice", ...)`. Only `subscription_ended` declares a parameter:
    `params={"access_until": datetime}`.
  - `notify_transition(subscription, previous_status)` applies the transition table above
    and calls `kaleem.notifications.services.notify(..., recipient_ids=[subscription.user_id], link="/billing", dedupe_key=..., params=...)`.
- `services.py`:
  - `_apply_to_existing` records the status before the update. After a successful save it
    calls `notify_transition`.
  - `_reconcile_one` does the same for an existing row, inside the `atomic()` block that
    applies the upstream state.
- Templates `kaleem/billing/templates/notifications/email/kinds/billing.<name>.{txt,html}`
  hold each kind's body. These are the override files `ntf-email-foundation` looks up. The
  layout's generic button ("Open kaleem") is unchanged.
- The Arabic catalog entries go in `kaleem/billing/locale/ar`.

## Frontend

None in this unit. The in-app item is shown by `ntf-inapp-feed`. The `/billing` page and
the dunning banner already exist (`lb-billing-state-gaps`). The dashboard is unchanged.

## Module boundaries

billing owns the kinds, the transition rule and the copy. It calls only
`kaleem.notifications.services`, the edge ADR-0059 opened, and the mirror contract keeps it
off `notifications.models`. There is no new import-linter contract, no event and no new
task name. notifications imports no producer.

## Out of scope

- A reminder between `past_due` and `unpaid`, beyond Stripe's own retries.
- A "payment recovered" notice.
- Receipts, invoices, renewal reminders and expiring-card notices. These stay with Stripe.
- A deep link that opens the portal straight from the email. Portal sessions are short-lived
  and created per request, and `notify()` links must be app-relative.
- An email button labelled per kind.
- Notifying a family plan's children.
- Making Stripe's emails bilingual.
- Turning Stripe's emails off. That is an owner step (`hg-stripe-customer-emails`), and
  live mode is `lb-prod-stripe-config`.
- The in-app feed UI (`ntf-inapp-feed`).

## Test plan

Unit tests use pytest with `FakePaymentProvider` and `django_capture_on_commit_callbacks`:

- **Registration:** the three kinds are listed and mandatory. `get_preferences` reports
  them enabled, and `set_preference(..., enabled=False)` is refused.
- **Transitions:** each row of the table produces exactly one notification for the payer,
  with link `/billing`, the documented dedupe key and an email delivery. This is
  parametrised over the webhook events and the reconciler path.
- **No notice:** every case listed under "No notice" above:
  - a status that does not change;
  - `incomplete` → `canceled`;
  - a row created by checkout or by the reconciler;
  - an out-of-order event;
  - an update dropped by `keep_canceled`;
  - a save that fails with `IntegrityError`;
  - an ended row whose payer already holds another live subscription;
  - `past_due` → `active`.
- **Dedupe:** repeated `invoice.payment_failed` events, and `updated` after
  `payment_failed`, give one notice. A later period's failure gives a second one.
- **Recipient:** a family plan notifies only the parent, never the linked child.
- **Rollback:** a webhook transaction that raises after the save writes and dispatches
  nothing.
- **Notice failure is contained:** if `notify` raises `InvalidNotificationError`, the status
  is still saved, an ERROR is logged, and no notification row exists.
- **`access_until`:** it equals `current_period_end`. When the period end is missing, it is
  the transition time (frozen clock).
- **Email body, both locales:** `en`/UTC and `ar`/`Asia/Riyadh`. The kind body is included
  and the generic line is not. The Arabic copy appears in both parts. `access_until`
  renders in the reader's zone. No amount, name or address appears.
- **Mutation checks:**
  - Remove the status-change guard and the "status does not change" test goes red.
  - Remove the payer-only recipient and the family test goes red.
  - Drop the `notify_transition` call from the reconciler and the reconciler test goes red.
- **Catalogs:** `tests/test_translation_catalogs.py` passes with the new billing msgids.

**e2e:** the Stripe test-clock harness (`backend/tests/stripe_clock/test_renewal_dunning.py`).
The D3 table excludes billing from Playwright by design. Nothing a browser can do produces a
failed renewal, and the in-app feed has not shipped. The harness changes:

- **`past_due` test:** exactly one `billing.payment_failed` notification for the harness
  user, its email delivery `sent`, and one message to that address in the locmem outbox.
- **`unpaid` test:** still exactly one `billing.payment_failed` across all of Stripe's
  retries, plus exactly one `billing.access_paused`.

The time budget is under 10 s on top of the existing run, spent on bounded polls. The proof
is a green `stripe-clock` dispatch of this unit's meta branch, run by the conductor.

The harness cannot prove three things:

- that Stripe's own emails are off: that is the owner's dashboard check;
- the mail clients' rendering: that is `hg-mail-client-render`;
- real delivery: credentials come in the final setup step.

## Open questions

Both were answered by the owner when approving this spec (2026-11-22, commit 8043ef0), with
every recommendation. They are kept here with their answers.

1. **3-D Secure renewals: answered.** When a renewal needs the customer to confirm the
   payment, the row goes `past_due`, so kaleem's `billing.payment_failed` is sent. Stripe
   can also send its own "confirm your payment" email, which links to the hosted page where
   the customer authenticates.

   **Answer:** Stripe's "confirm your payment" email is switched off too, so there is one
   sender. The owner checks once in test mode, with Stripe's authentication-required test
   card, that the portal `/billing` opens can complete the confirmation. If the portal
   cannot, Stripe's email stays on for this one case and the payer gets two messages.
2. **Cadence: answered.** One notice when a payment first fails, one when the subscription
   goes on hold, and no reminder in between. A mid-retry reminder would be a fourth kind in
   a later unit.

## Owner answers (2026-11-22)

- **`hg-stripe-customer-emails`: settled.** kaleem sends the payment-failed, on-hold and
  subscription-ended notices (in-app and email) to the payer only, never to a child.
  Stripe's own versions of those notices are switched off. Stripe keeps sending payment
  receipts and refund receipts.
- **When the Stripe switches are flipped.** The Stripe dashboard email switches are flipped
  at the final setup-and-deployment step, not before this unit merges. They are recorded
  on the programme's setup checklist and in the "who sends which email" table of
  `docs/runbook/stripe-billing.md`. The merge does not wait for them. This replaces the
  earlier line "The owner confirms the Off rows in Stripe test mode before this unit
  merges": until the switches are flipped, a payer may receive Stripe's email as well as
  kaleem's, and that is accepted for the pre-launch period.
- **Beat slots** (assigned by the conductor, shared by every notification producer):
  `notifications-purge-expired` daily at 04:53 UTC and `notifications-sweep-pending-email`
  at `crontab(minute="5-59/10")`. This unit adds them only if `origin/main` still lacks
  them at hand-back.
- **Landing order.** This unit depends on `ntf-email-foundation` and lands in a later
  release than it.
