---
spec: docs/superpowers/specs/2026-11-22-msg-attachments-design.md
status: draft (waiting on the spec's owner approval, Q1 to Q5)
---

Backend paths are under `backend/kaleem/` and dashboard paths under `dashboard/src/` unless
they say otherwise. Worktrees: `backend-msg-attachments` and `dashboard-msg-attachments`, both
on `feat/msg-attachments` (runbook section 1). The `infra` repo is not touched. Every step
writes its failing test first and sees it red; every regression test is mutation-checked
(revert the fix, see red). TDD loops use `_tools/backend-gate.sh <wt> <test path>` and
`_tools/dashboard-gate.sh <wt> <test path>`.

## Steps

### 0. Start (meta and backend)

1. [ ] The owner approves the spec. Any answer to Q1 to Q5 that differs from the proposal is
   written into the spec and the tests below first.
2. [ ] Backend worktree from `origin/main`, then `git merge --no-edit feat/cur-upload-safety`
   (local branch, owner instruction). Before hand-back, merge `origin/main` again (a merge,
   never a rebase).
3. [ ] ADR (number from the conductor), `docs/adr/NNNN-messaging-reads-content.md`: the
   `messaging -> content.services` edge, the mirror contract, and that access stays
   messaging's (ADR-0062 decision 3).

### 1. Backend

4. [ ] **Contract.** In `backend/pyproject.toml`, drop `kaleem.content` from "messaging imports
   no business modules except identity and scheduling" (rename it "...identity, scheduling
   and content") and add "messaging does not reach past content's public API"
   (`forbidden_modules = ["kaleem.content.models"]`, `allow_indirect_imports = true`, no
   ignores). Proof: a scratch `from kaleem.content.models import UserUpload` in
   `messaging/services.py` makes `lint-imports` fail; removed, it passes.
5. [ ] **Content kind.** Test first in `content/tests/test_policy.py`:
   `test_message_document_takes_pdf_only`; in `test_services.py`:
   `test_message_document_refuses_an_image` (`upload_type_not_allowed`, no row, no object).
   Then `UploadKind.MESSAGE_DOCUMENT = "message_document"` and its `KIND_FAMILIES` row.
6. [ ] **Model and migration.** `messaging/tests/test_models.py`:
   `test_one_attachment_per_message` and `test_upload_id_is_unique` (`IntegrityError`).
   Then `MessageAttachment` in `messaging/models.py` and
   `makemigrations messaging --name message_attachment` (`0002`; renumber at freshness). The
   migration only creates a table.
7. [ ] **Policy.** `messaging/tests/test_policy.py`, one parametrized table
   `test_attachment_families`: teacher in a minor's chat (image, pdf), minor student (pdf),
   adult student (image, pdf), parent and teacher in `parent_teacher` (image, pdf), read-only
   member, reading parent, outsider (none). Then a pure `attachment_families(viewer_id,
   facts, level)` in `policy.py`, no queries.
8. [ ] **Services.** `messaging/tests/conftest.py` gains an autouse `uploads_store` (a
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
9. [ ] **API.** In `test_api.py`: `test_post_attachment_201_payload`,
   `test_post_attachment_without_file_400`, `test_post_attachment_codes` (parametrized over
   the four `upload_*` codes), `test_post_attachment_404_identical_for_unknown_and_unreadable`,
   `test_post_attachment_403_read_only`, `test_post_attachment_503_not_configured`,
   `test_get_attachment_redirects_no_store`, `test_get_attachment_404_identical`,
   `test_messages_and_chats_payload_new_fields`, `test_attachment_throttles_upload_scope` and
   `test_attachment_throttles_chat_send_scope` (real rates via `override_settings`). Then
   `AttachmentListView` (`MultiPartParser`, throttles `ScopedRateThrottle` plus
   `content.services.UploadThrottle`), `MessageAttachmentView` (302), the serializers and two
   paths in `api/urls.py`. Extend `test_access_matrix.py` with the attach and open columns.
10. [ ] **Personal data.** `test_personal_data.py`: `test_export_includes_attachment` and
    `test_erase_removes_attachments_then_content_removes_the_object` (through
    `personal_data.erase_user`, asserting hook order). Then the hooks.
11. [ ] **Copy.** New server strings in `messaging/locale/ar/LC_MESSAGES/django.po` with
    Arabic entries (`makemessages`, `compilemessages`); `hg-arabic-review` batches them.
12. [ ] **Full gate**: `_tools/backend-gate.sh <wt>` (migrate, `makemigrations --check`,
    pytest with coverage at the floor, ruff, ruff format, `lint-imports`) plus mypy as CI
    runs it. Floors are not edited (`dec-floor-ownership`).

### 2. Dashboard

13. [ ] **API and types.** `features/messaging/api.test.ts`:
    `sendAttachment posts multipart with progress and signal`, `attachmentUrl is built from
    the configured base`. Then `schemas.ts` (`MessageAttachment`, `Message.attachment`,
    `Chat.attachment_types`), `api.ts` and a `useSendAttachment` mutation in `queries.ts`
    that folds the new message into the history cache like a send.
14. [ ] **Errors.** `errors.test.ts`: each `upload_*` code, `storage_not_configured`,
    `throttled` and the fallback map to their keys. Then `attachErrorKey` in `errors.ts`.
15. [ ] **Composer.** `Composer.test.tsx`: `no Attach button without attachment_types`,
    `accept is pdf only for ["pdf"]`, `an upload becomes a message and closes the panel`,
    `a refusal shows the code's copy`. Then the Attach button and `FileUpload` panel.
16. [ ] **MessageItem.** New `MessageItem.test.tsx`: `an image renders with alt and the API
    url`, `a pdf renders a download link with name and size`, `a broken image falls back to
    the file row`, `an attachment-only message renders no empty bubble`, plus jsdom axe.
    Then the rendering.
17. [ ] **Catalogue.** English and Arabic entries in the messaging catalogue; `src/locales/parity.test.ts`
    covers them.
18. [ ] **e2e** `e2e/messaging-attachments.spec.ts` (serial, budget 20 s) with the three flows
    in the spec's test plan, tiny files under `e2e/files/` (not `e2e/fixtures/`, which would shadow `e2e/fixtures.ts`). Run locally in an e2e
    slot (runbook section 2); CI is the authority. Each flow mutation-checked: the image flow
    red with the redirect view returning the signed URL as JSON, the refusal flow red with the
    sniff bypassed, the PDF-only flow red with `attachment_types` forced to both types.
19. [ ] **Full gate**: `_tools/dashboard-gate.sh <wt>` (tsc, lint, coverage at the floor,
    build, built-CSS check) and the bundle budget under Node 22: initial JS may grow by at
    most 3,000 bytes; the expected growth is near zero because everything is in the lazy
    messaging chunk.

### 3. Docs and hand-back (meta)

20. [ ] `docs/architecture/messaging.md`: the table, both endpoints, the new fields, the
    content edge, the personal-data section; drop "Attachments" from "Not here".
    `docs/architecture/content.md` lists `messaging` as a consumer.
21. [ ] Hand-back per runbook section 3 for backend and dashboard, `needs: migration
    messaging/0002`. At close-out the conductor adds the D3 e2e row (3 flows) to CLAUDE.md.

## Risks

- **`cur-upload-safety` is not on main yet.** The branch is merged in from the local
  `feat/cur-upload-safety`. If it changes before it lands, re-merge and re-run the backend
  gate; if `upload_user_file`'s signature changes, step 8 adapts, nothing else.
- **Migration number.** A parked `msg-group-chats` also plans `messaging/0002`. Whoever lands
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
