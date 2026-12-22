---
name: eng-dashboard-ui
phase: v1 (wave 7, engagement stream)
modules: [engagement]
status: approved
created: 2026-12-17
closed: null
---

## Goal

Show students the progress engagement already records, and show it to their linked
parents. Three surfaces, all reading data that exists today:

1. **A progress card on Home** in the student's Learning section, the slot
   `ana-student-dashboard` reserved after Last report: this week's streak, the longest
   streak, the level and the points toward the next one, and a link to the achievements
   page.
2. **An achievements page** at `/achievements`: the same numbers, then every badge in
   the catalogue, earned or not, with progress toward the ones still to earn.
3. **A parent view.** Each child's card on the parent's Home gains a progress line (level
   and streak) and a link to that child's achievements page.

The backend gains one read pair for the parent view. Points, streaks and badges are
otherwise unchanged. This unit closes the roadmap's Phase D exit criterion in a browser:
the 10th delivered lesson shows the `lessons_10` badge after a reload.

Code read for this spec: backend `origin/main` 39f916d, dashboard `origin/main` 706100f,
meta `origin/master` b5d5f92. Decisions cited: `dec-eng-audience-points` (students only),
`dec-retention-new-domains`, `dec-spec-approval`, `dec-d9-substitute`. Who may see a
student's points, streak and badges was decided in the approved specs
`2026-11-22-eng-points-levels` (Q5), `2026-11-22-eng-streaks` (Q6) and
`2026-12-16-eng-badges` (the student and a linked parent; teachers, other students and
staff never). This spec implements that and decides nothing new about it.

## User flow

**Student, Home.** The Learning section ends with a "Your progress" block (`h3`):

- the streak: "N-week streak", or "Your streak starts with your next lesson" at 0; "This
  week counts" when `this_week_counted`; "Longest: N weeks" when it is larger than the
  current one;
- the level: "Level N", the points, and a `progressbar` (the `Meter` primitive) from this
  level's threshold to the next. At the highest level the bar is replaced by "Highest
  level". With no level table (`level: null`) only the points show;
- "See your achievements", a link to `/achievements`.

The block has its own query and its own loading skeleton (`aria-busy`) and error ("Try
again" refetches it alone), so an engagement failure never hides the sessions above it.

**Student, `/achievements`.** The nav gains "Achievements" for students (after
Leaderboard). The page shows the same streak and level summary, then the badges as a list
(`ul`) in the catalogue's file order, which is the order the owner approved:

- earned: the name, the description, and "Earned on <date>" (`<time>`, the viewer's
  locale);
- not earned: the name, the description, and a `progressbar` labelled "N of M".

Earned and not-earned differ in text, never in colour alone.

**Parent, Home.** Each child's card (`ChildCard`) gains a "Progress" line: "Level N ·
N-week streak", and "See achievements" (with the child's name for a screen reader)
linking to `/achievements?student=<child user id>`. The line loads per child and fails
per child, without hiding the rest of the card.

**Parent, `/achievements?student=<id>`.** The heading is "<child's name>'s achievements"
(the name from `/me`'s linked children, which the `_authed` guard already cached; a plain "Achievements" if it
is not there). The content is the child's, from the parent endpoints below. Streak weeks
are the child's weeks, in the child's zone.

**Errors and edges.**

- `?student=` naming someone who is not the viewer's child, a teacher, or no account: the
  API answers 404 and the page says "These achievements aren't available" with a link
  Home, showing nothing else.
- A viewer with no student profile and no `?student=`: the route redirects to `/`. There
  is no parent nav entry: a parent arrives from a child's card.
- A badge removed from the catalogue never appears (the API leaves it out).
- Loading: skeletons with `aria-busy`. Errors: an alert with "Try again".

**Badge art.** No custom art. Each badge shows one generic lucide icon chosen by its
criterion (lessons, streak, level), decorative (`aria-hidden`). Restating `eng-badges`'
rule for art: no Quran verse, divine name, religious honorific, calligraphy or religious
imagery in any badge's art, name or description, and nothing that ranks one student
against another or mentions a plan, upgrade or extra lessons. The copy on these surfaces
follows the same rule: no "book more" or similar pressure in the streak text.

## Data model delta

None. No migration.

**Personal data (ADR-0023).** Nothing new is stored. The new endpoints read existing
rows:

- *What:* a student's points, level, weekly streak and badges.
- *Why:* to show the student their progress, and their linked parent the same.
- *How long:* unchanged, the account's lifetime (`dec-retention-new-domains`); erasure
  is the existing `engagement.points`, `engagement.streaks` and `engagement.badges` hooks.
- *Who sees it:* the student, and a parent linked to them, as already decided. A teacher,
  another student, an unlinked parent and staff get the same 404 as an id that does not
  exist.

## API delta

Two read endpoints under the existing `engagement/` include, mirroring the student's own
two, so the dashboard parses both with the same schemas:

| Endpoint | Body |
| --- | --- |
| `GET /api/v1/engagement/students/<int:student_id>/` | as `me/`: `points`, `level`, `next_level`, `streak` |
| `GET /api/v1/engagement/students/<int:student_id>/badges/` | as `badges/` |

- **Access:** the caller is the student themself, or `identity_services.is_parent_of(
  caller, student_id)`; and the student holds a student profile. Anything else is 404
  `not_found` with one body, so the route never confirms who exists (the
  `curriculum` `StudentLessonsView` pattern). Anonymous: the platform's usual refusal.
- The numbers are the student's: `services.get_user_state(student_id)`,
  `services.get_streak(student_id)` (the student's own zone) and
  `services.get_badges(student_id)`. Badge names and descriptions follow the request's
  language, as `badges/` does.
- The bodies hold no name, email or other id: only the fields above.
- New msgid only if engagement's catalogue lacks it: the 404 resource name
  (`"Student"`, context `error resource`), with an Arabic draft.

`me/` and `badges/` are unchanged.

## Frontend

All in `dashboard/src/features/engagement/`, plus the touch points named below.

- **Schemas** (`schemas.ts`): `progressSchema` and `badgesSchema`, STRICT like the
  leaderboard's, so an unexpected field fails the parse.
- **API** (`api.ts`): `getProgress(studentId?)` and `getBadges(studentId?)`: no id reads
  `me/` and `badges/`, an id reads `students/<id>/...`. Relative paths (ADR-0029).
- **Queries** (`queries.ts`): `useProgress(studentId?)`, `useBadges(studentId?)`, keyed
  `["engagement", "progress", studentId ?? "me"]` and the same for badges.
- **Components:** `ProgressSummary` (streak and level, used by the Home card, the page
  and, compact, by `ChildCard`), `ProgressCard` (the Home block), `BadgeList`.
- **Route:** `src/routes/_authed/achievements.tsx`, `validateSearch` taking
  `student?: number` as `assessments.tsx` does, a `beforeLoad` redirect to `/` for a
  viewer with no student profile and no `student`, and a loader for the new lazy
  `achievements` namespace. The page is `-pages/AchievementsPage.tsx`.
- **Touch points in shared files:** `features/shell/nav.ts` (one entry, `requires:
  "student"`, icon `Award`); `features/analytics/student/StudentDashboardPanel.tsx` (the
  fourth block); `features/analytics/family/ChildCard.tsx` (the progress line);
  `routes/_authed/index.tsx` (the Home loader adds `achievements` for students and
  parents); `lib/i18n-namespaces.ts` (one line); `routeTree.gen.ts` (generated).
- **i18n:** `locales/{en,ar}/achievements.json`. Numbers and dates through `Intl` in the
  active locale; plurals through i18next's Arabic forms. Arabic is a draft owed to
  `hg-arabic-review`.
- **Styles:** semantic token utilities only; logical properties; works at 320px in both
  directions and both themes.

## Module boundaries

Engagement owns this. The new views call only `kaleem.engagement.services` and
`kaleem.identity.services` (`is_parent_of`, `get_student_profile`), both already allowed.
**No import-contract change, no ADR, no event, no Celery task, no beat slot.**

The e2e fixture needs a lesson the teacher can close, which engagement may not create
(it may not import scheduling). So the fixture is two seeds, each in its own module:
`scheduling/.../seed_e2e_badge_lesson.py` (the lesson) and
`engagement/.../seed_e2e_badges.py` (the nine earlier deliveries), plus three accounts in
identity's `seed_e2e.py`. See the plan.

## Expand/contract and deploy

Additive only: two read endpoints and new dashboard routes. The old dashboard never calls
the new endpoints. Frontends switch after the new backend colour is up, so the new bundle
never meets an API without them. Nothing to run after deploy.

## Out of scope

- Any change to points, streak or badge rules, or the catalogue.
- Badge art beyond one generic icon per criterion; animations or a "new badge" moment;
  notifications on earning a badge.
- A parent nav entry or a child picker on `/achievements`.
- Showing progress to teachers or staff, or on the leaderboard.
- Curriculum-completion badges (`eng-more-sources`).

## Test plan

**Backend** (`kaleem/engagement/tests/test_student_progress_api.py`):

- a linked parent gets the child's two bodies, equal to what the child's own `me/` and
  `badges/` return at the same moment;
- a parent who is also a student, with points of their own, gets the child's numbers,
  not their own;
- the student themself gets 200 on their own id;
- an unlinked parent, a teacher, staff, another student, an id with no student profile
  and an id with no account all get the same 404 body (engagement's tests cannot build a
  teaching assignment, and access never reads one: only the parent link opens it);
- anonymous: refused;
- Arabic badge names under `Accept-Language: ar`;
- the body carries only the declared fields.

**Fixture:** `test_seed_e2e_badges.py` (nine `lesson_delivered` lines, exactly
`first_lesson` and `lessons_5` awarded, `lessons_10` at 9 of 10; a re-run converges; the
DEBUG guard refuses), `test_seed_e2e_badge_lesson.py` (one scheduled lesson that started
20 minutes ago, closable by the teacher; converges; DEBUG guard), and
`backend/tests/test_engagement_badge_fixture_wiring.py`: after both seeds, closing that
lesson as held through `booking.complete_session` awards `lessons_10` (proves the
synthetic ledger ids never collide with a real lesson).

**Dashboard** (vitest): schemas reject an extra field; the API picks `me/` or
`students/<id>/`; `ProgressCard` in loading, error-and-retry, streak 0/1/many, this week
counted, level null, highest level, and the link; `BadgeList` keeps file order, earned
shows a `<time>`, not-earned a labelled `progressbar`; `AchievementsPage` own and parent
modes and the not-available state; `ChildCard`'s line and its per-child failure; the
Learning panel's fourth block; the nav entry for students only; the route's redirect and
`validateSearch`.

**e2e** (`dashboard/e2e/achievements.spec.ts`, serial, about 40 s):

1. **The 10th delivered lesson shows the badge after reload.** The badge student sees
   "Five Lessons" earned (the positive control) and "Ten Lessons" at 9 of 10. The badge
   teacher closes the seeded lesson as Delivered from its `/schedule` card. The student
   reloads until "Ten Lessons" shows earned (bounded at 20 s: the award comes through
   the real Celery worker), reloads once more and still sees it, and Home's progress
   block reads a 1-week streak.
2. **A linked parent sees it; an unlinked one does not.** The badge parent's Home card
   shows the child's progress line, its link opens the child's achievements with "Ten
   Lessons" earned; another seeded parent opening the same URL sees "These achievements
   aren't available" and no badge name.

`/achievements` as the plain `student` joins `e2e/routes/engagement.ts`, so the Arabic,
reflow and axe sweeps cover it in both themes. Each flow is mutation-checked: flow 1 red
on a build that renders every badge as not earned, flow 2 red on a build whose parent
mode reads `me/`; backend: the 404 tests red with the `is_parent_of` check removed, the
parent-also-student test red with the caller's id in place of `student_id`.

**Not covered:** Safari and iOS (no Apple device in this project); the Arabic wording
(`hg-arabic-review`); a parent with several children on one page (unit-tested only).

## Owed (deferred, not blocking)

- `hg-arabic-review`: the `achievements` catalogue and the new msgid.
- D9 (`dec-d9-substitute`): the agent Playwright click-through on staging with the pool
  accounts, both themes, Arabic and 320px.

## Open questions

None that block the build. For the owner's approval, the three choices this spec makes:
the parent reaches a child's achievements from the child's Home card only (no nav entry);
badges are listed in catalogue order, earned or not; badge art is one generic icon per
criterion.
