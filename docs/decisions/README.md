# Product & business decisions

This is the home for **product and business** decisions made about kaleem —
pricing, scope, policy, partnerships, target users, go-to-market, and similar
calls that get made in conversation and would otherwise vanish.

It is deliberately separate from `docs/adr/`, which is for **architecture /
technical** decisions only.

## How to use it

- One file per decision: `docs/decisions/YYYY-MM-DD-<slug>.md`.
- Run `/new-decision <slug>` to create one from the template, or copy
  `docs/templates/decision.md` by hand.
- Keep it short — context, the decision, why, and who decided. A few sentences each.
- Supersede rather than rewrite: if a decision changes, add a new file and mark
  the old one superseded with a link.

## A note on committing

Decision *content* here is often governance / financial-adjacent. These files are
**written but not auto-committed** — the author decides when (and whether) to
commit each one. The log structure itself is committed; the individual decision
files are up to you.

## Index

<!-- newest first: - [YYYY-MM-DD title](file.md) — one-line hook -->
- [2026-12-16 Legal drafts: index and questions for counsel](2026-12-16-legal-drafts-index.md)
  — the nine GDPR and legal drafts, the placeholder table, the tag key and seventeen questions
  for counsel; drafts, not approved.
- [2026-12-16 Terms of use (draft)](2026-12-16-terms-draft.md) — subscriptions, the 24-hour
  cancellation rule, teacher no-shows, accounts and minors; consumer-law points left to counsel.
- [2026-12-16 Processors and DPAs (draft)](2026-12-16-processors-draft.md) — Stripe, AWS (email,
  storage), Cloudflare, the EU host and backup provider, and the services the draft does not count as processors.
- [2026-12-16 Data protection impact assessment (draft)](2026-12-16-dpia-draft.md) — the WP248
  screening, the assessment of the core product and of chat and the leaderboard, each risk with its control.
- [2026-12-16 Cookie and device-storage notice (draft)](2026-12-16-cookie-notice-draft.md) — every
  cookie and browser store, and the app's saved schedule.
- [2026-12-16 Preview notice for families (draft)](2026-12-16-preview-notice-draft.md) — one page
  for the staging preview (lessons, chat and the leaderboard), with the parent's agreement.
- [2026-12-16 Privacy notice (draft)](2026-12-16-privacy-notice-draft.md) — with messages and the
  leaderboard, a children's section and a teacher-applicants section.
- [2026-12-16 Retention schedule (draft)](2026-12-16-retention-schedule-draft.md) — how long each
  data set, chats and leaderboard records included, is kept and what enforces it.
- [2026-12-16 Record of processing activities (draft)](2026-12-16-ropa-draft.md) — GDPR Art. 30,
  one row per activity, covering every personal-data model.
- [2026-10-17 v1 kickoff decisions](2026-10-17-v1-kickoff-decisions.md) — the owner's 45
  before-start answers for the v1 programme: 37 took the recommended default, 8 did not.
- [2026-10-17 The full v1 supersedes the product spec's out-of-scope lines](2026-10-17-v1-scope-supersedes-product-spec.md)
  — line-by-line disposition of the product spec's "Out of Scope (v1)" list; group sessions
  stay deferred.
