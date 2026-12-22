---
name: rch-mkt-teachers
phase: v1 (Phase E, stream mkt)
modules: [marketing]
status: approved
created: 2026-12-22
closed: null
---

## Goal

A public **Teachers** page at `/teachers/` and `/ar/teachers/`. It explains how someone becomes a
teacher on kaleem, how a family is matched with one, and what a family can do once lessons begin.
It names nobody: no teacher has agreed to appear, so this unit ships the fallback page the owner
chose. Every sentence states something the product does today.

Decisions cited:

- `rch-d-teachers-page` (owner, 2026-12-22): **opt-in, with a fallback page.** A teacher appears
  only with recorded consent. Until someone agrees, the page describes how teachers are chosen.
- `rch-d-claims-proof`: shipped behaviour only. No invented teacher, name, photo, quote,
  credential or number.
- `dec-spec-approval`: the owner approves this spec, because it is new public copy.
- `dec-indexing`: unchanged. The page is ordinary and indexable.

Human gates: the owner edits and approves the copy below before the unit lands. `hg-arabic-review`
is deferred and owed. `hg-teacher-consent` is not needed by this unit; it gates the first real
entry. No ADR (`needs_adr: none`).

## State at `origin/main` (marketing `ad9644e`, backend `39f916d`, meta `68c18ce`)

- Pages are one thin file per locale around a shared component taking `locale`. `Layout` derives
  the head tags and the language switch from `locale` and `path`.
- `Layout.astro` has one `NAV` array: About, Subjects, Pricing. Tests pin its contents and count
  (`tests/layout.test.ts`), and the header's six links (`e2e/locale.spec.ts`).
- The sitemap finds page files by itself. `tests/endpoints.test.ts` lists the expected URLs.
- `tests/claims.test.ts` refuses digits and unshipped features in the `about` and `subjects` copy.
- Home already says teachers "are approved by our team before they are matched with students" and
  links to the app's `/apply`.
- Nothing public holds teacher data, and no consent field exists anywhere.

## What the copy may claim

A sentence that needs a row not in this table is left out.

| Claim | Grounded in |
| --- | --- |
| A teacher applies with their subjects, a CV and a link to a short introduction video | `curriculum/applications.py` `submit_application` (all three required); dashboard `/apply` |
| Our team reviews an application and decides | `approve_application` / `reject_application`, staff only |
| Approval alone brings no students; staff open a teacher to new students separately | approval creates the account with `is_in_pool=False`; `identity` `set_teacher_in_pool` |
| No route matches a teacher who is not open to new students | `scheduling/matching.py` `is_eligible`, checked by a teacher's accept, a staff assignment and a staff teacher change |
| Matching needs the same subject, shared free hours and the requested teacher gender | `_passes_hard_filters`, with no staff override |
| After a lesson that took place, the student or a parent can rate the teacher | `assessment` `record_rating` (`asm-ratings`) |
| A family can report a missed lesson, and staff review it | `scheduling` absence reports (`sched-teacher-no-show`) |
| A parent can read the messages between the teacher and their child while the child is under 18 | `messaging/policy.py` `is_minor`; the read-only parent view |
| A matched family sees their teacher's name in their account | `list_assignments_for` (`teacher_name`); dashboard `/account` |

**Not claimed, because the product does not do or record it:** interviews, identity or background
checks, verified certificates, qualifications, experience, training, nationality, how many teachers
there are, how long approval or matching takes, a rating shown to families, or choosing a teacher
from a list. Staff can also add a teacher directly, without an application, so no sentence says
that *every* teacher applied.

## User flow

1. A visitor sees **Teachers** in the header, between Subjects and Pricing, on every page.
2. The page has one `h1`, an intro and five sections: how teachers are chosen (an ordered list), how
   you are matched, once lessons begin, why there are no names, and Teach with kaleem. It ends with
   **Create an account**.
3. "Apply to teach" goes to the app's `/apply`; "Create an account" goes to `/register`.
4. The language switch goes to the same page in the other language.

The page is static: no loading, empty or error state.

### Copy (owner edits here or in the catalogues; Arabic is a draft pending `hg-arabic-review`)

| Key (`teachers.*`) | English | Arabic |
| --- | --- | --- |
| `shell.nav.teachers` | Teachers | المعلّمون |
| `title` | Our teachers — kaleem | معلّمونا — kaleem |
| `description` | How teachers are chosen at kaleem, how you are matched with one, and what you can do once lessons begin. | كيف يُختار المعلّمون في kaleem، وكيف نختار لك معلّمًا، وما يمكنك فعله بعد بدء الدروس. |
| `heading` | Our teachers | معلّمونا |
| `intro` | Your teacher is the person you or your child will meet every week. This page explains how teachers join kaleem and how we match you with one. | معلّمك هو من ستلتقي به أنت أو طفلك كل أسبوع. تشرح هذه الصفحة كيف ينضم المعلّمون إلى kaleem وكيف نختار لك واحدًا منهم. |
| `chosen.heading` | How teachers are chosen | كيف يُختار المعلّمون |
| `chosen.steps.apply` | A teacher applies on our site. They choose the subjects they can teach, and send a CV and a link to a short introduction video. | يتقدّم المعلّم بطلب عبر موقعنا، ويحدّد المواد التي يمكنه تدريسها، ويرسل سيرته الذاتية ورابطًا لفيديو تعريفي قصير. |
| `chosen.steps.review` | Our team reviews the application and decides whether to approve it. | يراجع فريقنا الطلب ويقرّر هل يعتمده. |
| `chosen.steps.open` | Approval does not bring students straight away. Our team opens a teacher to new students as a separate step, and only then can they be matched. | لا يعني الاعتماد أن يبدأ المعلّم مع الطلاب فورًا. يفتح له فريقنا باب استقبال طلاب جدد في خطوة منفصلة، وبعدها فقط يمكن أن يُختار لطالب. |
| `match.heading` | How you are matched | كيف نختار لك معلّمًا |
| `match.subject` | We look for a teacher who teaches the subject you chose. | نبحث عن معلّم يدرّس المادة التي اخترتها. |
| `match.hours` | We look for one who is free at times when you are free. | ونبحث عمّن لديه أوقات متاحة توافق أوقاتك. |
| `match.gender` | If you ask for a male or a female teacher, we only match you with a teacher who fits. | إن طلبت معلّمًا أو معلّمة، فلن نختار لك إلا من يوافق طلبك. |
| `after.heading` | Once lessons begin | بعد بدء الدروس |
| `after.rate` | After a lesson has taken place, you can rate your teacher. | بعد انعقاد الدرس يمكنك تقييم معلّمك. |
| `after.missed` | If a teacher misses a lesson, you can report it and our team reviews the report. | إذا غاب المعلّم عن درس، يمكنك الإبلاغ عن ذلك، ويراجع فريقنا البلاغ. |
| `after.messages` | Until a child is an adult, their parents can read the messages between the child and the teacher. | يستطيع وليّ الأمر قراءة الرسائل بين طفله والمعلّم ما دام الطفل قاصرًا. |
| `names.heading` | Why there are no names here | لماذا لا توجد أسماء هنا |
| `names.policy` | We name a teacher on this page only if they have agreed to it. Until then, the page explains how teachers are chosen and names nobody. | لا نذكر اسم معلّم في هذه الصفحة إلا بموافقته. وحتى ذلك الحين تشرح الصفحة كيف يُختار المعلّمون ولا تذكر اسم أحد. |
| `names.own` | Once you are matched, you see the name of your own teacher in your account. | وبعد أن نختار لك معلّمًا، يظهر اسمه في حسابك. |
| `teach.heading` | Teach with kaleem | درّس مع kaleem |
| `teach.body` | If you would like to teach Quran, Tafsir or the Arabic language, send us an application. | إن أردت تدريس القرآن أو التفسير أو اللغة العربية، فأرسل إلينا طلبك. |
| `teach.link` | Apply to teach | قدّم طلبًا للتدريس |
| `cta` | Create an account | أنشئ حسابًا |

## The opt-in: what this unit does and does not build

It ships the rule as public copy and **no entry format, component or data file**. With no consenting
teacher there is nothing to render, so a teacher card would be untested guesswork about which
fields a real teacher agrees to share.

The first teacher who agrees is a small follow-up unit with its own spec. The rules it starts from,
recorded in `docs/architecture/marketing.md`:

- Written consent comes first and names each item shown (name, photo, words, language).
- The consent record is kept by the owner outside every repository. This meta repo is public, and git
  history keeps what a later commit removes, so that unit also decides where the entry itself
  lives so that a withdrawal can be honoured.
- Nothing is copied from the product (profile photo, application, ratings): it was given for
  another purpose.
- Withdrawal means the entry comes off the site at the next deploy.
- A photo needs alt text in both languages, and the "no names" section is rewritten.

## Data model delta / API delta

None. Personal data (ADR-0023): none is collected, stored or shown.

## Frontend

Marketing only; no dashboard change.

- `src/i18n/en.ts`, `ar.ts`: `shell.nav.teachers` and the `teachers` block, as keyed objects.
- `src/components/TeachersPage.astro`, `src/pages/teachers.astro`, `src/pages/ar/teachers.astro`, built
  like `AboutPage`. The `h1` uses the display face in English only, as on Home (Fraunces has no
  Arabic). Links use `appUrl("/apply")` and `appUrl("/register")`.
- `Layout.astro`: one `NAV` line, between Subjects and Pricing.
- No image, no script and no JSON-LD: the page describes no person, and a claim about staff in
  structured data would go beyond the table above.
- WCAG 2.2 AA and RTL as elsewhere: tokens and logical properties only, headings in order,
  links at least 40px tall with a visible focus ring.

## Module boundaries

`marketing` only. Shared files get additive edits: both catalogues, `Layout.astro`, `e2e/routes.ts`.

## Out of scope

Teacher entries and consent storage (above), any product or API change, a teacher directory,
showing ratings publicly, a footer, `.lighthouserc.json`, and edits to
other pages' copy (Home says parents can read their children's messages without the under-18 limit;
the conductor gets an `ISSUES.md` line for it).

## Test plan

Unit (vitest):

- `claims.test.ts` covers the `teachers` block too: no digit, none of the existing banned words, and
  for this block also expert, experience, qualified, certified, verified, vetted, interview, background,
  trained and best, with Arabic equivalents compared after vowel marks are stripped.
- `teachers.test.ts`, per locale: `lang`/`dir`; one `h1`, title and description; every string in the block
  appears; the three steps are one `<ol>` in order; heading order; both app links; the switch target;
  the display face on the English `h1` only; and **no** `<img>`, `<picture>`, `role="img"` in
  `<main>` and no JSON-LD.
- `layout.test.ts`: four nav links in order, `aria-current` on `/teachers/`.
- `endpoints.test.ts`: both URLs in the sitemap.

e2e (Playwright, built site):

- `e2e/routes.ts` gains both routes, so lang/dir, one `h1`, axe with contrast, reflow at 320/360/430,
  the link crawl, the head set and sitemap equality run on them.
- `e2e/teachers.spec.ts`, per locale: the header link reaches the page and is marked current; the two
  app links have the right `href`s; `<main>` holds no image. `e2e/locale.spec.ts` counts seven header links.
- Alt text (the programme's e2e note) has nothing to check while there is no image. The no-image
  assertion goes red when one is added, which is the prompt to add the alt check.
- Budget: about 15 s across both indexing runs.

**Not covered:** whether the copy names a real person (a review check, no test can know), the Arabic
wording, the dark theme (unreachable), Safari and iOS (no Apple device), and the app's own `/apply` and
`/register` (dashboard e2e).

## Open questions

None. The owner's copy edits are the approval step.
