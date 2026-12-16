---
spec: docs/superpowers/specs/2026-12-16-asm-teacher-report-ui-design.md
status: approved
---

This unit touches the dashboard only. The worktree is
`kaleem-worktrees/dashboard-asm-teacher-report-ui` on `feat/asm-teacher-report-ui`
(runbook §1, `pnpm install --frozen-lockfile`).

Rules for the whole unit:
- Run tests only through `_tools/dashboard-gate.sh`: `<wt> <file>` for the TDD loop, and
  the full gate before hand-back.
- Commit with explicit paths and never push.
- Do not touch any coverage floor or the bundle budget.
- Right before hand-back, merge `origin/main` (never rebase) and rerun the full gate.

There are no migrations and no dependency changes.

## Steps

1. [ ] **Schema and ayah counts.** Write the tests first:
   - `src/features/assessment/quran.test.ts`: 114 entries, a sum of 6,236, and
     `ayahCount(1) === 7`;
   - `src/features/assessment/schemas.test.ts`, one test per rule of spec §Test plan:
     Covered is required after trimming and capped at 2,000; blank optionals are dropped;
     a wholly blank passage is absent and a partly filled one refused; surah 0 and 115 are
     refused; `from > to` is refused; 1:8 is refused; every focus slug is accepted and
     `"x"` refused; and `toPayload` sends whole numbers and `schema_version: 1`.

   Then add `quran.ts` (copied from backend `kaleem/assessment/quran.py`, with its source
   named in a comment) and `reportFormSchema` and `toPayload` in `schemas.ts`. Add the
   `surahRange` and `ayahRange` keys to `REFINE_KEYS` in `src/lib/zod.ts` and to
   `validation.json` in EN and AR, with a case in `src/lib/zod.test.ts`.
2. [ ] **API and queries.** Write the tests first:
   - in `api.test.ts`: `saveReport` PUTs the body to the relative path, and `reportsDue`
     GETs `assessment/reports-due/`;
   - in `queries.test.tsx`: `reportsDueQueryKey` starts with `sessionsQueryKey`;
     `useSaveReport` sets the report cache from the response and invalidates `["sessions"]`
     and `["student-reports"]`; and `useReportsDue` does not retry a 403.

   Then implement both.
3. [ ] **`ReportForm`.** Write `components/ReportForm.test.tsx` first. It covers:
   - write mode, empty, and edit mode, prefilled from `content`;
   - a blank Covered: no `PUT`, the error under the field, `aria-invalid`, and focus on
     the field;
   - the payload drops blank fields and an empty passage;
   - a 400 `{covered: [...]}` lands under Covered, and a 400 on an unmapped field lands in
     the form alert;
   - a 409 shows the server's sentence and refetches the view;
   - a network error keeps the input;
   - success announces "Report saved" and switches to edit mode;
   - Not now uses history back, and links to `/assessments` without history;
   - jest-axe passes in LTR and RTL.

   Then build it from `Field`, `Textarea surface="card"`, `Select` (with a `none`
   sentinel for no focus), `Input inputMode="numeric"` and `Button`. Add the copy to
   `locales/{en,ar}/assessment.json`.
4. [ ] **The detail page picks the form.** In `ReportDetailPage.tsx`, render `ReportForm`
   when `may_write || may_edit`, and `ReportDetail` otherwise. Write
   `-pages/ReportDetailPage.test.tsx` first: the teacher with each flag gets the form; a
   reader, and the teacher with both flags false, get the read view; a 403 or 404 gets the
   unavailable state.
5. [ ] **Reports due on `/assessments`.** Write the tests first:
   - `components/ReportsDueSection.test.tsx`: rows oldest first, as the server sends them;
     each link's accessible name begins with "Write report" and is unique; the empty,
     loading, error and retry states; axe passes;
   - `assessments.index.test.tsx` covers the three role combinations.

   Then build `ReportsDueSection` and mount it in `AssessmentsPage` for a teacher profile,
   above `ReportsSection` when both apply. This replaces the placeholder branch, and
   `ModulePlaceholder` stays only if another branch still uses it.
6. [ ] **Close-out opens the form.** In `CloseOutControl.test.tsx`, write these tests
   first: after Delivered resolves, it navigates to `/assessments/reports/<id>`; Student
   absent, a 409 and a network failure do not navigate; and the Delivered description
   includes `deliveredNext`.

   Then add `useNavigate` in `CloseOutControl` after `onClosed`. Wrap or mock the router in
   `ToCloseList.test.tsx`, `TodayAgenda.test.tsx` and `SessionCard.test.tsx` where they
   now need one (`src/test/render-with-router.tsx`, or the `vi.mock` pattern
   `SessionCard.test.tsx` already uses). Add `deliveredNext` to `closeout.json` in EN and
   AR.
7. [ ] **Home's write link.** In `analytics/teacher/ReportsDue.test.tsx`, first write a
   test that each row has a link to `/assessments/reports/<session_id>` with its unique
   name. Then add the link and the `teacherDashboard` key in EN and AR. Remove the
   "no action yet" comment.
8. [ ] **Mutation checks.** Revert each fix, see the named test go red, then restore it:
   - drop the `covered` min: the blank-Covered schema and form tests go red;
   - drop the ayah-count refine: the 1:8 test goes red;
   - drop the `["sessions"]` invalidation: the `useSaveReport` test goes red;
   - make the navigate unconditional: the Student absent test goes red;
   - make the page render the form on `may_write` alone: the edit-mode page test goes red.

   Record each failure line for the hand-back.
9. [ ] **e2e.** Write `e2e/report-form.spec.ts`: serial, `retries` left at the suite
   default, flows 1 to 4 as in spec §Test plan, as `asmTeacher` on `toClose`.
   - **Finding `toClose`:** get its id from the teacher's own `GET scheduling/sessions/to-close/`
     (the row starting about 3 hours ago). On a retry, get it from `GET assessment/reports-due/`
     instead, or from the newest held lesson of `asmStudent` in the teacher's
     `scheduling/sessions/` read. Never find it by position on a screen.
   - **Flow 2:** count `PUT`s with `page.on("request")`, and expect 0 after the blank
     submit.
   - **Flow 4:** use the existing axe and target-size helpers that `report-views.spec.ts`
     and `touch-targets.spec.ts` already use.

   Also:
   - add `{ path: "/assessments", as: "asmTeacher" }` to `e2e/routes/assessment.ts`, and
     update the `NOT_SWEPT` reason for `/assessments/reports/$sessionId` in
     `e2e/routes/index.ts`;
   - update `close-out.spec.ts` flow 1: after Delivered, expect the URL
     `/assessments/reports/<id>` and the form heading in place of the `/schedule` status,
     then `goto("/schedule")` and keep `expectClosedAfterReload`;
   - harden `report-panels.spec.ts`'s choice of `due` to rows that started more than a day
     ago, so it can never pick `toClose` (see Risks).

   CI is the authority. A local run in an e2e port slot is optional (runbook §2).

   Mutation-check flow 3 by building with `useSaveReport`'s `PUT` replaced by a no-op that
   resolves. The post-reload assertion must go red. Record whether it ran locally or is
   owed to CI.
10. [ ] **Full gate and hand-back.** The full gate runs `dashboard-gate.sh <wt>`: tsc,
    lint, coverage, build and the built-CSS check. The bundle budget must pass without
    being raised. Then run `gitleaks-range.sh`, the floor grep, and the merge of
    `origin/main`.

    Hand back with these needs:
    - the conductor adds the CLAUDE.md D3 row (`assessment`: report form, 4 flows; the
      close-out row notes the form after Delivered);
    - `docs/architecture/assessment.md` gets the Frontend lines;
    - the journal line and `STATE.md`;
    - the staging click-through on the `pool.asm-teacher-report-ui.*` accounts: close the
      `toClose` lesson as Delivered, file a report, reload, see it leave Reports due, in
      both themes and in Arabic at 320px;
    - the owner's final pass still owes `hg-arabic-review` and `hg-phone-pass`.

## Risks

- **Coupling with report-panels' e2e.** That spec files a report on the asm student's
  oldest due lesson. On one of its retries, it could pick `toClose` in the seconds between
  this unit closing the lesson and saving the report. Step 9's one-line filter (rows older
  than a day: `heldUnreported` is 2 days old, `toClose` 3 hours) removes the overlap. If
  review objects to touching that file, the fallback is to run both specs in one worker.
- **Close-out navigation surprises a teacher closing several lessons in a row.** Not now
  returns them to where they were. If staging shows friction, the alternative is a visible
  "Write the report" link in each list's status line in place of navigating. That is a
  change to the spec, not a silent swap.
- **Tests that mount `CloseOutControl` without a router** fail once it calls
  `useNavigate`. Step 6 wraps them. If too many suites need it, accept an optional
  `onDelivered` override, defaulting to navigation, rather than mocking everywhere.
- **The ayah table drifts from the backend's.** Both come from the same Tanzil counts and
  both check a sum of 6,236. The server stays the authority: a mismatch shows as a 400
  under the passage, not as bad data.
- **Strict server parsing.** A number sent as a string, or `null` for an absent key, is a
  400. `toPayload` omits absent keys and converts to integers, and step 1 tests it.
- **Collision with asm-ratings** on `ReportForm` and `assessments.tsx`. That unit adds the
  star control here. It starts after this one lands.

## Verification

- Steps 1 to 7: each focused test file fails first, then goes green under
  `dashboard-gate.sh <wt> <file>`.
- Step 8: every listed mutation goes red, with the line recorded.
- The whole unit: the full dashboard gate is green with floors and the budget unchanged.
  CI's e2e job runs `report-form.spec.ts` (its name appears in the run log), the updated
  `close-out.spec.ts`, and the sweeps with the new route entry. After deploy, the conductor
  runs the staging click-through.

## Build notes (2026-12-16)

All ten steps done on `dashboard` branch `feat/asm-teacher-report-ui`; dashboard only, no
backend or dependency change, `routeTree.gen.ts` unchanged.

Mutation checks (each reverted, the named test red, then restored):

| Reverted | Red |
| --- | --- |
| `covered: text.min(1)` to `text` | `reportFormSchema > requires Covered, after trimming` and 4 more (schema and form) |
| drop the ayah-count refine | `refuses an ayah past the end of the surah: 1:8 against 1:7` |
| drop the `["sessions"]` invalidation | `useSaveReport > refreshes Reports due, Home's list and the student's reports` |
| drop the 409 refetch | `useSaveReport > asks the server again for the view after a 409` |
| navigate unconditionally | `CloseOutControl > opening the report form > does not go anywhere after Student absent` |
| page renders the form on `may_write` alone | `ReportDetailPage > gives a teacher who may edit the form, filled in` |
| form not kept after a 409 | `ReportDetailPage > keeps the form up, read-only, when a save is refused because the window closed` |
| passage sent as strings | `toPayload > sends the passage as whole numbers, not strings` |
| `PUT` replaced by a no-op | `assessmentApi, the teacher's side > saves a report with a PUT` |
| `REFINE_KEYS` without the two new keys | `zod.test > a refine naming a passage key reads it` (en and ar) |
| page and form not keyed by session | `ReportDetailPage > resets the form when the router reuses the page for another session` and `does not carry a writable session's form over to a read-only one` |
| page key only removed (form key kept) | `does not carry a writable session's form over to a read-only one` |
| passage error does not move focus | `ReportForm, saving > refuses a passage outside the surah...` and `refusals from the server > puts a 400 on a passage part under the passage` |

Not mutation-checked: `useReportsDue` has `retry: false` (it has its own "Try again"), so
its 403 test cannot go red from a retry change. The e2e flows (`report-form.spec.ts`, the
updated `close-out.spec.ts`, the `/assessments` sweep entry) are written and type-checked
but were not run locally (no e2e slot for this unit): CI is the authority, and the owed
mutation check of flow 3 was done by inspection, not by a run: its post-reload assertions
(heading, Covered, Homework, Focus and passage values) read the server's `GET`, so a no-op
`PUT` makes them fail. CI only runs the unmutated build, so the conductor should check
that `report-form.spec.ts` appears in its log.

One deviation from the plan: `useReportsDue` does not retry at all, as every other query in
the feature, rather than retrying everything except a 403.
