---
title: Cookie and device-storage notice (draft)
status: draft
date: 2026-12-16
decided-by: drafted by an agent under dec-legal-texts and dec-cookies; counsel approves, the owner commits
supersedes: null
superseded-by: null
---

> **Draft, not legal advice, pending counsel review.** Not approved and not published.
> Text in `[[DOUBLE_BRACKETS]]` is a placeholder; text in `[single brackets]` is a note to
> the reader and is not part of the document.

[note: placeholders and the tag key are in `2026-12-16-legal-drafts-index.md`. Names and
lifetimes were read from the code at the commits the index names. Whether any item needs
more than this notice is counsel's question 6.]

# Cookies and what we keep on your device

## Short version

kaleem uses no analytics cookies and no advertising cookies. [D:dec-cookies]

What it does keep on your device is what you need to be signed in, to stay safe from forged
requests, and to remember the choices you make: your language, your theme, which camera you
used and how you like a call laid out. A lesson's schedule can also be saved on the device
for a short time so you can open the app without a connection. [A:ADR-0065] [C:backend/config/settings/base.py]

Fonts are part of the site itself, so opening a page sends no request to a font service.
[C:dashboard/package.json] [C:marketing/package.json]

## Cookies

| Name | Set by | What it is for | Lifetime | Notes |
| --- | --- | --- | --- | --- |
| the session cookie: `kaleem_sessionid` in production, `sessionid` on the staging copy | the kaleem API, when you sign in | keeps you signed in | until you sign out or it expires; the session lasts the default two weeks | cannot be read by page scripts, sent only over HTTPS, shared by the app and API addresses under one parent domain [C:backend/config/settings/base.py] [C:backend/config/settings/production.py] [C:infra/.env.production.example] |
| the CSRF cookie: `kaleem_csrftoken` in production, `csrftoken` on the staging copy | the kaleem API | proves a request that changes something came from the kaleem page you are on | Django's default, one year | readable by the page, which sends it back in a header; sent only over HTTPS [C:backend/config/settings/base.py] [C:backend/config/settings/production.py] [C:infra/.env.production.example] |
| `kaleem_locale` | the marketing site, in your browser, only after you tap the language switch to Arabic | remembers your language so the site opens in it | one year | holds only `ar`; choosing English deletes it; it stays on the marketing site's own address and does not reach the app [C:marketing/src/lib/locale.ts] |

[note: the session and CSRF cookies are, on the draft's reading, strictly necessary. The
language cookie is a choice you make. Both readings are for counsel (question 6).]

## Storage in your browser

These are written by the dashboard in your browser; nothing in the code sends them to a
server. [C:dashboard/src/lib/theme.tsx] [C:dashboard/src/features/call/deviceStorage.ts]

| Name | Where | What it is for | Lifetime |
| --- | --- | --- | --- |
| `kaleem-theme` | local storage | your light or dark choice | until you clear it [C:dashboard/src/lib/theme.tsx] |
| `kaleem-locale` | local storage | the language you chose | until you clear it [C:dashboard/src/lib/locale-choice.ts] |
| `kaleem.call.layout` and `kaleem.call.spotlight` | local storage | how you arranged the video call | until you clear it [C:dashboard/src/features/call/useCallLayout.ts] |
| `kaleem.call.cameraId` and `kaleem.call.microphoneId` | local storage | which camera and microphone you used last | until you clear it [C:dashboard/src/features/call/deviceStorage.ts] |
| `kaleem-chunk-reload-at` | session storage | stops a page that failed to load an update from reloading in a loop | until you close the tab [C:dashboard/src/lib/chunk-reload.ts] |

## The app's saved copy

The dashboard installs a small helper (a service worker) so it can open without a
connection. It keeps three caches: `kaleem-shell-<build id>` (the app's own files),
`kaleem-fonts-v1` (its fonts) and `kaleem-offline-v1`. The last holds one record: your
upcoming lessons within the next 14 days, each with its time, length, status, the subject
and the teacher's and student's names, plus your own account number and name, which view you use, and when it was saved, and nothing else the server sends. It is saved only
while you are signed in, it is deleted when you sign out and when the session ends, and
nothing the server says is cached by the helper. [A:ADR-0065] [C:dashboard/src/lib/offline/schedule.ts]

The copy is not encrypted; your device's own protection applies. [A:ADR-0065]

## Camera and microphone

The browser asks your permission before a lesson uses your camera or microphone, and the
lesson lobby does not ask until you tap. The permission is the browser's, not a cookie of
ours. [C:dashboard/src/features/call/Lobby.tsx]

## The teacher-application form

The page where someone applies to teach loads a check from Cloudflare (Turnstile) so
automated form-filling is turned away. It is loaded only on that page.
[C:dashboard/src/features/teacher-application/components/CaptchaWidget.tsx]
[note: what Turnstile stores on a visitor's device is for counsel to confirm (question 6),
and the notice then names it.]

## How to remove these

You can delete cookies and site data in your browser's settings; signing out deletes the
saved schedule. Without the session cookie you are signed out; without the language or
theme entries the app falls back to its defaults. [P:ordinary browser behaviour; no claim about the system]
