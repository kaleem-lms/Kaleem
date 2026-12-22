---
spec: docs/superpowers/specs/2026-12-22-pay-statement-pdf-design.md
status: done
---

## Preconditions

- The owner has approved the spec.
- `pay-payout-runs` and `pay-earnings-dashboard` are merged (they are: backend 39f916d, dashboard
  706100f).
- **This unit changes backend dependencies.** The conductor confirms no other unit is changing them,
  and builds the gate image after step 1: `backend-gate.sh` exits 3 until it exists. Nobody
  retags `kaleem-django:latest`; the owner rebuilds their dev image after the merge.
- The conductor allocates the ADR number (0079 was free on 2026-12-22).
- Worktrees `backend-pay-statement-pdf` and `dashboard-pay-statement-pdf` (runbook section 1).
- No migration, environment variable, beat entry or floor edit.

## Steps

Each step starts with its failing test. Commit per step, explicit paths.

### Backend

1. [x] **Tooling and ADR.** Write the ADR (WeasyPrint; rendered in the request and never stored;
   the measurements and five findings in the spec; rejected: a headless browser in the API image,
   rendering in the browser, and a drawing library, where tags and right-to-left tables are ours
   to build).
   - `requirements/base.txt`: `weasyprint>=70.0,<71.0`, with a comment in the file's style.
   - `Dockerfile` `base`: `libpango-1.0-0 libpangoft2-1.0-0 libharfbuzz-subset0`. `dev` only:
     `poppler-utils`. `production`: a `RUN python -c "import weasyprint"`, so a missing library
     fails the build and not a teacher's download.
   - `kaleem/billing/assets/fonts/`: `IBMPlexSansArabic-Regular.ttf`, `-Bold.ttf`, `OFL.txt`
     (241 KB at most each).
   - Stop here for the conductor's gate image.
2. [x] **Names.** `billing/tests/test_statement_names.py` first (the spec's table). Then
   `short_student_name(full_name) -> str` in `billing/statements.py`.
3. [x] **Content.** `billing/tests/test_statements.py` first, on the template context: every part,
   signs, negative net, carried forward, no adjustments, erased student, language, zone, and no
   surname, author or id anywhere. Then `statement_context(teacher, period)`:
   - reads `teacher_payout_month`; a status other than `paid` raises the same `NotFoundError`;
   - `format_minor(amount, currency)` with integer arithmetic;
   - runs under `translation.override(locale.language)` and the account's zone.
   Mutation checks: accept `approved` (the refusal test goes red); pass the full name (the surname
   test goes red).
4. [x] **Rendering.** `billing/tests/test_statement_pdf.py` first, reading the bytes with
   `pdftotext`, `pdfinfo` and `pdffonts` through one helper that **fails**, never skips, if they
   are missing: tagged, title, the declared font family embedded and no other,
   the notice on both pages of a long month, the Arabic words, "Sara K." in the right order on
   an Arabic page, HTML in a reason printed as text, the fetcher's refusals. Then
   `templates/billing/statement.html` (`lang`, `dir`, one `h1`, tables with `th scope`, explicit
   `dir` on names and amounts, logical CSS), the font-only `URLFetcher`, and
   `render_statement(teacher, period) -> Statement(filename, content)`, importing `weasyprint`
   inside the function. Fill the Arabic catalogue; `tests/test_translation_catalogs.py` is the gate.
   Mutation checks: break the font path (the font test goes red); drop the fetcher (the refusal
   test goes red); mark the reason safe (the HTML test goes red).
5. [x] **Endpoint.** `billing/tests/test_statement_api.py` first (the spec's table, headers, 429,
   query count, equal 404 bodies). Then `MyStatementView` (as `DataExportView` returns its file;
   `_require_teacher`; `ScopedRateThrottle`, scope `pay-statement`, `30/hour` in `base.py`), the
   URL after `my-payout-month`, the re-export, and `extend_schema`. Mutation check: drop
   `_require_teacher` (the 403 tests go red).
6. [x] Full `backend-gate.sh`.

### Dashboard

7. [x] **`saveBlob`.** Test first in `lib/download.test.ts`; `saveJson` calls it and its tests stay
   green.
8. [x] **Button.** Tests first in `StatementDownload.test.tsx` and `earnings.test.tsx`: paid only,
   working, failed, throttled (by HTTP status, because an error body arrives as a blob), filename,
   axe, RTL. Then `payoutsApi.myStatement`, the component, the `en` and `ar` keys.
   Mutation check: show it for `approved` (red).
9. [x] **e2e**, two flows added to `e2e/earnings.spec.ts` (serial, read only, existing seeds and
   accounts, about 10 s more):
   1. *Download.* The `earnings` teacher opens the paid month, presses the button, and the saved
      file has the right name. Its text, read with `pdftotext`, has the month, "E2E S.", both
      session amounts, the adjustment reason, `USD 18.50` and "not a tax document", and does **not**
      contain "E2E Earnings Student".
   2. *Refused.* With real sessions through `page.request`: a parent gets 403 `permission_denied`;
      another teacher asking for the same month gets 404 `not_found`; the owning teacher gets 200
      in the same run, so a broken address cannot pass.
   `/earnings/$period` stays in `NOT_SWEPT`; the existing Arabic flow now covers the button.
   Mutation check: send the full name (flow 1 goes red).
10. [x] Full `dashboard-gate.sh`. Report initial JS before and after.

### Meta

11. [x] `.github/workflows/ci.yml`: in `backend-test` and the e2e job, before the tests, install
    `libpango-1.0-0 libpangoft2-1.0-0 libharfbuzz-subset0 poppler-utils`. It lands in the same PR
    as the pins, so that PR's own CI run proves it.
12. [x] `docs/architecture/billing.md` (endpoint, service, never stored, name rule), the D3 row in
    `CLAUDE.md` with what is not covered, the ADR, and the `ISSUES.md` line for uncovered scripts.

## Built (2026-12-22)

Built as planned, with these differences.

- **Importing WeasyPrint switches a process-wide Pillow flag on** that `content`'s upload check
  needs off. The full backend gate found it; `billing/statements.py` puts it back, with a test
  (ADR-0079, finding 6).
- **A short message without a context was answered by another app's catalogue** ("Sessions"),
  so every statement string has the context `statement`.
- **A long name with no spaces pushed the amounts off the page**; typed text now wraps.
- **The dashboard's api client now reads a refusal that arrives as a blob**, so a session found
  ended by a file download still removes the offline copy.
- The `CLAUDE.md` D3 row is handed to the conductor with the unit, not committed here.

Mutation checks, each red with the control removed and green with it restored:

| Removed or broken | Went red |
| --- | --- |
| the two-word given-name prefixes | the name table (12 cases) |
| accept an `approved` month | the not-paid refusal test |
| print the full student name | three content tests; e2e download flow |
| raise the refusal in the account's language | the not-paid refusal test |
| the font path | the embedded-font and font-serving tests |
| the Bold font address alone | the embedded-font test |
| the progress logger's level | the owning-teacher download test |
| the button's `key` by month | the dashboard's month-switch test |
| the fetcher (dropped, or allowing everything) | the font, HTML and refusal tests |
| mark the reason safe | the HTML-in-a-reason test |
| no `dir` on the student | the Latin-name-in-Arabic test |
| no notice in the footer | the every-page test |
| import WeasyPrint at module level | the lazy-load test |
| restoring the Pillow flag | the truncated-images test |
| wrapping typed text | the page-width test |
| the teacher-profile check | three API tests; e2e refusal flow |
| the throttle; `no-store` | their API tests |
| the HarfBuzz-subset library hidden | the production stage's assertion command |
| button on an `approved` month; no double-press guard; native `disabled`; throttle text; blob refusals | their dashboard tests |

## Gates

`backend-gate.sh`, `dashboard-gate.sh`, `gitleaks-range.sh`, then CI: `pip-audit` and the image
scan cover the new Python and Debian packages.

## Risks

- **A new advisory in the added packages blocks merges.** Upgrade; otherwise ADR-0047 and
  ADR-0078's rules. Removing the feature is one endpoint and one button.
- **CI's Ubuntu ships an older Pango and HarfBuzz than the image.** Both rendered the sample; tests
  assert text and fonts, never pixels or exact bytes.
- **Memory on the API workers.** About 45 MB more in a worker that has made a statement. Compare
  the container's memory on staging before and after a download; if it is a problem, move
  rendering to Celery in a new unit.
- **A long month holds a worker.** 0.6 s at 200 rows, and 30 requests an hour per person.
- **Gate image not built**: steps 2 to 6 cannot run. Do not work around it.

## Verification

Every step by its tests and mutation checks; the whole by CI. After deploy, on staging as a teacher
with a paid month: download in English and in Arabic, open both files, and check names, total,
notice and Arabic shaping by eye. If staging has no paid month, say so and leave the check owed;
never mark a real run paid to get one.

Owed, not blocking: `hg-pay-tax-review`, `hg-arabic-review`, `hg-phone-pass`.
