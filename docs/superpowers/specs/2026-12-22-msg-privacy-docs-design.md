---
name: msg-privacy-docs
phase: v1 (wave 2, legal stream)
modules: [docs/decisions]
status: approved
created: 2026-12-22
closed: null
---

## Goal

Chat, chat attachments, group chats, moderation and the leaderboard shipped with their privacy
text owed (`ISSUES.md`, *Blocks launch*). The legal drafts of `lb-gdpr-governance-docs` leave a
marker, `[owed: msg-privacy-docs]`, wherever that text belongs. This unit writes it: a DPIA
addendum, the privacy-notice sections, and the matching rows in the other drafts. It extends
those files and creates no new one.

The programme meant this unit to gate the chat and leaderboard merges. The owner deferred legal
work, so both merged first. What it still comes before is real users.

Decisions followed, all answered: `dec-msg-visibility`, `dec-msg-moderation`,
`dec-msg-attachments`, `dec-msg-retention`, `dec-eng-leaderboard`, `dec-safeguarding-under-18`,
`dec-group-sessions-scope` (reversed for group chats only, ADR-0072), `dec-retention-new-domains`,
`dec-legal-texts`, `rch-d-minors`, `rch-d-security-disclosure`.

## Rules inherited from the drafts

From `2026-12-16-legal-drafts-index.md`, unchanged: the draft banner on every file; one token per
unknown, defined in the index; a source tag on every factual sentence, table row and list item;
a sentence with no source is cut; every lawful basis is "proposed"; English only. This unit **decides no legal question**.
A new one goes to the index as a question for counsel.

## Deliverables

All edits are in `docs/decisions/` and stay **uncommitted** (`hg-owner-commit`).

| File (`2026-12-16-…`) | Change |
| --- | --- |
| `dpia-draft.md` | new **Part 3: chat and the leaderboard** (described below); the screening rows it changes (criteria 1, 3, 4, 7); risk 4 and section 4 point to Part 3 |
| `privacy-notice-draft.md` | section 3: rows for messages, files in messages, reports, the leaderboard; section 4: who sees each; sections 7, 8 and 10: how long, rights, children. The "owed" line goes |
| `ropa-draft.md` | rows 11 and 13 completed: proposed basis, recipients, security |
| `retention-schedule-draft.md` | the chat row gains its exact clock and hold; new rows for files in messages and for leaderboard stints |
| `preview-notice-draft.md` | messages, files and the leaderboard added to what is kept and who sees it |
| `processors-draft.md` | the chat notifier joins the self-hosted services that are not processors |
| `terms-draft.md` | section 8, the report and suspension line: sourced, marker removed |
| `legal-drafts-index.md` | the new questions, the "Gaps" and file-list lines, the commit read if it moved |
| `README.md` (same folder) | the hooks of the lines whose content changed |

`cookie-notice-draft.md` does not change: chat and the leaderboard store nothing in the browser.

## What the text must say, grounded in the code

Read at `backend` 9c729bf and `dashboard` 2f909d3, the commits the index already names.

**Who can chat** (`messaging/policy.py`, `services.py`)

- A teacher with a student they teach, or with that student's parent. A teacher can also make a
  group of 1 to 20 students they teach. Under-18 and adult students cannot be put in one group.
- Posting needs a teaching link that is still active. After it ends, members can only read.
- A student under 18 with no linked parent cannot post.
- "Under 18" follows the birthdate on the account, and **an account with no birthdate counts as
  under 18**. An account a parent creates has none today.

**Who reads**

- The members.
- A linked parent of a student under 18, read-only. The thread says so to both sides. For an
  account with a birthdate, this ends on the 18th birthday, history included.
- In a group, a linked parent of any current under-18 member reads the **whole** group, other
  families' children included.
- Staff, only while the chat has an open report. Every such read is logged (ADR-0069). No chat
  table is in the admin site.

**Files** (`content/policy.py`, `content/services.py`)

- One photo or PDF per message, in direct chats only. A student under 18 can send a PDF, never a
  photo.
- Photos are re-encoded without metadata. Files are private and open through a five-minute
  signed address.

**Unsend, reports, suspension**

- The author can unsend within 10 minutes. The text is hidden at once and cleared after 30 days,
  or later if the chat has an open report. The file is deleted at once.
- Anyone who can read a chat can report it, a child or a reading parent included. A report about
  a message keeps a copy of its text.
- The reporter sees only open or closed. The reported person is not told, and a report about them
  is not in their export. A suspended person sees that they are suspended and until when.
- Moderation answers reports. Messages are not scanned (`dec-msg-moderation`).

**How long chat data is kept**

- A chat goes 12 months after the latest of its last message, its creation and the end of the
  teaching link, with its messages and files. An open report, or one closed in the last 12
  months, holds it.
- Reports go 12 months after they are closed; suspensions 12 months after they end.
- Erasing an account blanks the person's messages and removes their files. A copy of a message
  inside someone else's report stays until that report goes. Erasure is refused while a report
  about the person is open.

**New-message notices** carry no text and no name, in the app or by email (`notices.py`).

**Real-time signal** (ADR-0050; `msg-realtime`, landing). A self-hosted relay tells a member's
open browser that a chat has something new. It carries a chat id and member ids and stores
nothing. The drafts say **built but not switched on**. The privacy notice does not mention it to
readers; a bracketed note there tells counsel why.

**Leaderboard** (`engagement/leaderboard.py`, `personal_data.py`)

- Opt-in. Members see each other's generated alias, rank and this month's points from lessons
  held, and nothing else about a person. Points are a fixed amount per lesson, so they show how
  many lessons a member had that month.
- Only active members see a board. Fewer than 5 counted members shows no rows; at most 10 rows
  are listed, plus the reader's own rank.
- A student under 18 needs their own request **and** a linked parent's approval. Approval lapses
  if that parent's link ends. Whether approval is needed is fixed when the student asks, so it
  does not change at 18.
- A student can leave at any time and the alias is released. A parent can decline, or remove the
  child.
- Ended stints are kept for the account's lifetime, as the record of consent, and deleted on
  erasure.

## The DPIA addendum (Part 3)

Same form as Part 2: what is processed and why; necessity and proportion; risks with controls and
what remains; and its own blank sign-off rows. Risk numbers continue from 20. The risks it must
weigh:

1. An adult uses chat to contact a child outside what lessons need, or to move them elsewhere.
2. A photo that shows a child is sent, kept or passed on.
3. A parent reads other families' children in a group.
4. A child's own privacy, when a parent reads their chat.
5. Staff read more than a report needs.
6. Text or files outlive their purpose: unsent text, report copies, held chats.
7. A mistaken or hostile report, and a reported person who is not told.
8. Free text reveals belief, health or family matters.
9. An alias is traced back to a child.
10. Ranking puts pressure on a child, or shows how many lessons a family takes.
11. A parent's approval for the leaderboard is missing, lapsed or outgrown.
12. The real-time signal, once it is switched on.

Likelihood and severity are proposed, for counsel to adjust.

## New questions for counsel

Added to the index after question 11:

12. **A parent reading a child's chat.** What is the basis, and does the child's own privacy limit
    it by age? Access has no automatic end for an account with no birthdate: is one needed?
    (Extends question 9.)
13. **Groups.** A parent of one member under 18 reads every member's messages. Is that
    proportionate, and what must the other families be told?
14. **The reported person.** They are not told of a report, it is left out of their export, and
    the refusal to erase gives no reason in the product. Is each allowed, and for how long?
    (Extends question 5.)
15. **Harm to a child.** When a report shows possible harm, is there a duty to tell an authority,
    and does the evidence need keeping longer than 12 months?
16. **Online-safety rules.** Do any apply to chat and photo sharing that includes children, in the
    countries served?
17. **Leaderboard consent.** Is consent the right basis, is a parent's approval in the product
    enough proof, must the student agree again at 18, and may ended stints be kept as that proof
    for the account's lifetime?

Free text that reveals belief or health is added to question 2, which already asks about Art. 9.

## Disclosure

The meta repository is public. The drafts state controls and decided product rules, and nothing
beyond what `ISSUES.md` or a merged spec already says about a gap. They name no host, address or
credential. If drafting finds an unfixed weakness, it goes to
`_ops/private/msg-privacy-docs.md` (mode 600) and is reported to the conductor.

## ADR-0023's four points

This unit collects, stores and sends nothing. What, why, how long and who sees it for chat and
the leaderboard are what the text above records.

## Data model, API, frontend, module boundaries

None: no code, migration, endpoint, route or import contract.

## Out of scope

- Publishing, the Arabic text and taking the tags out (`rch-mkt-legal-pages`), and the final
  reconciliation (`lb-privacy-notice-final`).
- Any change to a product rule. If counsel's answer needs one, it is a new owner decision and a
  new unit.
- The rest of the drafts. An error found there goes in the hand-back.
- The marketing home page's sentence about parents reading messages (already in `ISSUES.md`).
- `ISSUES.md`: its three entries stay open until counsel answers. The hand-back proposes new
  wording for the conductor's docs batch, true only once the owner commits.

## Test plan

A docs unit has no test suite. Each check is run red on a planted defect, then green:

1. **No marker left:** no `[owed: msg-privacy-docs]` in `docs/decisions/`. Red today in four files
   (DPIA, notice, RoPA, terms).
2. **Numbers match the code:** each period, limit and count in the new text equals its constant at
   backend `origin/main`.
3. **The inherited checks:** every token defined, no guessed entity detail, banner on every
   draft, every model in the RoPA, every retention row complete, every tag path exists.
4. **Every index question number a draft cites exists.**
5. **Disclosure:** gitleaks over the folder, then a read against `ISSUES.md` and the merged specs.
6. **Git state:** the drafts and `README.md` are modified and uncommitted; only the spec and plan
   are committed by this unit.

**e2e: none.** Nothing here is user-facing; the published pages carry their own.

## Human gates

- **Spec approval: the owner** (`dec-spec-approval`: children's data and legal text).
- `hg-owner-commit`: the owner commits the drafts. That commit is this unit's done state.
- `hg-counsel-review` and `hg-msg-dpia` (DPIA sign-off, after counsel): deferred. They do not
  block the drafting; they do block real users.

## Open questions

None for the build.
