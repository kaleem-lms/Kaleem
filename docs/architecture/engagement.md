# engagement — architecture

Points for the lessons a student actually had, a level computed from them, a weekly
streak, an opt-in leaderboard and auto-awarded badges on top. The dashboard shows them to the
student and their linked parent ([Progress UI](#progress-ui-eng-dashboard-ui)).

Specs: `docs/superpowers/specs/2026-11-22-eng-points-levels-design.md`,
`docs/superpowers/specs/2026-11-22-eng-streaks-design.md`,
`docs/superpowers/specs/2026-12-16-eng-badges-design.md`,
`docs/superpowers/specs/2026-12-23-eng-streak-upheld-absence-design.md` · ADR-0063 (the event bus) ·
ADR-0048 (export and erase hooks).

## Data model

```mermaid
erDiagram
    User ||--o{ PointsEntry : "earns"
    User ||--o{ StreakLesson : "has"
    LevelDefinition
```

- **PointsEntry** — `student` (FK to the user model, `CASCADE`), `reason`, `source_id` (a
  plain integer), `amount` (`CHECK > 0`), `occurred_at` (the event's), `created_at`.
  **Unique on `(student, reason, source_id)`** (`0006_points_key_per_student`): a student
  earns once for one source, however many times its event arrives. See
  [Course lessons and streak points](#course-lessons-and-streak-points-eng-more-sources) for
  what each reason's `source_id` names.
- **LevelDefinition** — `number` and `min_points`, both unique. Reference data.

**The ledger is append-only.** No code path updates or deletes a line except the erase hook.
A total is always `SUM(amount)` at read time: there is no cached counter, so nothing races
and nothing drifts. `source_id` is not a foreign key because engagement may not import
scheduling and the line must outlive the session row (seeds delete sessions).

**Levels are reference data in a migration.** `0002_seed_levels` seeds ten levels, numbered
and never named, at 0 / 50 / 150 / 300 / 500 / 750 / 1050 / 1400 / 1800 / 2250 points
(5 to 225 delivered lessons at 10 points each). The level is the highest `number` whose
`min_points` is at most the total; level 10 is the top and points keep counting past it.
Changing a threshold is a data migration. There is no staff screen.

- **StreakLesson** — see [Weekly streaks](#weekly-streaks): `student` (FK, `CASCADE`),
  `session_id` (a plain integer, **unique**), `starts_at`, `kind`, `created_at`.

## Public API (`kaleem/engagement/services.py`)

| Call | What it does |
| --- | --- |
| `get_user_state(user_id)` | `PointsState` (a frozen dataclass): `points`, `level`, `next_level`. `level` is `None` only on an empty level table; `next_level` is `None` at the top. |
| `get_streak(user_id, *, now=None)` | `StreakState` (a frozen dataclass): `current_weeks`, `longest_weeks`, `this_week_counted`. `now` defaults to the clock; tests pass it. |

`award_points` and `award_streak_weeks` stay internal (`engagement/points.py`): producers
publish events and engagement's own handlers write the ledger, so no module calls in.

## The subscriber (`kaleem/engagement/handlers.py`)

`EngagementConfig.ready()` calls
`events.subscribe("scheduling.session_completed", "engagement.points_lesson_delivered", fn)`.
The handler reads the payload as a plain mapping, so engagement never imports scheduling.

| Event | Result |
| --- | --- |
| `outcome == "held"` | 10 points (`POINTS_PER_DELIVERED_LESSON`) to the student |
| `outcome == "student_absent"` | nothing |
| any version other than 1 | nothing (the bus contract: ignore versions you do not know) |
| the student's user row is gone | a warning is logged, nothing is recorded, no raise |
| `scheduling.session_cancelled` | the points handler is not subscribed: no cancellation earns anything (the streak handlers are, see below) |

It runs inside the bus's own transaction, so a raise rolls back the ledger line and its
`HandledEvent` pair together and the bus retries; the close-out is unaffected because it had
already committed. A later `teacher_absent` ruling does **not** remove points already paid
(owner, 2026-12-22). A lesson that never happened earns no new ones: when the ruling is handled
first, the handler sees the ruled streak fact (`streaks.is_ruled`) and writes no line.

Lessons delivered before this shipped are credited once, by running
`replay_events --handler engagement.points_lesson_delivered` after the first deploy. The
event log only reaches back 90 days and starts 2026-11-08; the replay is idempotent.

## API

`GET /api/v1/engagement/me/`, session auth, read only:

```json
{ "points": 30,
  "level": { "number": 1, "min_points": 0 },
  "next_level": { "number": 2, "min_points": 50 },
  "streak": { "current_weeks": 4, "longest_weeks": 6, "this_week_counted": true } }
```

`streak` is zeroed (`0`, `0`, `false`) for a student with no lessons yet. A caller with no student profile gets 403 `permission_denied` (message translated, with an
Arabic catalog entry). `me/` names no one else; a parent reads a child through
`students/<id>/` (below). Who may see a student's points:
the student; a linked parent; teachers never. Other students see a
student's month points only on the leaderboard, below, as an alias.

## Weekly streaks

A streak is the number of consecutive weeks in which the student had a delivered lesson.
Weeks run **Saturday to Friday in the student's own time zone** (`User.timezone`, read
through `identity.services.get_recipient_locale`). Spec:
`docs/superpowers/specs/2026-11-22-eng-streaks-design.md`.

**The table holds raw facts, never verdicts.** `StreakLesson` has one row per lesson that
mattered, keyed by `session_id`, with `starts_at` (when the lesson was *scheduled*, which
is what places it in a week; the close-out can be a week later, so `PointsEntry.occurred_at`
cannot be reused) and a `kind`: `held`, `student_absent` or `late_cancellation`, or one of
the two a ruling leaves behind, `teacher_absent` and `held_teacher_absent`. Weeks, runs
and the streak are computed at read time (`engagement/streaks.py`), so a rule change is a
code change with no data migration, a change of zone re-buckets the history, and nothing
can drift.

| Event | Fact | Effect on its week |
| --- | --- | --- |
| `session_completed`, `held` | `held` | counts |
| `session_completed`, `student_absent` | `student_absent` | breaks, unless another lesson that week counts |
| `session_cancelled`, by the family, not `in_time` | `late_cancellation` | breaks, unless another lesson that week counts |
| `session_cancelled` by the teacher, or `in_time` | nothing written | freezes |
| a lesson nobody closes out | no event | freezes |
| `teacher_absence_upheld`, closed as `student_absent` | becomes `teacher_absent` | ignored: freezes unless another lesson that week counts or breaks |
| `teacher_absence_upheld`, closed as `held` | becomes `held_teacher_absent` | still counts, but earns no streak points by itself |
| `teacher_absence_upheld`, nobody had closed it | nothing written | freezes |

A week with no facts (or only `teacher_absent` ones) **freezes**: it neither adds nor breaks, with no limit on how many in a
row (a long holiday keeps the streak). The **current week** counts as soon as it has a
`held` lesson, and a miss in it breaks nothing until the week ends. The week is the Saturday
on or before the lesson's local date: plain `date` arithmetic, never `timedelta` on local
datetimes and never ISO week numbers (53-week years were the old MVP's year-end bug). An
unusable zone name falls back to UTC with a warning.

Three subscriptions, separate from the points handler so each has its own `HandledEvent`
pair: `engagement.streak_lesson_completed`, `engagement.streak_lesson_cancelled` and
`engagement.streak_teacher_absence`. The first two write through
`get_or_create(session_id=...)`, so a second event for a lesson is a no-op. All three read
payloads as mappings (`starts_at` as an ISO string) and never import scheduling.

**A teacher absence upheld by staff** (`eng-streak-upheld-absence`). The handler takes the
per-student lock and records the ruling (`streaks.record_ruling`): it **updates** the
lesson's row, never deletes it, or writes the ruled kind when there is no row yet. The bus
orders nothing, so a close-out handled after the ruling finds the row and changes nothing,
and both orders give the same streak. A second ruling is a no-op. If anything changed, the
handler pays the continuing weeks not yet paid (a ruling can join two runs; the lines are
dated when staff ruled) and evaluates badges, in the same transaction. It takes nothing
back.

Lessons from before this shipped are credited by running `replay_events` once for each
streak handler after the first deploy (the log reaches back 90 days); rulings made before
this shipped are applied by `replay_events --handler engagement.streak_teacher_absence`.
[Badges](#badges-eng-badges) and the [progress UI](#progress-ui-eng-dashboard-ui) read
`get_streak`.

**Deploy.** `0007` changes `choices` only and runs no SQL. Until the old colour stops, and
after a code rollback, the previous release reads both ruled kinds as misses; no row is lost.

## Course lessons and streak points (`eng-more-sources`)

Spec: `docs/superpowers/specs/2026-12-22-eng-more-sources-design.md`.

| Reason | Points | `source_id` | Written by | Counts on the leaderboard |
| --- | --- | --- | --- | --- |
| `lesson_delivered` | 10 | the session id | `engagement.points_lesson_delivered` | yes |
| `course_lesson_completed` | 2 | the curriculum lesson id | `engagement.points_course_lesson_completed` | no |
| `streak_week_continued` | 5 | the week's Saturday, `date.toordinal()` | `engagement.streak_lesson_completed`, `engagement.streak_teacher_absence` | no |

All three count toward the total and the level, and so toward which "My level" board a
member is on. No line is ever taken back.

**Course lessons.** The handler subscribes `curriculum.lesson_completed` (version 1:
`lesson_id`, `student_id`) and reads it as a mapping, so engagement never imports
curriculum. A lesson marked done again after an undo, or after being withdrawn and assigned
again, publishes a second event and the ledger key makes it earn nothing. A lesson the
teacher deletes and creates again has a new id and can earn again. The handler takes the
per-student lock (`streaks.lock_student`, below) before it writes its line, so two of a
student's lessons handled at the same moment cannot each count the course lesson badge
without the other's.

**Streak weeks.** A week that continues a run (a week with a `held` lesson, from the run's
second counting week on) earns 5, so a 10-week run earns 45. A week that counts only through a
`held_teacher_absent` lesson keeps the run going and earns nothing. `streaks.continuing_weeks`
reads the same walk over the facts as the streak itself (`streaks._judge`): there is one
statement of the rule. The close-out and ruling handlers pay, in the fact's own transaction,
**every** continuing week of the student not yet paid, so a late close-out that makes a week
count or joins two runs pays what it made true.
`points.award_streak_weeks` is one `INSERT ... ON CONFLICT DO NOTHING`.

- Before recording a fact, the streak handlers take `pg_advisory_xact_lock` on the student
  (`streaks.lock_student`). Without it two workers handling two lessons at once would each
  miss the other's uncommitted fact and neither would pay the week.
- A week is paid on the facts known then. A miss that arrives after a later week was paid
  does not take it back, even though the other order of arrival would not have paid it. A
  `teacher_absent` ruling removes nothing.
- A `held` lesson ruled before its close-out was handled was never paid, and is not paid
  later. The same ruling after the close-out leaves the points in place.
- Weeks from before this shipped are paid on the student's next delivered lesson.
- A week is the week in the student's zone, so a change of zone can move a lesson near the
  week's edge into the next week, which may then be paid on its own.

**Deploy.** `0006` adds the new unique constraint before it removes the old one. Between the
new colour starting and the migration, a second student finishing one lesson fails in the
handler and the bus retries it. A lesson marked through the old colour publishes no event.
The migration cannot be reversed once two students have earned one source: roll back code
only. There is no backfill for course lessons.

## Personal data

This section covers two hook pairs: `engagement.points` over `engagement.PointsEntry`, and
`engagement.streaks` over `engagement.StreakLesson`. The leaderboard and the badges have their
own, below.

- **Export:** the total, the level number and each line as `{reason, amount, occurred_at}`.
  No ids.
- **Erase:** deletes the person's lines. Idempotent.
- **Streaks export:** the current and longest streak and each row as `{kind, starts_at}`. No
  ids. **Erase:** deletes the person's rows. Idempotent.
- **Retention:** the account's lifetime (`dec-retention-new-domains`). There is no time-based
  purge; the erase hook is the purge.

`engagement.LevelDefinition` is in `NOT_PERSONAL` (a catalogue row linked to no person). The
event log's own hooks erase every event naming the person, so a `replay_events` after an
erasure cannot re-award points to an anonymized user.

## Boundaries

Engagement imports `kaleem.platform` and `kaleem.identity.services` only; no import contract
changed. Its tests may not import scheduling or identity's models either: they publish
through `events.registry.type_named(...).cls` and build users through `identity.services`.
The real close-out-to-points path is wired and tested once, in
`backend/tests/test_engagement_points_wiring.py`, and the close-out-and-cancellation-to-streak
path (with the upheld-report-to-streak path) in
`backend/tests/test_engagement_streak_wiring.py`.

## Leaderboard (`eng-leaderboards`)

Spec: `docs/superpowers/specs/2026-11-22-eng-leaderboards-design.md`. Opt-in, generated
aliases only, the current UTC calendar month only. Code in `kaleem/engagement/leaderboard.py`,
errors in `errors.py`, views under `/api/v1/engagement/`.

```mermaid
erDiagram
    User ||--o{ LeaderboardMembership : "joins (many over time)"
    User ||--o{ LeaderboardMembership : "consents to (parent, SET_NULL)"
```

- **LeaderboardMembership** — one row per stint, never a `OneToOne`. `status` is
  `pending_consent`, `active` or `ended`. Two partial unique constraints, both `WHERE status <>
  'ended'`: one open row per student, and one open row per alias, so an ended row releases its
  alias. `needs_consent` is fixed at join (the student was a minor). `consented_by` is the
  approving parent, `SET_NULL`, null for an adult. Ended rows are kept as the consent record.
- **Alias** — one noun from the closed `ALIAS_NOUNS` (30 nature words) and a number from 100 to
  999, drawn at random and retried on a clash (6 draws, then 503 `leaderboard_alias_unavailable`).
  The server stores the noun's key; the dashboard renders it in the viewer's language.
- **A minor** is a user under 18 by recorded birthdate, or with no birthdate. Identity answers
  that yes or no (`identity.services.get_adult_user_ids`, one query, never returns a birthdate).
  A minor needs their own request AND a linked parent's approval; any one linked parent may
  approve, decline or remove. A minor with no linked parent cannot join (403
  `leaderboard_needs_parent`).
- **Consent lapses with the link.** A minor's row counts only while `consented_by` is still one
  of the child's parents (`get_parents_of_students`, one batch call). Erasing the parent nulls
  `consented_by`; the child leaves every board at once and a linked parent may approve again.
- **A board is computed on read.** Points are not copied: `PointsEntry.amount` of reason
  `lesson_delivered` only, summed over the UTC month, for counted members. Course lessons and
  streak weeks are not on a board (`eng-more-sources`), and the dashboard says the points are
  from sessions. `all` is every counted member; `level` is the members on the
  caller's current level (`points.level_table` and `points.level_for`, the rule `state_for` uses,
  applied to all-time totals in one grouped query). Top 10 plus the caller's own row. Ties share
  a rank and are ordered by alias. Fewer than 5 counted members: no rows (`too_few`), no rank.
- **Only active members read a board** (403 `leaderboard_not_member` otherwise; a pending child
  is not a member). No parent, teacher or staff view. A parent sees only their child's status.
- **No response carries a name, an email or another person's id.** Guarded by the serializers,
  a test that searches every endpoint's body for seeded names, a test that bans such field names,
  and the dashboard's strict zod schemas.

| Endpoint | Who |
| --- | --- |
| `GET/POST/DELETE leaderboard/membership/` | the student |
| `GET leaderboard/?board=all\|level` | an active member |
| `GET children/<student_profile_id>/leaderboard/` | that child's linked parent |
| `POST/DELETE children/<student_profile_id>/leaderboard/consent/` | that child's linked parent |

**Personal data.** Hook pair `engagement.leaderboard` over `engagement.LeaderboardMembership`.
Export, as a student: each stint as `{status, alias, requested_at, consented_at, ended_at,
ended_reason}`; as a parent: the consents given as `{alias, consented_at}`. No ids. Erase:
deletes the person's own rows and nulls `consented_by` where they were the consenting parent.
Retention is the account's lifetime. The privacy-notice and DPIA text is drafted
(`msg-privacy-docs`); counsel's review is owed (`hg-counsel-review`, `hg-msg-dpia`); see
`ISSUES.md`.

**Nothing else changed.** No events published or subscribed, no Celery task, no beat slot, no
import contract. The migration (`0004_leaderboardmembership`) only adds a table, so the old
release never reads it and it is safe in the blue-green window.

## Badges (`eng-badges`)

Spec: `docs/superpowers/specs/2026-12-16-eng-badges-design.md`. Badges are earned once and
kept. Each has a threshold on the student's own record; nothing compares one student with
another and badges never appear on the leaderboard. Code in `kaleem/engagement/badges.py`.

```mermaid
erDiagram
    User ||--o{ BadgeAward : "earns"
```

- **The catalogue is a data file, not a table.** `kaleem/engagement/badge_catalog.json` is
  an array of `{id, criterion, target, name: {en, ar}, description: {en, ar}}`; the array
  order is the display order. It is loaded and validated once at import
  (`badges.load_catalog`): a duplicate or malformed id (`[a-z][a-z0-9_]*`, at most 64), an
  unknown criterion, a target that is not a positive integer, an empty name or description
  and an Arabic string with no Arabic script each raise `ImproperlyConfigured` naming the
  id. A `level` target is checked against the seeded levels in a test
  (`test_level_targets_exist`), because the level table is data and cannot be read at
  import. Changing the catalogue is editing one file and opening a PR. The roadmap's "badges
  defined via Django admin" is superseded by `dec-admin-surface`.
- **Four criteria**, each `value >= target`, all read from engagement's own records:
  `lessons_delivered` and `course_lessons_completed` (counts of `PointsEntry` rows with reason
  `lesson_delivered` and `course_lesson_completed`, read in one grouped query),
  `longest_streak_weeks` (`get_streak(...).longest_weeks`, the best run, so a broken streak
  never takes a badge back) and `level` (the level number; 0 on an empty level table, so no
  level badge is awarded). Fourteen badges ship: `first_lesson` and `lessons_5/10/25/50/100`,
  `streak_2/4/8/12`, `level_3`, `level_10`, `course_lesson_1` and `course_lessons_10`.
- **The streak rule the descriptions state** (`streaks.compute`): a week with a delivered
  lesson counts; a finished week where every lesson was missed ends the run; a week with no
  lesson fact (a holiday, a teacher cancellation) is skipped.
- **BadgeAward** — `student` (FK, `CASCADE`), `badge_id` (char 64, a catalogue key checked in
  Python), `awarded_at`, `created_at`. **Unique on `(student, badge_id)`**, which also serves
  reads by student. `awarded_at` is when kaleem awarded the badge: the close-out's processing
  time, or the backfill's run time for older lessons.
- **Ids are never renamed.** A renamed id is a removed badge plus a new one. A badge removed
  from the file keeps its awards in the table (they are the student's data and the export
  lists them) but reads leave them out. Raising a target keeps existing awards. Nothing in
  the code deletes an award except erasure.
- **Evaluation** is `badges.evaluate(student_id, *, now)`, internal like `award_points`. It
  reads the four criteria, then makes one `bulk_create(..., ignore_conflicts=True)` for the
  badges reached and not held, so two workers racing for one student cannot duplicate an
  award or raise. It is called at the end of `on_session_completed` and
  `on_course_lesson_completed` (after the ledger line), of `on_session_completed_streak`
  (after a `held` fact and the streak points, and only when the student exists) and of
  `on_teacher_absence_upheld` (after a ruling that changed something), in the handler's own
  transaction. The bus orders nothing, but each handler
  commits on its own, so whichever runs second sees both writes. A miss and a cancellation
  evaluate nothing. A raise from evaluation is not caught: it rolls back that handler's
  write and its `HandledEvent` pair and the bus retries. No new subscription, task or beat
  slot, and no notification.
- **Backfill:** `manage.py award_badges` evaluates every student with a points line or a
  streak fact, each in its own transaction, and prints `evaluated N students, awarded M
  badges`. Run it once after the first deploy, and again when the catalogue gains a badge. A
  second run awards nothing. It reads only the ledger and the streak facts, which erasure
  deletes, so it cannot rebuild an erased person's awards.

| Public call (`services.py`) | What it does |
| --- | --- |
| `get_badges(user_id, *, now=None)` | `list[BadgeState]` (a frozen dataclass): `id`, `name`, `description` (the active language), `earned_at` (None if not earned), `current` (capped at `target`; an earned badge reads full) and `target`. Every catalogue badge, in file order. |

`GET /api/v1/engagement/badges/` (session auth, read only) returns `{"badges": [{id, name,
description, earned_at, progress: {current, target}}]}`. `name` and `description` are Arabic
when the request's language is Arabic. A caller with no student profile gets 403
`permission_denied` (the new msgid "view badges without a student profile" has an Arabic
draft). It names no one else; a parent reads a child's badges through
`students/<id>/badges/`.

**Personal data.** Hook pair `engagement.badges` over `engagement.BadgeAward`. Export: each
row as `{badge, awarded_at}`, including an id the catalogue no longer lists, no row ids.
Erase: deletes the person's rows, idempotent. Retention is the account's lifetime. The
student sees their badges, and so does a linked parent; teachers, other
students and staff screens never do.

**Deploy.** The migration (`0005_badgeaward`) only adds a table, so the old release never
reads it and it is safe in the blue-green window. During the window the old colour's
workers handle events without evaluating; the post-deploy `award_badges` run, or the next
delivered lesson, catches up.

**Owed.** `hg-arabic-review` for every Arabic name and description in the catalogue and the
new 403 msgid (drafts, deferred to the final pass).

## Progress UI (`eng-dashboard-ui`)

Spec: `docs/superpowers/specs/2026-12-17-eng-dashboard-ui-design.md`. No model, migration,
event, task or import-contract change: two read endpoints and dashboard screens.

| Endpoint | Body | Who |
| --- | --- | --- |
| `GET students/<student_id>/` | as `me/` | the student, or a parent linked to them |
| `GET students/<student_id>/badges/` | as `badges/` | the same |

`<student_id>` is a user id. One guard (`_readable_student` in `api/views.py`) answers both:
the caller is that user or `identity.services.is_parent_of` holds, and the id holds a student
profile. Every other case, an id with no account included, is one 404 `not_found` body, so
the route never confirms who exists. The numbers are the student's own (their ledger, their
time zone for streak weeks); badge names follow the request's language. No name, email or
other id is in either body.

In the dashboard (`src/features/engagement/`, strict zod schemas):

- **Home, student:** the "Your progress" block, last in the Learning section, with its own
  query, skeleton and "Try again", so its failure leaves the sessions on screen.
- **`/achievements`:** streak and level, then every badge in catalogue order, earned (with the
  date) or with "N of M" progress. In the nav for students. One generic icon per criterion,
  decorative; no religious imagery or calligraphy, and nothing that ranks students.
- **Home, parent:** each child card carries "Level N · N-week streak" and a link to
  `/achievements?student=<id>`, loading and failing per child. There is no parent nav entry.

**Personal data.** Nothing new is stored; export and erase are unchanged.

**Fixtures.** `seed_e2e_badge_lesson` (scheduling) leaves one started lesson to close;
`seed_e2e_badges` (engagement) writes nine delivered lessons on source ids from 9,100,000.
