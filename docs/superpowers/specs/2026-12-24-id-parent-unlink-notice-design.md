---
name: id-parent-unlink-notice
phase: v1 (wave 5, sec stream)
modules: [identity]
status: shipped
created: 2026-12-24
closed: 2026-12-24
---

## Goal

When an adult student removes the link to a parent, that parent gets one short email: a family
link was removed, and a subscription is not changed by it. It does not name the student.

**Decided by the owner on 2026-12-24.** This replaces the line "Mailing the parent when a student
removes the link" under "Out of scope" in `2026-12-24-id-parent-sign-in-scope-design.md`.

Code read: backend `origin/main` c83cadc, dashboard 37af6bb, meta ddf7659.

## User flow

1. An adult student opens **Remove link** on `/family`. The dialog gains one sentence:
   "We'll email {{name}} that the link was removed."
2. They confirm. The link goes, as today (`DELETE identity/me/parents/<parent_user_id>/`, 204).
3. After the change commits, the parent's email is queued.

| Case | Email |
| --- | --- |
| An adult student removes the link | one, to that parent only |
| A second linked parent, whose link stays | none |
| Refused (under 18, no birthdate) or no such link, including a second click or tab | none |
| The change rolls back | none |
| The parent's account is deactivated (`is_active=False`) | none |
| The parent's account was erased | none: erasure already deleted the link, so the removal is a 404 |
| The student or the parent erases their account | none. Erasure deletes links in `personal_data.py`, not through this service |
| Staff delete a link in the Django admin | none, for the same reason |
| The email cannot be queued | the removal stands and still answers 204; the failure is logged |
| Email delivery is not configured (today, until the setup step) | none; the worker logs an ERROR naming the template only |

The student is not told whether the email was sent: that would disclose the state of the parent's
account.

## The email

| Part | English | Arabic (draft until `hg-arabic-review`) |
| --- | --- | --- |
| Subject | A family link was removed from your kaleem account | أُزيل ربط عائلي من حسابك في كَلِيم |
| Body 1 | A family link on your kaleem account was removed. | تمت إزالة ربط عائلي من حسابك في كَلِيم. |
| Body 2 | If you have a subscription, this does not change it. | إذا كان لديك اشتراك، فإن ذلك لا يغيّره. |
| Button | Open the Family page | فتح صفحة العائلة |

- **Body 2** holds for a parent with or without a subscription. It is true: the removal deletes
  the link row and nothing else, which `tests/test_parent_link_removal_effects.py` pins. It says
  nothing about cover, refunds or charges.
- **To:** the parent's stored primary address. **Language:** the parent's own, else English
  (`emails.mail_locale`).
- **Link:** `{FRONTEND_URL}/family`, behind sign-in. No credential, no id.

Dialog sentence in Arabic (draft): "سنرسل إلى {{name}} رسالة بريد إلكتروني تفيد بإزالة الربط."

## Why account mail and not a `notify()` kind

- ADR-0059 forbids it: identity is not a notifications producer, its import contract enforces that,
  and "Identity emails go through platform's layout, not this module". An in-app notice would need
  an ADR amendment and a new import edge for one message.
- It is about the parent's own account, as identity's other mail is, so it is mandatory, with no
  preference and no unsubscribe link.
- So there is **no bell item**. The Family page already shows the result.

It is its own template, not a security alert action: nothing about the parent's sign-in changed, and
that template's subject says "Security alert".

## Personal data (ADR-0023)

- **What:** the parent's address, as the `to` of the queued message, and the fact that a family link
  on their account was removed. No name, address, id or reason in the subject, body or link.
- **Why:** so the parent learns that the link ended.
- **How long:** nothing is stored. The message is in the queue until it is sent.
- **Who sees it:** the parent. Log lines hold the template and the language only.

A parent with one linked child will know who it was, and the Family page shows them the same.

## Data model delta

None. No migration.

## API delta

None. The endpoint, its answers and its errors are unchanged.

## Frontend

`/family`, students: one sentence in `RemoveParentDialog`, inside the existing `removeLinkBody` key
(en and ar). No new key, state, route or call.

## Module boundaries

Identity only, using `platform.tasks.send_templated_email`, which it already calls. No new import
edge, event, setting, throttle scope or beat entry. No ADR.

**Blue-green.** The task exists in the previous release; the template does not. An old worker that
picks up this message during the few minutes of a deploy fails to render it, and that one email is
lost. The removal is unaffected. Accepted, as for every new identity template.

**No flood.** One link gives at most one email, and a new link needs a new code from the parent.

## Out of scope

- An in-app notice (above).
- Telling a parent when staff or an erasure ends a link.
- Telling the parent that a family plan may now cover nobody.
- Any change to who may remove a link or to what removal does.

## Test plan

- **Backend**, new file `test_parent_unlink_notice.py`: every row of the case table; the recipient;
  the parent's language, not the student's; both parts in en and ar; nobody named.
- **Dashboard:** the dialog states the new sentence in en; the catalogue parity tests cover ar.
- **e2e (D3): no new flow.** The email is proved against the outbox, and `e2e/inbox.spec.ts` already
  proves the same queue, worker and SMTP path. The two `parent-link.spec.ts` flows stay green
  unchanged. **Not covered:** this email in a real inbox, how a mail client lays it out
  (`hg-mail-client-render`), and the reading of the Arabic.

## Open questions

None.
