---
number: 0074
title: messaging may call content.services
status: accepted
date: 2026-11-22
---

## Context

Chat attachments (`msg-attachments`) store a photo or a PDF and show it to whoever may read
the chat. Storing and signing belong to `content` (ADR-0062 decisions 1 to 3): every file goes
through `content.services.upload_user_file`, which checks the type from the bytes, the size and
the quota and re-encodes images, and a read is a 300-second signed URL from
`content.services.download_url`. `content` never decides who may read a file; the consumer does.

`messaging` was built with the narrowest boundary that worked: it may import `kaleem.platform`,
call `identity.services` and `scheduling.services`, and its sibling contract forbids
`kaleem.content`. Attachments need one more edge, `messaging -> content.services`. A forbidden
contract is transitive, so the edge is only legal once `kaleem.content` leaves that contract's
list, and a direct model import would then pass unnoticed unless a mirror contract exists (the
same trap that let `scheduling` import identity's models until 2026-09-04).

## Decision

1. **`messaging` may call `kaleem.content.services`.** Nothing else of `content`.
2. **A mirror contract keeps it that way.** "messaging does not reach past content's public
   API" forbids `kaleem.content.models` with `allow_indirect_imports = true`, so the legitimate
   chain `messaging -> content.services -> content.models` stays legal and a direct model import
   fails. No `ignore_imports`: messaging's tests build files through the service, not through
   content's models.
3. **Access stays messaging's.** `download_url` is called only after `messaging.services` has
   confirmed the caller may read the chat (ADR-0062 decision 3). The attachment row keeps
   content's upload id as a plain integer, not a foreign key, so messaging never touches content's
   tables and content's erase hook can delete uploads without knowing who points at them.
4. **No cycle.** `content` imports only `platform` (and may call `identity.services` and
   `notifications.services`); its own contract is unchanged and still forbids `messaging`.

## Consequences

- One contract is renamed ("messaging imports no business modules except identity, scheduling and
  content") and one is added. `lint-imports` proves the mirror: a scratch
  `from kaleem.content.models import UserUpload` in `messaging/services.py` breaks the new
  contract, and removing it restores green.
- Contracts that forbid `content` for other modules are unaffected as long as nothing they cover
  imports `messaging`; `lint-imports` is the check at every merge.
- A later module that needs files (group chats, moderation) calls `content.services` through the
  same edge and needs no new ADR.
