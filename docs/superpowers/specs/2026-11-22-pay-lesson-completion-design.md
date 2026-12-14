---
name: pay-lesson-completion
phase: v1 (wave 3, scheduling stream)
modules: [booking (dashboard), scheduling (e2e seed only)]
status: in-progress
created: 2026-11-22
closed: null
---

## Goal

Give a teacher one way to close out a session: a single **close-out control** with two
choices, **Delivered** and **Student absent**. It appears on the session's card once the
session has started, and in a **To close** list that also holds sessions that have already
ended. Home reuses the list now. The report form (`asm-teacher-report-ui`) and the Home
agenda (`ana-teacher-dashboard`) reuse the control later, so neither unit builds its own.

The backend has been complete since `ana-session-outcomes`. At backend `origin/main`
(a23a26a), the API has `POST sessions/<id>/complete/` (Delivered), `POST sessions/<id>/no-show/`
(Student absent) and `GET sessions/to-close/`. Every session payload carries `may_complete`
and `outcome` (`api/views.py` `_session_payload`). The dashboard has no UI for any of it. At
dashboard `origin/main` (37065c5), `useCompleteSession` (`features/booking/queries.ts:175`)
has no caller, and `sessionSchema` has neither field. No "Mark delivered", "Finish lesson" or
other close-out action exists yet. This unit is the only one, by design.

It implements **dec-lesson-outcomes** and the owner's answer on the close-out UI. It uses the
session wording from **dec-cur-terminology**. It changes nothing about pay: closing a session
already writes the earning line on the server (ADR-0066, `booking._close_out` step 6), and the
teacher sees no pay figure here.

## User flow

**Teacher, `/schedule`:**

1. The teacher opens a card for a session that has started and is still `scheduled`. The
   server sets `may_complete` on it. The card shows **Delivered** and **Student absent**
   beside **Join session**.
2. Either button opens one confirmation dialog. The title names the choice. The text says:
   - the session will be closed and cannot be changed afterwards;
   - if its call is still running, the call ends for both people. This is existing server
     behaviour, `_close_out` step 7.
3. On **Confirm**, the dialog posts `complete/` or `no-show/`. The dialog closes, and a
   polite status message is announced. The session card moves into the past disclosure,
   where a chip reads **Delivered** or **Student absent** and there are no controls.
4. If the server refuses with a 409 (already closed, not started yet, or the window has
   passed), the dialog stays open and shows a message saying the session can no longer be
   closed. The lists refetch. For any other failure, the dialog shows the generic "We couldn't
   save that. Try again."
5. **To close** sits above the session list. Each row is a session that has ended but is
   still owed an outcome (`GET sessions/to-close/`), oldest first, with the same control.
   A session drops out of `GET sessions/` when it ends (`services.upcoming_sessions` filters
   on `ends_at >= now`). After that, this list is the only place the teacher can still
   reach it, until 7 days after its start.
   - On `/schedule`, the list shows only rows whose scheduled end has passed. A session that
     is still running is already on its card, and is not shown twice.
   - When nothing is left to close, the list renders nothing.

**Teacher, Home:**

6. The Teaching section's `Panel` (the registry from `ana-foundation`,
   `features/home/sections.ts`) is the same **To close** list. It shows every row, running
   sessions included, because Home has no session cards. When the list is empty, the Panel
   renders nothing.

**Everyone else:** students, parents and strangers never get the control. Neither do future,
completed or cancelled sessions. The control is gated only on the server's `may_complete`,
never on the viewer's role. The To close list is fetched only for a person who holds a
teacher profile, because the endpoint answers 403 to anyone else.

## Data model delta

None.

**Personal data (ADR-0023).** This unit adds no new data. It puts a UI on data the approved
`ana-session-outcomes` spec already defined.

- **What:** whether a student attended a session. Students may be minors.
- **Why:** dec-lesson-outcomes.
- **For how long:** the life of the `Session` row, as that spec says.
- **Who sees it:** in this UI, only the teacher of that session. Students and parents keep
  the existing **Completed** chip (see Out of scope). The offline schedule copy
  (`lib/offline/schedule.ts`, `LESSON_FIELDS`) does not gain `outcome`.

## API delta

No endpoint changes. The dashboard starts reading what the server already sends:

- `sessionSchema` gains two required fields:
  - `may_complete: boolean`
  - `outcome: "held" | "student_absent" | "teacher_absent" | null`
- The backend has sent both since `ana-session-outcomes` deployed, so making them required
  breaks no deployed pairing.

- Refusals are mapped by HTTP status, which carries the error's `error_code` (`conflict` for
  every close-out 409). The server's `detail` text is never parsed.

**Expand/contract.** The change is additive and client-side. The previous bundle ignores
the fields. The backend change is a DEBUG-only e2e seed (see Test plan).

## Frontend

All new copy goes in a new lazy catalogue `closeout` (`locales/{en,ar}/closeout.json`,
registered in `FEATURE_CATALOGUES`). The `/schedule` loader and the Home (`/_authed/`) loader
both await `loadNamespace("closeout")`. Nothing goes into `common.json`. The outcome chip
labels go in `booking.json`, beside the existing `statusCompleted`.

- `features/booking/api.ts`: `markStudentAbsent(id)` and `sessionsToClose()`.
- `features/booking/queries.ts`:
  - `toCloseQueryKey`;
  - `useSessionsToClose({ enabled })`;
  - `useMarkStudentAbsent()`.
  - `useCompleteSession` changes from `onSuccess` to `onSettled`, and invalidates both
    `sessions` and `to-close`, because a refusal is exactly when the cache is stale.
    `useMarkStudentAbsent` does the same.

- `components/CloseOutControl.tsx` (new, exported from `features/booking/index.ts`):
  - It takes `{ session, formattedDate, onClosed? }`, and renders nothing unless
    `session.may_complete`.
  - It has two `Button`s at the default `md` size (h-11, 44px). Each has an accessible name
    with the subject and date, for example "Mark the Quran session on … as delivered".
  - Both open one `AlertDialog`. Its error alert sits inside the dialog content, following
    the pattern in `CancelSessionDialog`.

- `components/ToCloseList.tsx` (new, exported). It takes `{ endedOnly?: boolean }`.
  - It has a heading, a short explanation, and one row per session: subject, student, date
    and time, and the control.
  - States: a skeleton while loading, an error alert, nothing when the list is empty (after
    `endedOnly` filtering), and a polite `role="status"` announcement after a close.
  - "Ended" means scheduled start plus `duration_minutes` is at or before now. That is the
    same instant at which the server drops the session from `GET sessions/`. The rule is
    written once, as `hasScheduledEnd` in `SessionList.tsx`, next to `hasEnded`.
  - With `endedOnly` the list re-renders at the next booked end among the rows it hides
    (a timeout re-armed per row), because neither a refetch of identical data nor anything
    else would: a schedule left open across that instant would otherwise show the card gone
    and the row not yet there.

- `SessionCard.tsx`:
  - The actions area renders `CloseOutControl` for cards that are not past.
  - When `viewerRole === "teacher"`, the past chip shows the outcome: **Delivered**,
    **Student absent** or **Teacher absent**. It falls back to **Completed** when `outcome`
    is null. This is a display choice only; capability stays on `may_complete`.

- `SchedulePage.tsx`: renders `<ToCloseList endedOnly />` above `SessionList` when
  `me.profiles` includes `teacher`.

- `features/home/sections.ts` (from `ana-foundation`): the teacher entry gains `Panel` set
  to a small wrapper rendering `<ToCloseList />`.

- Styles: existing primitives and tokens only, logical properties, RTL-safe. Arabic copy
  goes into the `hg-arabic-review` batch.

- Bundle: the new code sits in the lazy `/schedule` and `/` route chunks
  (`autoCodeSplitting`). The initial-JS change should be about zero, within the owner's
  allowance of +3,000 bytes, and `check-bundle-budget.mjs` stays green unchanged.

## Module boundaries

The dashboard's `booking` feature owns the control and the list. `home` and `SchedulePage`
import them from `@/features/booking`. On the backend, only the scheduling e2e seed and its
accounts change. There are no import-linter changes, no new events and no services changes.

## Out of scope

- Showing the outcome to students and parents. They keep **Completed**. Families seeing
  attendance is a product choice for the owner, and the change would be one line.

- Any pay display (`pay-earnings-dashboard`), the report form and its link from the control
  (`asm-teacher-report-ui`), and the Home agenda and to-close count
  (`ana-teacher-dashboard`, which replaces this Panel).

- A close-out control inside the call room.
- Changing a recorded outcome, and any backend rule.

## Test plan

**Vitest:**

- `CloseOutControl`:
  - It renders nothing when `may_complete` is false, paired with a positive case on the same
    fixture with the flag set to true.
  - Each choice posts the right endpoint after confirming. Dismissing the dialog posts
    nothing.
  - A 409 shows the conflict copy inside the dialog. A 500 shows the generic copy.
  - The accessible names are correct.
- `ToCloseList`:
  - It covers the loading, error and empty states, and oldest-first order.
  - `endedOnly` hides a running session and keeps an ended one.
  - The hook never fetches while disabled (`useSessionsToClose`, in `queries.test`); the
    list itself has no `enabled` prop and is requested only where a teacher profile mounts
    it (`SchedulePage` and the Home panel, below).
  - With `endedOnly`, a row whose booked end passes while the page is open appears at that
    moment, with no refetch and no change in the data. The list sleeps until the next
    booked end among the rows it hides.
- `SchedulePage`:
  - The list is rendered, and requested, only for a teacher profile, including a
    teacher-and-parent.

- `SessionCard`:
  - It shows the control on a started card that has `may_complete` set.
  - There is no control on future, cancelled or past cards, or when `may_complete` is false.
  - It shows outcome chips for the teacher, and **Completed** for a parent on the same row.
- Queries:
  - Both mutations invalidate `sessions` and `to-close` on success and on error.
- Schema:
  - The two new fields are parsed.
  - A missing `may_complete` is rejected.
- The `closeout` catalogue:
  - It has en/ar parity.
  - There is no static import (the existing `i18n-namespaces.test.ts`).
- Mutation checks: revert each guard and confirm the test goes red, then restore it.

**Backend (pytest):**

- A new DEBUG-guarded `seed_e2e_close_out`, appended to `config/e2e_seeds.txt`, with three
  accounts added to `seed_e2e`:
  - `e2e.closeout.teacher`;
  - `e2e.closeout.student`;
  - `e2e.closeout.parent`, linked to the student.
- It creates the four sessions of the dev cycle, repositioned. Times are relative to the
  seed's run:

  | Session | Starts | State |
  | --- | --- | --- |
  | `deliver` | now − 20 min | scheduled |
  | `absent` | now − 10 min | scheduled |
  | `cancelled` | now − 5 min | cancelled by the teacher |
  | `future` | now + 2 days | scheduled |

- `deliver` and `absent` overlap on purpose. The model allows it, and it is the only way both
  outcomes stay readable after a reload: `GET sessions/` drops a session at its end, and no
  read returns ended sessions.

- A test asserts each state, and that a second run converges.

**e2e** (`e2e/close-out.spec.ts`, budget ≤ 40 s, new D3 table row):
1. The teacher closes `deliver` from its `/schedule` card as **Delivered**, and closes
   `absent` from the Home To close list as **Student absent**. After a reload, both show
   their chip in the past disclosure with no buttons.
2. Negative checks, each paired with a positive control on the same locator:
   - The `future` card is visible, but has no close-out control.
   - The started `cancelled` card has no buttons.
   - The student and the parent see the started cards with no control.
3. The flow is retry-safe: on a re-run it accepts its own earlier write.

This adds three accounts and a dev subscription to the e2e database. It touches no other
flow's rows.

## Open questions

None blocks the build. Three readings are stated for the approver:
1. **"Ended cards" are the To close rows.** The backend drops an ended session from
   `GET sessions/` at its end, so no ended session card exists to put the control on.
2. **One confirmation for both choices.** Closing is final, and it can end a live call.
3. **The teacher-only outcome chip** rests on `viewerRole`, as a display choice. A
   teacher-and-parent therefore sees **Completed** on their teaching rows until the owner
   decides whether families see outcomes.
