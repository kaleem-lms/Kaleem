# Runbook: the second step for staff sign-in

Every staff account (`is_staff` or `is_superuser`) signs in with a password and a code from an
authenticator app, or a one-time backup code (ADR-0084). The dashboard and the Django admin both
ask. There is no way to turn it off for an account.

Run the commands inside the live backend container:
`docker exec -it <backend container> python manage.py staff_second_step <action>`.
`enrol` is run without `-it` (see "Staging checks").

## Commands

| Action | Does |
| --- | --- |
| `status` | Lists staff accounts: device set, backup codes left, address verified. Prints no secret |
| `reset EMAIL --by STAFF_EMAIL --reason R` | Removes the device and codes, ends that person's sessions, records it, emails them. `R` is `lost_phone`, `new_phone`, `suspected_misuse` or `staging_check` |
| `prepare EMAIL --by STAFF_EMAIL` | Records a staff account's address as verified, so it can sign in and set up |
| `enrol EMAIL` | Staging only. Gives a staff account with no device a new random key and prints it once |

`--by` is your own staff address. It is recorded with the action.

## A new staff member

1. Create the account or set `is_staff` on an existing one. If they are signed in at that
   moment, their next request signs them out.
2. They sign in to the dashboard with their password, scan the QR code (or type the key) with an
   authenticator app, type the first code, and save the ten backup codes.
3. Run `status` to confirm `device=yes`.

The Django admin asks for a code and cannot set a device up: the dashboard comes first.

## An account made with `createsuperuser`

It has no verified address, so sign-in refuses it. Run `prepare EMAIL --by STAFF_EMAIL`, then
sign in to the dashboard. For the very first superuser, `--by` is that same address.

## Losing the phone

With a backup code: sign in with it, open Account, "Replace device", and use a second backup
code as the current code.

With no backup code left, an operator resets the device. **Before running `reset`, confirm who
is asking** through a channel you already trust for that person (in person, a live video call
where you recognise them, or a phone number you already hold). An email or a chat message alone
is not enough. Then:

```
python manage.py staff_second_step reset person@example.com --by you@example.com --reason lost_phone
```

Their next sign-in is a first time again. If you suspect misuse, use
`--reason suspected_misuse` and also have them change their password.

## Someone who stops being staff

Their device is no longer asked for. Remove it with `reset`.

## Rotating `SECRET_KEY`

Device keys are encrypted with a key derived from `SECRET_KEY`. Before changing it, add the old
value to `DJANGO_SECRET_KEY_FALLBACKS` (comma separated) in the same deploy that sets the new
`DJANGO_SECRET_KEY`. Old values stay readable while the old key is listed. A device is written
under the new key only when it is replaced, so keep the old key listed until every staff member
has replaced theirs, or reset them. Without the fallback every device is unreadable: sign-in
refuses, the log says `identity.second_step.secret_unreadable`, and `reset` is the way back.

If the key is being changed because it may have been exposed, do **not** list it as a fallback:
Django would go on accepting it for sessions and links too. Change it, then `reset` each staff
device; everyone signs in again.

## After the release that introduces it

1. `status`.
2. `prepare` any staff account whose address shows `verified=no`.
3. Tell each staff member they will be signed out once and asked to set up an authenticator app.
4. One person scans the QR code with a real app (CI computes codes and scans nothing).

## Staging checks

The staff-check account is enabled only during a check. After enabling it, run `enrol` with its
output written to a private file (mode 600), and compute codes from that key:

`docker exec <backend container> python manage.py staff_second_step enrol EMAIL > <private file>`

No `-t`: a terminal mixes log lines into the output, and the file must hold the key alone. Before disabling
it, run `reset ... --reason staging_check`.

## Trouble

| What you see | Cause and fix |
| --- | --- |
| "That code is not right" for a fresh code | The phone's or the server's clock is off by more than 30 seconds. Set the clock to automatic; a backup code still works |
| "Too many attempts" | Five wrong codes in 15 minutes. Wait |
| 503 `rate_limit_unavailable` | The cache is away, so no code is checked. See `docs/runbook/incidents.md` |
