---
name: eng-badges
phase: v1 (wave 6, engagement stream)
modules: [engagement]
status: approved
created: 2026-12-16
closed: null
---

## Goal

Award students badges automatically for things the app already records: delivered lessons,
weekly streaks and points levels. A badge is earned once and kept. Each badge has a
threshold, and nothing compares one student with another. The catalogue is a single data
file in the backend, so changing it means editing one file. This unit ships the
backend: the award table, the rules, the catalogue, a read endpoint and a one-off backfill
command. The achievements page and the parent view belong to `eng-dashboard-ui`, which
reads this unit's endpoint.

This unit includes the roadmap's Phase D exit criterion: "a student earns a badge after
completing their 10th session" (`lessons_10` below).

**Approval.** The owner approved this spec and the catalogue below on 2026-12-16
(`dec-spec-approval`; `hg-badge-catalog` passed). The spec adds new user-facing product
behaviour and stores data about students, many of whom are children. Two wording fixes
came with the approval: the streak descriptions now state the actual rule (they had said
both "a lesson every week" and "a week with no lesson doesn't break it"), and the
`level_10` description says "the highest level", not "the top level", because "top" is on
the catalogue's own deny list. Rows 13 and 14 ship with `eng-more-sources`. An edit the
owner asks for later changes `badge_catalog.json` and the table here, and nothing else.

Code read for this spec: backend `origin/main` 71a393e, meta `origin/master` 1ab9853.

## The catalogue

Each badge has one rule, `criterion >= target`, read from data engagement already holds:

- `lessons_delivered`: the number of the student's lessons closed out as `held`. This
  counts `PointsEntry` rows with reason `lesson_delivered`, one per lesson. Absences,
  cancellations and lessons nobody closed out do not count.
- `longest_streak_weeks`: `get_streak(...).longest_weeks` (`eng-streaks`). This is the
  student's best weekly run, not the current one, so a broken streak never takes back a
  badge. The rule (`streaks.compute`): a week with a delivered lesson counts; a finished
  week whose lessons were all missed (an absence or a late cancellation) ends the run; a
  week with no lesson fact at all, such as a holiday or a teacher cancellation, is skipped
  and costs nothing. The streak descriptions state exactly that.
- `level`: the student's level number (`get_user_state(...).level`, `eng-points-levels`).

| # | id | Rule | English name | Arabic name (draft) | English description | Arabic description (draft) |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `first_lesson` | lessons_delivered ≥ 1 | First Lesson | الدرس الأول | Attend your first lesson. | حضور الدرس الأول |
| 2 | `lessons_5` | lessons_delivered ≥ 5 | Five Lessons | خمسة دروس | Attend five lessons. | حضور خمسة دروس |
| 3 | `lessons_10` | lessons_delivered ≥ 10 | Ten Lessons | عشرة دروس | Attend ten lessons. | حضور عشرة دروس |
| 4 | `lessons_25` | lessons_delivered ≥ 25 | Twenty-Five Lessons | خمسة وعشرون درسًا | Attend twenty-five lessons. | حضور خمسة وعشرين درسًا |
| 5 | `lessons_50` | lessons_delivered ≥ 50 | Fifty Lessons | خمسون درسًا | Attend fifty lessons. | حضور خمسين درسًا |
| 6 | `lessons_100` | lessons_delivered ≥ 100 | One Hundred Lessons | مئة درس | Attend one hundred lessons. | حضور مئة درس |
| 7 | `streak_2` | longest_streak_weeks ≥ 2 | Two Weeks in a Row | أسبوعان متتاليان | Attend a lesson in two weeks in a row. Weeks with no lessons are skipped; a week where every lesson was missed ends the run. | حضور درس في أسبوعين متتاليين. تُتجاوز الأسابيع التي لا دروس فيها، أما الأسبوع الذي فاتت فيه كل الدروس فتنتهي به السلسلة. |
| 8 | `streak_4` | longest_streak_weeks ≥ 4 | Four Weeks in a Row | أربعة أسابيع متتالية | Attend a lesson in four weeks in a row. Weeks with no lessons are skipped; a week where every lesson was missed ends the run. | حضور درس في أربعة أسابيع متتالية. تُتجاوز الأسابيع التي لا دروس فيها، أما الأسبوع الذي فاتت فيه كل الدروس فتنتهي به السلسلة. |
| 9 | `streak_8` | longest_streak_weeks ≥ 8 | Eight Weeks in a Row | ثمانية أسابيع متتالية | Attend a lesson in eight weeks in a row. Weeks with no lessons are skipped; a week where every lesson was missed ends the run. | حضور درس في ثمانية أسابيع متتالية. تُتجاوز الأسابيع التي لا دروس فيها، أما الأسبوع الذي فاتت فيه كل الدروس فتنتهي به السلسلة. |
| 10 | `streak_12` | longest_streak_weeks ≥ 12 | Twelve Weeks in a Row | اثنا عشر أسبوعًا متتاليًا | Attend a lesson in twelve weeks in a row. Weeks with no lessons are skipped; a week where every lesson was missed ends the run. | حضور درس في اثني عشر أسبوعًا متتاليًا. تُتجاوز الأسابيع التي لا دروس فيها، أما الأسبوع الذي فاتت فيه كل الدروس فتنتهي به السلسلة. |
| 11 | `level_3` | level ≥ 3 | Level Three | المستوى الثالث | Reach level three. | الوصول إلى المستوى الثالث |
| 12 | `level_10` | level ≥ 10 | Level Ten | المستوى العاشر | Reach level ten, the highest level. | الوصول إلى المستوى العاشر، أعلى مستوى |
| 13 | `course_lesson_1` | course_lessons_completed ≥ 1 | First Course Lesson | أول درس من المنهج | Mark your first course lesson as done. | إنجاز أول درس من المنهج |
| 14 | `course_lessons_10` | course_lessons_completed ≥ 10 | Ten Course Lessons | عشرة دروس من المنهج | Mark ten course lessons as done. | إنجاز عشرة دروس من المنهج |

**Rows 13 and 14 do not ship in this unit.** Engagement cannot read curriculum completions
yet. The `curriculum.lesson_completed` event and engagement's record of it are
`eng-more-sources`, which depends on this unit. That unit adds the criterion and these two
entries to the data file. They are in the table so the owner can approve the whole set at
once. This unit's data file therefore holds rows 1 to 12.

How the draft follows the owner's rules:

- **Recorded data only.** The rules use delivered lessons, weekly streaks, points levels
  and (from `eng-more-sources`) course lessons marked done. They read no rating, report,
  subject or teacher.
- **No sacred text.** No name, description or id contains a Quran verse, a divine name or
  a religious honorific (for example "hafiz"). There are no subject badges, because a
  subject badge would invite one. The same rule applies to badge art, which is
  `eng-dashboard-ui`'s. That unit's spec must restate it.
- **No ranking.** Every rule is a threshold on the student's own record. No badge mentions
  "top", "first to" or a position, and badges never appear on the leaderboard.
- **No payment pressure.** No badge mentions a plan, an upgrade, a renewal or extra
  lessons. Streaks count weeks with at least one lesson, so the smallest plan can earn
  every streak badge, and a week off never costs a badge.
- **Nothing is taken away.** An award stays when the streak breaks, when a later ruling
  changes a lesson, and when the catalogue changes (see below).
- **Gender-neutral Arabic.** Names are nouns and descriptions are verbal nouns (حضور,
  الوصول, إنجاز). Nothing is addressed to the reader as masculine or feminine. The English
  descriptions do use "you". All Arabic is a draft and is owed to `hg-arabic-review`,
  which is deferred to the final pass and does not block the build.

Today one delivered lesson is 10 points, so `level_3` is 15 lessons and `level_10` is 225.
Levels were chosen so they do not award on the same lesson as a lessons badge (`level_5`
would coincide with `lessons_50`). Once `eng-more-sources` adds other point sources,
levels diverge from lesson counts.

## User flow

No screen ships here. `eng-dashboard-ui` builds the page.

1. **A teacher closes out a lesson as delivered.** Scheduling publishes
   `scheduling.session_completed` with `outcome: held`. The points handler writes the
   ledger line and the streak handler writes the `held` fact. **After its own write, each
   of these two handlers evaluates the student's badges in the same transaction.** It
   reads the three criteria and inserts an award for each badge that has been reached but
   not yet awarded. Whichever handler runs second sees both writes. The bus gives no
   ordering guarantee, but each handler commits on its own, so this holds in either order.
2. **A missed lesson** (`student_absent`, or a late cancellation by the family) evaluates
   nothing, because a miss cannot earn a badge.
3. **The student reads their badges** with `GET /api/v1/engagement/badges/`. The response
   lists every badge in the catalogue in file order. Each entry has its name and
   description in the request's language, `earned_at` (null if not earned) and progress
   toward its target.
4. **Lessons delivered before this ships** are credited once after the first deploy, by
   running `manage.py award_badges`. This evaluates every student who has a points line or
   a streak fact. The command is idempotent.

Edge cases:

- **Evaluating twice** awards nothing new. The insert is `ON CONFLICT DO NOTHING` against
  the unique `(student, badge_id)`, so two workers racing for one student cannot
  duplicate an award or raise.
- **The student's user row is gone.** The handlers already return before they write, so
  there is no evaluation.
- **A raise during evaluation** rolls back that handler's own write and its `HandledEvent`
  pair, and the bus retries. Evaluation only reads and does an insert that ignores
  conflicts, so a raise means a bug, which should surface and not be swallowed (no bare
  `except`).
- **A badge removed from the file.** Its awards stay in the table (they are the student's
  data, and the export lists them), but reads leave them out. **Raising a target** keeps
  existing awards. **Renaming an id** counts as removing one badge and adding another,
  so ids are never renamed. The architecture doc states this rule.
- **The longest streak can shrink.** A late close-out of a missed lesson can split a run
  after the fact. The award stays.
- **Awarded time.** `awarded_at` is when kaleem awarded the badge: the close-out's
  processing time, or the backfill's run time for older lessons. It is not reconstructed
  from history.

## Data model delta

One additive migration, `engagement/0005_badgeaward` (the conductor confirms the number).
It only adds a table, so the old colour never reads it and it is safe in the blue-green
window.

```
User 1──* BadgeAward
  student     FK User, CASCADE, related_name badge_awards
  badge_id    char(64)   a key in badge_catalog.json, checked in Python
  awarded_at  datetime
  created_at  auto
  UNIQUE (student, badge_id)    -- also serves reads by student
```

- **There is no `Badge` table.** The catalogue is reference data in
  `kaleem/engagement/badge_catalog.json`, loaded and validated once at import. The roadmap
  said badges would be "defined via Django admin". `dec-admin-surface` (Django admin is
  break-glass only) and the owner's one-file rule supersede that. This follows
  `LevelDefinition` and `ALIAS_NOUNS`, which have no staff screen either. A database enum
  would make every catalogue edit a migration.
- Entry shape: `{"id", "criterion", "target", "name": {"en", "ar"}, "description": {"en",
  "ar"}}`. The array order is the display order. The loader refuses a duplicate or
  malformed id (`[a-z][a-z0-9_]*`, at most 64 characters), an unknown criterion, a target
  that is not a positive integer, an empty name or description, an Arabic string with no
  Arabic script, and (when given the seeded level numbers) a `level` target that is not
  a seeded level. The level table is data and cannot be read at import, so the shipped
  file is checked against the real table in a test, not by the import-time loader.

**Personal data (ADR-0023).**

- *What:* which badges a student has and when each was awarded.
- *Why:* to show the student their achievements, and later their linked parent
  (`eng-dashboard-ui`).
- *How long:* the account's lifetime. Rows are erased on deletion
  (`dec-retention-new-domains`: "points/badges/aliases").
- *Who sees it:* the student, through `badges/` and their export. A linked parent will
  see it in `eng-dashboard-ui`. Teachers, other students, staff screens and the
  leaderboard never see it.

New registry entry `engagement.badges` over `engagement.BadgeAward`:

- **Export:** each row as `{badge, awarded_at}`, including ids no longer in the
  catalogue. No row ids.
- **Erase:** deletes the person's rows. Idempotent.

The event log's own hooks already erase events naming the person, so neither a replay nor
`award_badges` can rebuild an erased user's awards from old events. `award_badges` reads
only the ledger and the streak facts, which erasure deletes.

## API delta

`GET /api/v1/engagement/badges/` (session auth, read only, mounted under the existing
`engagement/` include):

```json
{ "badges": [
  { "id": "lessons_10", "name": "Ten Lessons", "description": "Attend ten lessons.",
    "earned_at": "2026-12-20T10:31:02Z", "progress": { "current": 10, "target": 10 } },
  { "id": "streak_4", "name": "Four Weeks in a Row", "description": "…",
    "earned_at": null, "progress": { "current": 2, "target": 4 } } ] }
```

- `name` and `description` are Arabic when `translation.get_language() == "ar"`, and
  English otherwise. This follows `curriculum/api/application_views.py`. The dashboard
  already sends `Accept-Language`.
- `progress.current` is capped at `target`. An earned badge always shows
  `current == target`, even if the criterion later fell.
- A caller with no student profile gets 403 `permission_denied`. This needs one new
  msgid, `"view badges without a student profile"` (context `error action`), with an
  Arabic draft in engagement's `django.po`.
- There is no way to name another user. The parent endpoint belongs to `eng-dashboard-ui`.

New public services in `kaleem.engagement.services`:

- `get_badges(user_id, *, now=None) -> list[BadgeState]`, a frozen dataclass with
  `id, name, description, earned_at, current, target`, using the active language.
  `eng-dashboard-ui` and analytics use this, never the model.

Evaluation stays internal (`engagement/badges.py: evaluate(student_id, *, now)`), as
`award_points` does. `eng-more-sources` calls it from engagement's own handlers.

## Frontend

None in this unit. `eng-dashboard-ui` builds the achievements page, the Home card and the
parent view from `badges/`. It also owns badge art, which follows the no-sacred-text rule
above.

## Module boundaries

Engagement owns badges. Nothing new is imported: `badges.py` reads engagement's own
`points` and `streaks` modules. The views use `identity.services.get_student_profile`,
which they already use. **No import-contract change and no ADR.**

- **No new event subscription.** Evaluation is a call at the end of
  `handlers.on_session_completed` (after the ledger write) and
  `handlers.on_session_completed_streak` (after a `held` fact). The cancellation handler
  is unchanged.
- **No Celery task or beat slot.** An old-colour worker handles events without
  evaluating. The next held lesson, or the post-deploy `award_badges` run, catches up.
- **No notification.** An "you earned a badge" notice would be a separate unit.

## Expand/contract and deploy

- Additive table, additive endpoint (the old dashboard never calls it), additive handler
  step. Nothing is renamed or dropped.
- After the first deploy, under the staging lock, the conductor runs
  `manage.py award_badges` once on staging (and later in production at launch). It prints
  how many students it evaluated and how many awards it made. Re-running it awards
  nothing.

## Out of scope

- Curriculum-completion badges (rows 13 and 14) and any assessment-based rule
  (`eng-more-sources`).
- Any UI, badge art and the parent endpoint (`eng-dashboard-ui`).
- Notifications on earning a badge.
- Staff screens to edit the catalogue. Edits go through the data file and a PR.
- Revoking awards, apart from erasure.
- Badges for teachers or parents (`dec-eng-audience-points`: students only).

## Test plan

Backend only. Every function that needs a clock takes `now`.

- **Catalogue** (`test_badge_catalog.py`): the shipped file loads, and its ids are exactly
  rows 1 to 12 above, in that order. Each loader refusal (duplicate id, bad id, unknown
  criterion, zero or negative or non-integer target, empty name, Latin-only Arabic, a
  level that does not exist) raises when given a crafted file. No name or description in
  either language contains a whole word from a short deny list ("Allah", "الله", "hafiz",
  "حافظ", "top", "best", "upgrade", "plan"). This is a tripwire for later edits, not a
  substitute for the owner's review.
- **Rules** (`test_badges.py`):
  - at 9 delivered lessons, `lessons_10` is not awarded, and at 10 it is (a boundary test
    for each criterion);
  - `student_absent` and late-cancellation facts earn nothing;
  - a streak of 4 that is later broken keeps `streak_4`;
  - evaluating twice makes one row;
  - a pre-existing row does not raise (the conflict path);
  - another student's rows do not count;
  - after the level table is flushed (level `None`), no level badge is awarded and nothing
    raises.
- **Handlers** (`test_handlers.py`): a held close-out through the bus awards
  `first_lesson`, in both handler orders (each handler run alone through
  `deliver(handler=...)`). An absence evaluates nothing. A gone user awards nothing.
- **Wiring** (`backend/tests/test_engagement_badges_wiring.py`): ten real
  `booking.complete_session` close-outs produce `lessons_10` in `get_badges`. Nine do not.
  An absence as the tenth lesson does not. This is the roadmap's exit criterion.
- **API** (`test_badges_api.py`): 200 for a student with the full catalogue in order,
  `earned_at` and capped progress; Arabic names under `Accept-Language: ar`; 403 without a
  student profile; 403 for anonymous users; an id removed from the catalogue does not
  appear; the body holds no other user's data.
- **Personal data** (`test_personal_data_badges.py`): export shape (with a removed id
  present), erase is idempotent, and the every-model-is-covered guard passes.
- **Backfill** (`test_award_badges_command.py`): it awards from existing ledger and streak
  rows; a second run makes 0 awards; students with no rows are not touched.

Each regression test is mutation-checked: drop the evaluate call (handler and wiring
tests go red), `>=` to `>` (boundary red), drop the unique constraint (duplicate test
red), always-English language selection (Arabic API test red).

**e2e:** none here, by design. This unit is API only, and `eng-dashboard-ui` owns the flow
"the 10th delivered lesson shows the badge after a reload". The D3 table gains an
`engagement` badges row ❌ by design, naming the wiring test as the stand-in.

## Owed (deferred, not blocking)

- `hg-badge-catalog`: the owner approves the catalogue table before the unit lands.
- `hg-arabic-review`: every Arabic name and description, and the new 403 msgid.
- Staging: the conductor runs `award_badges` after the first deploy and reads the result
  for the pool students. No user-facing click-through exists until `eng-dashboard-ui`.

## Open questions

None that block the build. The catalogue is the only product question, and the owner
answered it by asking for this draft, subject to approval.
