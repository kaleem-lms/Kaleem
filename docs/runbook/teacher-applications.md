# Teacher applications runbook

Spec: `docs/superpowers/specs/2026-11-22-adm-teacher-application-design.md`. Architecture:
`docs/architecture/curriculum.md` (teacher applications) and `docs/architecture/platform.md`
(the security check).

## What staff see, and where

`/staff/applications` lists applications by status (Pending by default). Each application's page
shows everything held: details, subjects, the video link, the answers under the labels the
applicant saw, and the files (downloaded through a link that works for five minutes). Every
read of an application is recorded in the staff-read log (ADR-0069). `/staff/application-questions`
edits the questions asked of everyone.

## An applicant asks for their data, or to withdraw

Someone who applied and has **no account** is outside the account export and erase tools, so
staff answer by hand. Ask them to write from the address they applied with.

- **Export.** Open the application and send them what the page shows: details, subjects, link,
  answers and the names of their files. Download the files from the page if they want copies.
- **Erase or withdraw.** Open the application and press Erase (pending or rejected only). It
  deletes the application, its answers, its stored files and the staff-read rows that name it at
  once, and it cannot be undone. Write back that it is done.
- **An approved applicant** has an account: their own data export and account deletion cover
  the application, and Erase refuses with a conflict. If they ask by email, send them to those.

## How long applications are kept

Rejected: 6 months after the decision. Pending: 12 months after submission. Withdrawn: erased on
request. Approved: for the teacher account's lifetime. The purge task
(`curriculum.tasks.purge_expired_teacher_applications`) applies this daily at 04:47 UTC (beat
entry `curriculum-purge-expired-teacher-applications`, since meta #366 on 2026-12-15).

## Someone cannot complete the security check

The form offers an email address (the support address) beside the check. Staff then add the
teacher by hand from Teachers (onboarding) once they have the CV. The check needs
`DJANGO_TURNSTILE_SITE_KEY` and `DJANGO_TURNSTILE_SECRET_KEY` on the VPS; without both the form
runs behind the other protections (throttles, honeypot, upload checks) and startup logs one
WARNING naming the missing variables.
