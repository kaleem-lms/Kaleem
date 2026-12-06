---
name: adm-teacher-application
phase: v1 (wave 4, admin stream)
modules: [curriculum, content, platform, dashboard features/teacher-application, dashboard features/admin, dashboard docker/nginx]
status: approved
created: 2026-11-22
approved: 2026-12-06
closed: null
---

## Goal

Product spec Flow 3 and BR-12, kept in v1 by `dec-teacher-application` (option 1). Someone
who wants to teach fills in a public form at `/apply`: a CV and certificates as files, an
introduction video as a **link** (`dec-cur-file-policy`: video is never uploaded), and
answers to questions staff configure. Staff review each application under `/staff` and
approve or reject it. **Approval feeds `adm-teacher-onboarding`:** it calls
`identity.services.staff_create_teacher`, which creates the account out of the matching
pool and queues the set-password link. No teacher is activated without staff.

The form stores personal data from people who have no account, through an
unauthenticated endpoint. This spec therefore also fixes who sees an application, how long
it is kept, how it is exported and erased, and how the form is protected (Q3 to Q6).

## Owner decisions (approved 2026-12-06)

The owner approved this spec with Q1 to Q8 as recommended, **plus one change: a CAPTCHA
on the public `/apply` form.** The build follows the answers below.

| Q | Answer |
| --- | --- |
| Q1 | Home module is **curriculum**. |
| Q2 | Fixed fields plus up to 20 configurable questions. |
| Q3 | Staff only; every read audit-logged through `StaffRead`, with the ADR-0069 `subject_refs` amendment. |
| Q4 | Retention: rejected 6 months after the decision, pending 12 months after submission, withdrawn erased on request, approved for the account's lifetime. |
| Q5 | Staff handle export and erasure by hand for an applicant with no account. |
| Q6 | Anti-abuse as recommended (throttles, 85 MB body cap, upload-safety checks, honeypot) **and a CAPTCHA** (see below). |
| Q7 | A receipt email and a rejection email. |
| Q8 | Approval is refused when the email already has an account. |

### The CAPTCHA (owner change to Q6)

- **Provider: Cloudflare Turnstile.** It sets no third-party cookie and shows no image or
  text puzzle (a non-interactive check, falling back at worst to a checkbox), which keeps
  it clear of WCAG 2.2 SC 3.3.8 (no cognitive test). hCaptcha was the alternative; it
  serves image challenges, which is a worse accessibility floor.
- **Server-side, before any file is stored.** The token is verified against the provider
  (`kaleem/platform/captcha.py`) after the field checks pass and before the first
  `upload_user_file` call. A failed field check does not consume the token. The verify call
  has a short timeout; a refused token is 400 `captcha_failed` on the `captcha` field, a
  missing one 400 `captcha_required`, and a provider that cannot be reached is 503
  `captcha_unavailable` (fail closed: a configured check is never skipped because the
  provider is down). The client reads `captcha.script_url` from the form endpoint, so no
  provider URL is written in the dashboard.
- **Ships "not configured".** Two environment variables, names only here:
  `DJANGO_TURNSTILE_SITE_KEY` and `DJANGO_TURNSTILE_SECRET_KEY` (`hg-vps-env`; a row is
  added to the programme's setup-and-deployment checklist). Without **both**, the form
  works behind the other protections, the form endpoint returns `"captcha": null`, and
  startup logs one WARNING naming the missing variables (`CurriculumConfig`: the form is
  curriculum's, and `PlatformConfig`'s own warning test must stay silent when email is set).
  The dashboard needs **no new variable**: the site key arrives from the form endpoint.
- **Accessible alternative.** Turnstile has no puzzle to solve, and the form states, next to
  the check, that someone who cannot complete it can email their application to the support
  address (also in the form endpoint's `captcha.fallback_email`); staff then add the
  teacher by hand through Teachers (onboarding). If the script cannot load, the form says
  so, offers a reload (which also re-delivers the page's own policy, see below) and the same
  address. The widget has an accessible name, its result is announced politely, and a
  missing token is reported on the check, not left as a silent disabled button.
- **CSP, only on `/apply`.** The dashboard's policy is delivered by nginx per location, so
  `/apply` gets its own `add_header` with the global policy **plus** three additions, all
  for `https://challenges.cloudflare.com`: `script-src` (the provider's `api.js`),
  `frame-src` (the challenge iframe; the global policy has `default-src 'self'` and no
  `frame-src`), and `connect-src` (the provider's own requests; confirm on staging whether
  it can be dropped). Every other route keeps the strict policy. The hook script writes the
  second file (`apply-csp.conf`, named so the `csp*.conf` glob does not match it) from the
  same variables; **no new deploy variable and no `ship.sh` change**. Limit: a client-side
  navigation to `/apply` from another dashboard page keeps that page's stricter policy, so
  the widget is blocked; the form's reload offer (a full document load) fixes that, and
  nothing in the dashboard links to `/apply` today (the marketing link is a full load).
- **Not on the entry chunk.** The widget and its loader live in the lazy `/apply` page's
  chunk; the script tag is added only when the page mounts with a site key.
- **Privacy.** Cloudflare becomes a processor for the applicant's request metadata when the
  check runs; the privacy notice must say so (Legal, below).
- **Testing limits.** CI has no network to the provider and no keys, so e2e runs the
  "not configured" path; the verify call and the widget are proven by backend and vitest
  tests with the provider faked at its boundary (D3 row says so).

## User flow

**Applicant, `/apply` (public; signed-in visitors see it too):**

1. The form loads the active subjects and the active staff questions, in the page's
   language.
2. They give: full name, email, one or more subjects, the video link (`https://` only),
   one CV (PDF), up to three certificates (PDF or image), and an answer to each question.
   A line under the form says how the application is used. It carries no link to the
   privacy notice for now: the dashboard has no marketing URL variable, and a URL is not
   hardcoded (CLAUDE.md "don't" 10). The link and the wording are owed (see Legal,
   `ISSUES.md` "Blocks launch").
   When the CAPTCHA is configured, the security check sits above Submit with the
   fallback line; Submit without a completed check reports it on the check.
3. **Submit** sends everything in one request, with a progress meter.
   - Accepted: the form is replaced by "Thank you. We've received your application and
     will reply by email." A receipt email follows when email is set up.
   - Field errors sit on their fields; a refused file shows the server's message on that
     file (`upload_type_not_allowed`, `upload_too_large`, `upload_unreadable`).
   - A refused or expired check: shown on the check, which resets; a provider outage
     (503 `captcha_unavailable`): "The security check is unavailable right now. Please try
     again in a moment."
   - 429: "Too many attempts. Please try again later."
   - 503 `storage_not_configured`: "We can't accept applications right now." Staging
     shows this until storage credentials are set.
   - Anything else: the shared error state; the form keeps its values.
4. Nothing says whether the email already has an account. Applicants have no status page;
   they hear back by email.

**Staff, `/staff/applications`** (the staff home gains an **Applications** link):

1. **List:** a status `Select` kept in the search params (Pending by default, Approved,
   Rejected); newest first; name, email, subjects, submitted date; at most 200 rows, with a
   "cut short" line past that. Loading, empty, error-with-retry and truncated states.
2. **Detail** (`/staff/applications/$applicationId`): name, email, language, dates,
   subjects; the video link (new tab, never embedded or fetched); each answer under the
   label the applicant saw; each file with name, type, size and **Download**; the status,
   and for a decided one the decision date and any rejection reason.
3. **Approve** (Pending, after a confirmation dialog): the teacher account is created out
   of the pool with the applicant's subjects. The page says "Approved. A set-password link
   was sent." or "Approved. Email isn't set up yet, so no link was sent; send it from
   Teachers.", and links to `/staff/teachers`. An email any account already uses is
   refused on `email` (onboarding's new-accounts-only rule) and the application stays
   Pending.
4. **Reject** (Pending): a dialog takes an optional reason (at most 1,000 characters). The
   applicant is emailed in their language, with the reason if given. The page says whether
   the email went out.
5. **Erase** (Pending or Rejected, after confirmation): the application, answers and files
   are deleted at once. Used when an applicant withdraws or asks for erasure (Q4, Q5).
6. A decision already taken by someone else answers 409 and the page reloads.

**Staff, `/staff/application-questions`:** questions, active first. Add (English label,
Arabic label, short or long answer, required or not), edit labels and the required flag,
retire or restore. At most 20 active. A retired question leaves the form; its past answers
stay readable because each answer keeps the label the applicant saw.

Non-staff never reach these pages: the `/staff` guard (`requireStaff`) sends them to `/`,
and every staff endpoint answers 403 on its own (`IsStaff`, ADR-0057).

## Data model delta

New tables live in **curriculum** (Q1), one migration.

```mermaid
erDiagram
    TeacherApplication }o--o{ Subject : "wants to teach"
    TeacherApplication ||--o{ ApplicationAnswer : has
    TeacherApplication ||--o{ ApplicationDocument : has
    ApplicationQuestion |o--o{ ApplicationAnswer : "asked as"
    User |o--o| TeacherApplication : "approved as"
```

- **ApplicationQuestion:** `label_en`, `label_ar` (1-200 each), `kind` (`short` up to 255
  characters, `long` up to 4,000), `required`, `is_active`, `position`, timestamps.
  Reference config with no personal data: listed in `NOT_PERSONAL` in
  `tests/test_personal_data_hooks_cover_every_model.py`, with that reason.
- **TeacherApplication:** `full_name` (255), `email` (254), `language` (`en`/`ar`, from the
  request's active language), `video_url` (500), `subjects` (plain M2M to `Subject`: Django cannot say PROTECT on the automatic through table,
  and subjects are retired, never deleted),
  `status` (`pending`/`approved`/`rejected`), `submitted_at`, nullable `decided_at` and
  `decided_by` (user FK, SET_NULL), `rejection_reason` (1,000, blank), nullable
  `teacher_user` (user FK, PROTECT) set on approval. Index on `(status, submitted_at)`.
- **ApplicationAnswer:** `application` (CASCADE), `question` (nullable, SET_NULL), `label`
  (snapshot of what the applicant saw), `value`.
- **ApplicationDocument:** `application` (CASCADE), `role` (`cv`/`certificate`),
  `upload_id` (unique plain integer, not a FK, as `msg-attachments` holds content ids under
  ADR-0074, so curriculum never touches content's tables), and `name`, `content_type`,
  `size` copied from `UploadInfo`.

**content:** `UserUpload.owner` becomes nullable (an `AlterField` dropping NOT NULL:
expand-safe, the previous release always sets an owner). `UploadInfo.owner_id` becomes
`int | None`. Two kinds:

| Kind | Families |
| --- | --- |
| `application_cv` | pdf |
| `application_certificate` | pdf, image |

`policy.UNOWNED_KINDS` holds exactly these two. `upload_user_file(owner=None, ...)` is
allowed only for them (any other kind raises `ValueError`), and skips the per-owner quota;
the consumer bounds the count. Every other check runs unchanged: storage first, type sniff,
family caps, image re-encode, name cleaning. The content export and erase hooks filter by
owner, so they never see unowned rows.

**platform (ADR-0069 amendment):** `StaffRead` gains `subject_refs`, an `ArrayField` of
strings, default `[]` (additive migration). A ref is `"<app_label>.<model>:<id>"`, e.g.
`"curriculum.teacherapplication:42"`, naming a person who has no account.
`record(actor_id, action, subject_user_ids, *, subject_refs=())` requires at least one of
the two and refuses a malformed ref. `forget_refs(refs)` deletes every row naming one of
them (ADR-0069 §5: erasing a person deletes the rows that name them). Rows still hold ids,
an action and a time only; the 12-month purge already covers them.

### Personal data (ADR-0023)

- **Collected:** name, email, language, subjects, video link, free-text answers, files.
  Nothing else (Q2).
- **Why:** to decide whether to take someone on as a teacher.
- **Who sees it:** `is_staff` users only (Q3). The applicant gets nothing back: the 201
  body is empty.
- **Audit:** every staff endpoint that returns or changes an application writes one
  `StaffRead` in the request's transaction, so a failed write fails the request. List: the
  returned applications' refs (an empty list writes nothing). Detail, download, approve,
  reject: the application's ref, plus the teacher's user id once one exists. Erase writes
  no row and forgets the refs; a structured log line records actor id and application id.
- **How long (Q4):** rejected, 6 months after the decision; pending, 12 months after
  submission; withdrawn, erased by staff on request; approved, the teacher account's
  lifetime, erased with it. Deletion covers the row, answers, documents, stored files
  (`content.services.delete_upload`) and `StaffRead` refs. The purge is
  `curriculum.tasks.purge_expired_teacher_applications`: idempotent, batched, shipped
  without a beat entry (blue-green rule); the entry follows in the next backend release.
- **Export and erase (ADR-0048, Q5):** a new hook pair `curriculum.teacher_applications`,
  keyed by `teacher_user`, so an approved applicant's own export and erasure cover it.
  Export: status, dates, subject slugs, video link, answers (label and value), file names;
  never a staff id, key or URL. Erase: the application and its files. Someone with no
  account is outside the user-keyed registry: staff answer by hand (Erase deletes
  everything; the detail page shows everything held, for an export). A runbook line says
  so.

## API delta

All under `/api/v1/curriculum/`. Errors carry `error_code`; messages use gettext with
Arabic entries.

**Public (`AllowAny`):**

| Method and route | Body | Success |
| --- | --- | --- |
| `GET teacher-applications/form/` | none | 200 `{"subjects": [{"slug","name"}], "questions": [{"id","label","kind","required"}], "max_certificates": 3, "captcha": null \| {"provider": "turnstile", "site_key", "script_url", "fallback_email"}}` |
| `POST teacher-applications/` | multipart | 201 `{}` |

Fields: `full_name`, `email`, `subjects` (repeated slugs), `video_url`,
`answer_<question_id>`, `cv` (one file), `certificates` (0-3 files), a honeypot field, and
`captcha_token` (read only when the CAPTCHA is configured).
Checks, in order; nothing is stored until all pass:

1. `throttle_classes`, which run before the body is read: the per-address scope
   `teacher-application` (5/hour, fail-closed, `FailClosedScopedRateThrottle`, since it
   guards an outbound email) and `content.services.UploadThrottle`.
2. Storage configured, else 503 `storage_not_configured`, before the body is parsed.
3. `Content-Length` at most 85 MB, else 400 `upload_too_large`, before parsing.
4. Honeypot filled: 201, nothing stored, no email.
5. Per-email limit `teacher-application-email` (3/day, an `EmailScopedThrottle`
   subclass). It reads the parsed body, so the view calls it here rather than listing it
   in `throttle_classes`, which would parse the body before steps 2 and 3.
6. Fields: name 1-255 after trimming; valid email; at least one active subject; absolute
   `https` video URL up to 500; every required question answered; no answer for an unknown
   or retired question or over its kind's length; exactly one `cv`, at most three
   `certificates`. Else 400 with field errors.
7. When the CAPTCHA is configured: the token is verified with the provider (see Owner
   decisions). Missing: 400 `captcha_required`; refused: 400 `captcha_failed`; provider
   unreachable: 503 `captcha_unavailable`. Nothing is stored before this passes.
8. Each file through `upload_user_file(owner=None, kind=application_cv |
   application_certificate)`. A refusal is a 400 with its upload code on the file's field.

One transaction; a later refused file rolls back earlier rows (an object already written
is unreachable and swept by content's retention, as `upload_user_file` documents). The
receipt is queued on commit when delivery is configured. The response never depends on
whether an account exists. Real rates in `base.py`; `local.py` raises them for e2e.

**Staff (`IsStaff`):** signed out 403 `not_authenticated`, non-staff 403
`permission_denied`; a refused request writes no `StaffRead`.

| Method and route | Body | Success | StaffRead action |
| --- | --- | --- | --- |
| `GET staff/teacher-applications/?status=` | none | 200 `{"results": [Summary], "truncated"}` | `curriculum.staff_applications_listed` |
| `GET staff/teacher-applications/<id>/` | none | 200 `Application` | `curriculum.staff_application_viewed` |
| `GET staff/teacher-applications/<id>/documents/<doc_id>/` | none | 200 `{"url"}` (300 s) | `curriculum.staff_application_document_downloaded` |
| `POST staff/teacher-applications/<id>/approve/` | none | 200 `{"application", "password_link": "sent" \| "not_configured"}` | `curriculum.staff_application_approved` |
| `POST staff/teacher-applications/<id>/reject/` | `{"reason"?}` | 200 `{"application", "applicant_notified": "sent" \| "not_configured"}` | `curriculum.staff_application_rejected` |
| `DELETE staff/teacher-applications/<id>/` | none | 204 | none (refs forgotten) |
| `GET staff/application-questions/` | none | 200 `[Question]` | none |
| `POST staff/application-questions/` | `{"label_en","label_ar","kind","required"}` | 201 `Question` | none |
| `PATCH staff/application-questions/<id>/` | any of `label_en`, `label_ar`, `required`, `is_active` | 200 `Question` | none |

- `Summary`: `id, full_name, email, subjects, status, submitted_at`. `Application` adds
  `language, video_url, answers [{label, value}], documents [{id, role, name,
  content_type, size}], decided_at, rejection_reason, teacher_user_id`. `Question`: `id,
  label_en, label_ar, kind, required, is_active`.
- Unknown id, or a document of another application: 404 `not_found`.
- A decision on a non-Pending application, or erasing an Approved one: 409 `conflict`. The
  row is locked with `select_for_update`; the test asserts the locking read (`SELECT ... FOR
  UPDATE`) rather than racing two connections, because a real commit (`transaction=True`)
  flushes the subjects, site and levels that migrations seed and breaks every later test that
  needs one.
- Approve calls `staff_create_teacher(full_name, email)` (its 400 on `email` passes
  through) then `set_teacher_subjects`. `password_link` mirrors onboarding's
  `POST staff/teachers/`.
- Download: 503 `storage_not_configured` without a store.
- A 21st active question, by create or restore: 400.

## Frontend

- **Routes:** `src/routes/apply.tsx` (public, `AuthLayout` like `/register`, no
  `redirectIfAuthed`), page in `src/routes/-pages/ApplyPage.tsx`. Under the existing
  `/staff` guard: `staff/applications/index.tsx`, `staff/applications/$applicationId.tsx`,
  `staff/application-questions.tsx`.
- **Catalogues:** two lazy namespaces with `en`/`ar` twins in `i18n-namespaces.ts`:
  `teacherApplication` (loaded by `/apply`'s loader) and `staffApplications` (loaded by the
  `/staff` layout loader beside `staffFamilies` and `staffTeachers`, because the home link's
  label lives there). Nothing added to `common.json`.
- **Code:** `src/features/teacher-application/` (`api.ts`, `queries.ts`, zod `schemas.ts`,
  `components/ApplicationForm.tsx`); the POST goes through `src/lib/api.ts` with
  `onUploadProgress`. `src/features/admin/applications/` holds the staff list, detail,
  decision dialogs and question editor.
- **Files:** `@/ui`'s `FileUpload` is not used: it sends each file as soon as it is picked,
  and this form must send files only with the submission (no unauthenticated staged
  uploads). The pickers are labelled `<input type="file">` in `Field`, with `accept`
  mirroring the policy as a convenience.
- **States:** form loading, error with retry, submitting with progress (`Meter`), field and
  file errors, 429, 503, success. List loading, empty, error, truncated. Detail loading,
  not found, error. Each action has its own pending state and inline error; 409 reloads.
- **Constraints:** `@/ui` primitives and tokens only; emails and URLs in `<bdi dir="ltr">`;
  the video link `target="_blank" rel="noopener noreferrer"` with the "opens in a new tab"
  hint; dates in the viewer's locale; WCAG 2.2 AA and RTL via logical properties.
- **Bundle:** `/apply` code and both catalogues stay out of the entry chunk. Initial JS
  (`check-bundle-budget.mjs`, Node 22) grows by at most 3,000 bytes; the hand-back reports
  before and after.

## Module boundaries

- **curriculum** owns the feature: models, `services.py` (public functions implemented in
  `curriculum/applications.py`), `api/`, a new `tasks.py`, the hooks in `personal_data.py`
  and the email templates under `curriculum/templates/curriculum/email/`. It calls only
  what its contracts already allow: `identity.services` (`staff_create_teacher`),
  `content.services` (`upload_user_file`, `download_url`, `delete_upload`,
  `UploadThrottle`) and `platform` (`staff_reads`, `permissions.IsStaff`, `throttling`,
  `tasks.send_templated_email`). This is curriculum's first call into `content.services`;
  the scheduling contract's existing ignore (`kaleem.curriculum.** ->
  kaleem.content.services`) already covers the transitive path. **The one contract change
  is test-only:** curriculum's "does not reach past content's public API" contract gains
  `ignore_imports = ["kaleem.curriculum.tests.* -> kaleem.content.models"]`, the same
  shape as its identity exemption, because the application tests assert on the stored
  upload rows and keys. Production code in curriculum still cannot import content's
  models.
- **content:** the two kinds, `UNOWNED_KINDS`, the nullable owner. Nothing else.
- **platform:** `subject_refs` and `forget_refs`, recorded as an amendment to ADR-0069.
- **identity:** no change (the programme's `identity/models.py` shared file is not touched).
- **No events.** The applicant is not a user `notifications` can address, so the receipt
  and rejection go through `send_templated_email` directly (language from the
  application, timezone `UTC`, no datetimes in the context).

## Out of scope

- Uploading, embedding or fetching video.
- Availability, gender, phone, birth date, country (Q2); the teacher sets availability and
  gender after onboarding.
- Question kinds beyond short and long text; reordering questions (ISSUES).
- An applicant status page, withdrawal link, or self-service export/erasure without an
  account (Q5).
- A second CAPTCHA provider, or a staff-side CAPTCHA.
- A marketing "Teach with us" link to `/apply` (marketing's; ISSUES).
- Translating the set-password email (stays English, as onboarding decided).
- The purge's beat entry (next release). The privacy notice text (Legal).

## Legal (owed, not blocking: the owner deferred legal)

- A teacher-applications section in the privacy notice: purpose, lawful basis (steps at
  the applicant's request before a contract), the Q4 retention periods, and how someone
  with no account exercises their rights (by email to support).
- The wording of the form's privacy line.

- Cloudflare Turnstile as a processor of the check's request metadata, once the keys are
  set (the owner deferred legal; this is owed, not blocking).

The items above go to `hg-counsel-review`; until then the line is plain text with no link. The
Arabic copy and both email templates go to `hg-arabic-review`. Those reviews hold this
spec's closure, not its merge.

## Test plan

**Backend (pytest, written first).** Real fixture files: a PDF with a real header, images
written by Pillow.

- **content:** `owner=None` stores an `application_cv` PDF and an
  `application_certificate` image with no quota query; `owner=None` with `resource` raises
  `ValueError`; an image as a CV is `upload_type_not_allowed`; owned uploads and quota
  unchanged; export and erase hooks ignore unowned rows.
- **platform:** `record` with refs only; neither raises; malformed ref raises;
  `forget_refs` deletes exactly the naming rows; user export and erase unchanged.
- **Public form:** only active questions (request language) and active subjects; a full
  submission stores application, answers, subjects and unowned documents; each field error
  is a 400 with nothing stored (missing or extra CV, four certificates, `http` link,
  missing required answer, retired question id, over-length answer); a refused second
  certificate rolls back every row; honeypot gives 201 with nothing stored; storage not
  configured gives 503 without parsing the body; over 85 MB gives 400 `upload_too_large`
  without parsing; the receipt is queued only on commit and only with delivery configured,
  in the application's language; the 201 body is identical whether or not the email has an
  account. A refused file is a 400 with the server's message on the file's field and its
  stable code under `field_codes` (the platform handler gained `field_errors` and
  `field_codes` for this).
- **CAPTCHA:** with it configured, a missing token is 400 `captcha_required`, a refused one
  400 `captcha_failed`, an unreachable provider 503 `captcha_unavailable`, each with nothing
  stored and no file read; a valid token reaches the file step; the secret and the client
  address go to the provider and the token is never logged; a failed field check does not
  call the provider; not configured: no provider call, `"captcha": null`, and exactly one
  startup WARNING naming the missing variables and no value.
- **Throttles:** at the real `base.py` rates the 6th request per address and the 4th per
  email get 429; `UploadThrottle` is listed; the address scope fails closed; `local.py`
  overrides hold.
- **Staff permissions:** every staff endpoint: anonymous 403 `not_authenticated`; parent,
  student, teacher 403 `permission_denied`; no row written, nothing changed.
- **Staff reads:** list filter, order, `truncated` at 201; one `StaffRead` with the refs,
  none for an empty list; detail and download one row each; another application's document
  404; a failed `record` makes each endpoint 500 with no body.
- **Approve:** teacher created out of the pool with the subjects, `teacher_user` linked,
  `password_link` `sent` (queued on commit) or `not_configured`; an email in use gives 400
  on `email`, still Pending, no user; a second decision 409; the row names ref and user id.
- **Reject:** reason stored; email in the application's language with the reason;
  `not_configured` without delivery; 1,001 characters gives 400.
- **Erase:** Pending and Rejected delete rows, files (objects on commit) and refs; Approved
  409.
- **Questions:** create, edit, retire, restore; 21st active 400; retired question's answers
  keep their label; both labels required.
- **Personal data:** the pair passes `assert_hooks_honour_contract`; the guard covers every
  new model; erasing the teacher deletes the application and its files.
- **Retention:** rejected over 6 months and pending over 12 months purged with files and
  refs; approved, younger and under-12-month pending kept; idempotent; not in
  `CELERY_BEAT_SCHEDULE`.
- **i18n:** every new message and both templates render under `ar`.
- **Mutation checks** (each must turn a test red): skip the CAPTCHA check when a token is
  absent; verify after the files are stored; treat a provider error as a pass; remove `IsStaff`; drop a `record`; let
  `owner=None` through for any kind; queue the receipt before commit; skip the honeypot or
  the body cap; drop `select_for_update`; leave files behind on erase; purge approved rows.

**Dashboard (vitest):** the CAPTCHA widget (script added only with a site key and only on
mount, token captured, reset after a failed submit, a load failure shows the reload and
fallback email, not-configured renders no widget and no script); schemas parse each response; the form's states, 400 field mapping,
per-file refusal, 429, 503, success, progress and `ar` RTL; the staff list's states and
filter; the detail's sections, link attributes, the three dialogs with both outcomes and the
409 reload; the question editor including the limit error; the staff home link; `ar` parity
for both catalogues.

**e2e (`e2e/teacher-application.spec.ts`, budget 45 s).** `seed_e2e_curriculum` seeds one
active required question. Each run uses a unique `e2e.apply.<run>@` address.

1. **An application with files is approved and the teacher sets a password via mailpit.**
   Signed out: open `/apply`, fill every field, attach a real PDF CV and a real PNG
   certificate, submit, see the thank-you state. As staff: the row is under Pending; on the
   detail page the CV download answers 200 with a URL; approve. Read the set-password mail
   from mailpit (`e2e/support/inbox.ts`), set a password, sign in as the new teacher. Back as
   staff: the application is under Approved and the teacher is listed under Teachers, out
   of the pool.
2. **A rejection reaches the applicant, and non-staff are refused.** Reject with a reason;
   the mailpit message carries it. A teacher's `page.request` to the staff list gets 403
   `permission_denied`; opening `/staff/applications` as a teacher lands on `/`.

`/apply` joins the public-route sweeps (one h1, rendered contrast in both themes, touch
targets); both staff routes join `e2e/routes/admin.ts` (Arabic and reflow sweeps).
`e2e/security-headers.spec.ts` gains one check that `/apply` carries the provider origins in
`script-src`, `frame-src` and `connect-src` and every other route does not; the shipped
hook's own test (`docker/test-runtime-config.sh`) asserts the second file. `StaffRead` rows are proven by backend tests. Staging storage is "not configured", so the
staging click-through sees the 503 state; the full path is proven in CI e2e (local
storage).

## Open questions (owner approval: applicants' personal data, legal, new product behaviour)

Each has a recommended answer; the build follows it unless the owner says otherwise.

- **Q1. Home module.** Recommended: **curriculum**, not identity as the programme entry
  named. Identity may import no other business module, content included, and the files must
  go through `content.services.upload_user_file`. Curriculum already may call identity and
  content and already owns which subjects a teacher teaches, so no contract changes. The
  alternative (identity -> content) needs an ADR and inverts the base module.
- **Q2. Fixed fields.** Recommended: name, email, at least one subject, the video link
  (required), one PDF CV (required), up to three certificates (optional), plus configured
  questions (short or long text, optional required flag, English and Arabic labels, at most
  20 active). No availability, gender, phone, birth date or country.
- **Q3. Who sees an application.** Recommended: `is_staff` only, no tiers; every read and
  decision audited through `StaffRead`, via the ADR-0069 amendment adding `subject_refs`
  (the alternative, a second audit table, is what ADR-0069 rejected).
- **Q4. Retention.** Recommended: rejected 6 months after the decision; pending 12 months
  after submission; withdrawn erased at once on request (no separate status); approved for
  the teacher account's lifetime.
- **Q5. Export and erase without an account.** Recommended: staff handle them by hand
  (Erase is immediate; an export is what the detail page shows). An approved applicant is
  covered by their own account's export and erasure.
- **Q6. Anti-abuse.** Recommended: 5 submissions an hour per address (fail-closed) and 3 a
  day per email; the upload throttle; `cur-upload-safety`'s type sniff and caps; an 85 MB
  body cap and at most 4 files; a honeypot; no account-existence signal. The recommendation
  said no CAPTCHA in v1; **the owner added one** (Owner decisions above).
- **Q7. Emails.** Recommended: a receipt on submission and a rejection email with the
  optional reason, both in the applicant's language; on approval, onboarding's
  set-password link (English).
- **Q8. An email that already has an account.** Recommended: approval is refused under
  onboarding's rule and staff are told. Making an existing parent or student a teacher is a
  later unit.

**Build preconditions (conductor):** `adm-teacher-onboarding` (which contains
`adm-families-and-subscriptions`, `StaffRead` and ADR-0069) is merged into this unit's
branches first, and this unit lands after it. Migration numbers are set at freshness:
platform after `0002_staffread`; content after `cur-resources-library`'s 0002 and 0003;
curriculum after `cur-lesson-completion`'s 0006. `cur-profile-photo` and `msg-attachments`
also edit `content/policy.py` and `services.py`; whichever lands second keeps every kind.
