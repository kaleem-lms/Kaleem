---
spec: docs/superpowers/specs/2026-11-22-msg-attachments-design.md
status: approved (spec approved 2026-11-22, Q1 to Q5 as proposed)
---

Backend paths are under `backend/kaleem/` and dashboard paths under `dashboard/src/` unless
they say otherwise. Worktrees: `backend-msg-attachments` and `dashboard-msg-attachments`, both
on `feat/msg-attachments` (runbook section 1). The `infra` repo is not touched. Every step
writes its failing test first and sees it red; every regression test is mutation-checked
(revert the fix, see red). TDD loops use `_tools/backend-gate.sh <wt> <test path>` and
`_tools/dashboard-gate.sh <wt> <test path>`.

## Steps

### 0. Start (meta and backend)

1. [x] The owner approved the spec and Q1 to Q5 as proposed (2026-11-22), recorded in the spec.
2. [x] Backend worktree from `origin/main`, which now contains `cur-upload-safety` (#313), so
   nothing is merged in. Before hand-back, merge `origin/main` again (a merge, never a rebase).
3. [x] ADR-0074 (number from the conductor), `docs/adr/0074-messaging-reads-content.md`: the
   `messaging -> content.services` edge, the mirror contract, and that access stays
   messaging's (ADR-0062 decision 3).

### 1. Backend

4. [x] **Contract.** In `backend/pyproject.toml`, drop `kaleem.content` from "messaging imports
   no business modules except identity and scheduling" (rename it "...identity, scheduling
   and content") and add "messaging does not reach past content's public API"
   (`forbidden_modules = ["kaleem.content.models"]`, `allow_indirect_imports = true`, no
   ignores). Proof: a scratch `from kaleem.content.models import UserUpload` in
   `messaging/services.py` makes `lint-imports` fail; removed, it passes.
5. [x] **Content kind.** Test first in `content/tests/test_policy.py`:
   `test_message_document_takes_pdf_only`; in `test_services.py`:
   `test_message_document_refuses_an_image` (`upload_type_not_allowed`, no row, no object).
   Then `UploadKind.MESSAGE_DOCUMENT = "message_document"` and its `KIND_FAMILIES` row.
6. [x] **Model and migration.** `messaging/tests/test_models.py`:
   `test_one_attachment_per_message` and `test_upload_id_is_unique` (`IntegrityError`).
   Then `MessageAttachment` in `messaging/models.py` and
   `makemigrations messaging --name message_attachment` (`0002`; renumber at freshness). The
   migration only creates a table.
7. [x] **Policy.** `messaging/tests/test_policy.py`, one parametrized table
   `test_attachment_families`: teacher in a minor's chat (image, pdf), minor student (pdf),
   adult student (image, pdf), parent and teacher in `parent_teacher` (image, pdf), read-only
   member, reading parent, outsider (none). Then a pure `attachment_families(viewer_id,
   facts, level)` in `policy.py`, no queries.
8. [x] **Services.** `messaging/tests/conftest.py` gains an autouse `uploads_store` (a
   `tmp_path` `LocalUploadsStorage`, as content's), a `not_configured` fixture and tiny PNG
   and PDF builders (Pillow in the test). In `test_services.py`:
   `test_send_attachment_stores_and_posts`, `test_send_attachment_caption_optional`,
   `test_minor_student_image_refused_nothing_written`, `test_minor_student_pdf_accepted`,
   `test_read_only_chat_cannot_attach`, `test_reading_parent_cannot_attach`,
   `test_attachment_rolls_back_with_the_message` (force the attachment insert to fail; no
   message, no upload row), `test_attachment_url_for_every_reader`,
   `test_attachment_url_not_found_for_outsider_unknown_erased_and_missing`,
   `test_list_chats_attachment_types`, `test_readable_messages_one_query_for_attachments`
   (`django_assert_num_queries`). Then `send_attachment(user, chat_id, file, name, body)`,
   `attachment_url(user, chat_id, message_id)`, `MessageInfo.attachment`,
   `ChatSummary.attachment_types` and `select_related("attachment")` in
   `readable_messages` and `messages_after`. Existing tests stay green unchanged.
9. [x] **API.** In `test_api.py`: `test_post_attachment_201_payload`,
   `test_post_attachment_without_file_400`, `test_post_attachment_codes` (parametrized over
   the four `upload_*` codes), `test_post_attachment_404_identical_for_unknown_and_unreadable`,
   `test_post_attachment_403_read_only`, `test_post_attachment_503_not_configured`,
   `test_get_attachment_redirects_no_store`, `test_get_attachment_404_identical`,
   `test_messages_and_chats_payload_new_fields`, `test_attachment_throttles_upload_scope` and
   `test_attachment_throttles_chat_send_scope` (real rates via `override_settings`). Then
   `AttachmentListView` (`MultiPartParser`, throttles `ScopedRateThrottle` plus
   `content.services.UploadThrottle`), `MessageAttachmentView` (302), the serializers and two
   paths in `api/urls.py`. Extend `test_access_matrix.py` with the attach and open columns.
10. [x] **Personal data.** `test_personal_data.py`: `test_export_includes_attachment` and
    `test_erase_removes_attachments_then_content_removes_the_object` (through
    `personal_data.erase_user`, asserting hook order). Then the hooks.
11. [x] **Copy.** New server strings in `messaging/locale/ar/LC_MESSAGES/django.po` with
    Arabic entries (`makemessages`, `compilemessages`); `hg-arabic-review` batches them.
12. [x] **Full gate**: `_tools/backend-gate.sh <wt>` (migrate, `makemigrations --check`,
    pytest with coverage at the floor, ruff, ruff format, `lint-imports`) plus mypy as CI
    runs it. Floors are not edited (`dec-floor-ownership`).

### 2. Dashboard

13. [x] **API and types.** `features/messaging/api.test.ts`:
    `sendAttachment posts multipart with progress and signal`, `attachmentUrl is built from
    the configured base`. Then `schemas.ts` (`MessageAttachment`, `Message.attachment`,
    `Chat.attachment_types`), `api.ts` and a `useSendAttachment` mutation in `queries.ts`
    that folds the new message into the history cache like a send.
14. [x] **Errors.** `errors.test.ts`: each `upload_*` code, `storage_not_configured`,
    `throttled` and the fallback map to their keys. Then `attachErrorKey` in `errors.ts`.
15. [x] **Composer.** `Composer.test.tsx`: `no Attach button without attachment_types`,
    `accept is pdf only for ["pdf"]`, `an upload becomes a message and closes the panel`,
    `a refusal shows the code's copy`. Then the Attach button and `FileUpload` panel.
16. [x] **MessageItem.** New `MessageItem.test.tsx`: `an image renders with alt and the API
    url`, `a pdf renders a download link with name and size`, `a broken image falls back to
    the file row`, `an attachment-only message renders no empty bubble`, plus jsdom axe.
    Then the rendering.
17. [x] **Catalogue.** English and Arabic entries in the messaging catalogue; `src/locales/parity.test.ts`
    covers them.
18. [x] **e2e** `e2e/messaging-attachments.spec.ts` (serial, budget 20 s) with the three flows
    in the spec's test plan, tiny files under `e2e/files/` (not `e2e/fixtures/`, which would shadow `e2e/fixtures.ts`). Run locally in an e2e
    slot (runbook section 2); CI is the authority. Each flow mutation-checked: the image flow
    red with the redirect view returning the signed URL as JSON, the refusal flow red with the
    sniff bypassed, the PDF-only flow red with `attachment_types` forced to both types.
19. [x] **Full gate**: `_tools/dashboard-gate.sh <wt>` (tsc, lint, coverage at the floor,
    build, built-CSS check) and the bundle budget under Node 22: initial JS may grow by at
    most 3,000 bytes; the expected growth is near zero because everything is in the lazy
    messaging chunk.

### 3. Docs and hand-back (meta)

20. [x] `docs/architecture/messaging.md`: the table, both endpoints, the new fields, the
    content edge, the personal-data section; drop "Attachments" from "Not here".
    `docs/architecture/content.md` lists `messaging` as a consumer.
21. [x] Hand-back per runbook section 3 for backend and dashboard, `needs: migration
    messaging/0002`. At close-out the conductor adds the D3 e2e row (3 flows) to CLAUDE.md.

## Risks

- **`cur-upload-safety` is on main (#313).** If `upload_user_file`'s signature changes before
  this lands, step 8 adapts, nothing else.
- **Migration number.** A parked `msg-group-chats` also plans `messaging/0004`. Whoever lands
  second renumbers at freshness.
- **Staging cannot show a file** until the storage credentials exist (deferred). The D9
  click-through on staging sees the 503 copy; the working path is proven by e2e on the
  filesystem store. S3's own redirect is first exercised at the setup step: check an image
  and a PDF then.
- **Large uploads on slow connections.** See the unit's private note for the conductor.
- **Inline images and memory on old phones.** Images are capped at 30 MP and re-encoded, but
  a thread with many photos still loads them all; `loading="lazy"` is the mitigation. A real
  phone pass is deferred (`hg-phone-pass`).

## Verification

- Each step: its named tests red first, then green; regression tests mutation-checked.
- Whole unit: both full gates green; `lint-imports` green with the new mirror proven by the
  scratch import; e2e green in CI with `messaging-attachments.spec.ts` in the log; gitleaks
  range clean; no floor touched.
- Manual (agent Playwright click-through, `dec-d9-substitute`): local stack, teacher and an
  under-18 student, image and PDF both ways, Arabic at 320 px in both themes; staging shows
  the 503 copy until the setup step.

## As built, with the mutation checks (2026-12-06)

Built on `feat/msg-moderation` (group chats release 1, notifications and families inside it),
so the migration is `0004_message_attachment` and every step that touched `chat.counterpart`,
the facts or the policy was redone against groups and suspension. Steps 4 to 21 are done; added
beyond the plan, on the owner's instruction: an unsend deletes the file, staff open a reported
chat's file (audited), a group lists no attachment types. A fourth e2e flow (Arabic, 320px,
both themes). Backend: 4,661 tests at the last full run before the final merge.

Honest note on order: the unsend, staff and group tests in `test_attachments_in_moderation.py`
were written after the code that merge needed, so they were not seen red first. Each was
instead mutation-checked, which is the check that a test can fail:

| Test | Mutation | Result |
| --- | --- | --- |
| `test_unsend_deletes_the_attachment_and_its_object` and two more | the unsend does not delete the file | red (3) |
| `test_an_unsent_message_with_a_leftover_row_shows_no_file_to_members` | the URL ignores `unsent_at`; `message_info` shows an unsent file | red, red |
| `test_a_group_member_who_can_post_still_cannot_attach` | no direct-chat guard in `send_attachment` | red |
| `test_sending_a_file_tells_the_other_side_like_a_message_does` | no notice | red |
| `test_an_attachment_cannot_be_opened_through_another_chat`, `test_a_staff_link_cannot_reach_a_file_of_another_chat` | the URL does not bind the message to the chat | red, red |
| `test_staff_open_a_file_in_a_reported_chat_and_the_read_is_audited` | no audit row; the subjects are not both members | red, red |
| `test_staff_cannot_open_a_file_unless_the_chat_has_an_open_report` | the open-report check removed | red |
| `test_get_attachment_redirects_no_store` | no `no-store` | red |
| `test_attachment_families[... member suspended ...]` and seven more rows | attaching allowed while read-only | red (8) |
| minor-student tests | the file is stored under the image kind; an image is allowed for a minor | red (3), red (5) |
| `test_get_attachment_404_identical`, services and matrix outsider tests | `attachment_url` skips the access check | red (10) |
| `test_attachment_rolls_back_with_the_message` | `send_attachment` not atomic | red |
| `test_attachment_throttles_upload_scope` | no upload throttle | red |
| `test_erase_removes_attachments_then_content_removes_the_object` | the erase hook leaves the rows | red (2) |
| `test_export_includes_attachment` | the export drops the attachment | red |
| content `test_message_document_takes_pdf_only` and two | the document kind also takes images | red (4) |
| contract "messaging does not reach past content's public API" | a scratch `from kaleem.content.models import UserUpload` | BROKEN, then restored |
| `Composer` (7 tests) | picker ignores `attachment_types`; panel stays open; focus not returned; Attach with no allowed type | red each |
| `MessageItem` | an empty bubble for a file-only message; a broken image without fallback | red each |
| `useThread` | an unsent message keeps its file in the cache | red |
| `ReportReview` | the staff link is not the audited route | red |
| `errors`, `api` | a 429 without a code; progress not reported | red, red |
| e2e flow 1 | the member endpoint answers text instead of a redirect | red |
| e2e flow 2 | the content type check skipped | red |
| e2e flow 3 | the chat list offers photos to everyone | red |
| e2e flow 1, under nginx with the CSP enforced | `img-src` without the API origin (the dashboard hook as on origin/main) | red: the image is blocked |
| `MessageItem` fallback label | a photo's fallback named "PDF" | red |

The e2e ran locally in a one-off topology (Django from the gate image, the build served by the
shipped `nginx:alpine` with `nginx.conf` and the hook, `KALEEM_CSP_MODE=enforce`, Chromium): the
four new flows, `messaging.spec.ts` and `msg-moderation.spec.ts`, 13 passed (`csp.spec.ts` ran too: 6 of 7, its socket
test needs signaling, which this topology does not start). An earlier run on `vite preview` sent
no CSP and so never tested the policy CI enforces. CI is the authority.
