---
number: 0079
title: WeasyPrint draws the statement PDF, in the request, and nothing is stored
status: accepted
date: 2026-12-22
---

# ADR-0079: WeasyPrint draws the statement PDF, in the request, and nothing is stored

## Context

`pay-statement-pdf` gives a teacher a PDF statement for a paid month, in their own language,
with Arabic shaped and laid out right to left. kaleem had no PDF tooling. The spec
(`docs/superpowers/specs/2026-12-22-pay-statement-pdf-design.md`) records the owner's
decision `dec-pay-statement` and the approval of this dependency.

## Decision

1. **WeasyPrint 70 in the API image.** The statement is a Django template with CSS, turned
   into a tagged PDF (`pdf/ua-1` variant). `requirements/base.txt` pins it below the next
   major. The image gains `libpango-1.0-0`, `libpangoft2-1.0-0` and `libharfbuzz-subset0`;
   the dev image and CI also get `poppler-utils`, which only the tests use.
2. **A missing library fails the image build.** The `production` stage imports the library and
   asserts HarfBuzz-subset by name, because WeasyPrint carries on without that one.
3. **Rendered in the request, never stored.** The file is made from the frozen payout on each
   download and sent with `Cache-Control: no-store`. `weasyprint` is imported inside the
   function that renders, so a process that never makes a statement never loads it.
4. **The renderer reads the two bundled fonts and nothing else.** Its URL fetcher serves
   IBM Plex Sans Arabic (Regular and Bold, OFL, committed to the backend) and refuses every
   other address, on the network or on disk. The statement has no image, so it decodes none.

## Measurements

Version 70.0, throwaway containers, the development machine: 0.06 s for 8 rows and 0.6 s for
200. About 100 MB on a bare Python image with the three Debian packages. A process that has
made a PDF used about 45 MB more memory.

## What the trial found

1. **A font that fails to load is silent.** A test asserts the embedded font by name and that
   both font files were asked for: a bold face stays listed when the Bold file fails to load.
2. **A mixed-direction name needs an explicit direction.** `dir` is set from the name's own
   script, and each amount is marked left to right.
3. **Copying some Arabic words out of the PDF swaps letters** (words with a joined pair).
   Turning ligatures off fixed the copied text and broke how `لا` looks, so the look wins.
   The month page carries the same facts as accessible HTML.
4. **pypdf could not read the text** of files made on the Debian image; `pdftotext` could.
5. **A name in a script the fonts lack prints as empty boxes** (`ISSUES.md`).
6. **Importing WeasyPrint changes Pillow for the whole process.** It switches
   `ImageFile.LOAD_TRUNCATED_IMAGES` on, and `content`'s refusal of a cut-off upload depends
   on it being off. Found while building, by the existing upload test. The one loader in
   `billing/statements.py` puts the flag back, and a test holds it. API workers are
   single-threaded, so no request sees the flag in between. **Import WeasyPrint only through
   that loader**, and re-check this on every WeasyPrint upgrade.
7. **A short message without a context can be answered by another app's catalogue.** The
   statement's strings carry the gettext context `statement`.

## Alternatives considered

- **A headless browser in the API image.** Rejected: far larger, and a whole browser to keep
  patched for one page.
- **Rendering in the dashboard.** Rejected: it would ship a PDF library to every teacher's
  browser, and Arabic shaping in the JavaScript PDF libraries is ours to get right.
- **A drawing library** (ReportLab and similar). Rejected: tags and right-to-left tables
  would be ours to build.
- **A queue and a stored file.** Rejected: under a second needs no queue, and a stored file
  is one more copy of pay and children's names to keep and delete.

## Consequences

- The API image is about 100 MB larger, and `pip-audit` and the image scan now cover
  WeasyPrint, its dependencies and the three Debian packages. A new advisory in any of them
  blocks merges under ADR-0047 and ADR-0078.
- A worker that has made a statement holds about 45 MB more. If that is a problem on the
  host, rendering moves to Celery in a new unit.
- Local backend work needs the dev image rebuilt after this merges.
- To undo: one endpoint, one button, one module, the dependency and the three packages.
