#!/usr/bin/env bash
# check-backend-image.sh <image>: the built production backend image runs as an
# unprivileged user that can read its code and cannot change it, can write where its
# libraries write, and holds what the build is meant to leave in it. A few seconds, no
# network, nothing started beyond one shell.
set -euo pipefail

image="${1:?usage: check-backend-image.sh <image>}"

# shellcheck disable=SC2016  # the script expands inside the container, not here
exec docker run --rm --network none --entrypoint sh "$image" -c '
	fail=0
	bad() {
		echo "FAIL: $*"
		fail=1
	}
	uid="$(id -u)" gid="$(id -g)"
	[ "$uid" = 10001 ] || bad "runs as uid $uid, want 10001"
	[ "$gid" = 10001 ] || bad "runs as gid $gid, want 10001"

	found="$(find /app -writable -print 2>/dev/null | head -n 3)"
	[ -z "$found" ] || bad "code under /app can be changed by the running user: $found"
	found="$(find /app ! -readable -print 2>/dev/null | head -n 3)"
	[ -z "$found" ] || bad "code under /app cannot be read by the running user: $found"

	{ [ -n "${HOME:-}" ] && [ -d "$HOME" ] && [ -w "$HOME" ]; } \
		|| bad "the home directory ${HOME:-(unset)} is not writable"
	[ -w /tmp ] || bad "/tmp is not writable"

	[ -n "$(find /app/staticfiles -type f -print 2>/dev/null | head -n 1)" ] \
		|| bad "no collected static files in /app/staticfiles"
	[ -n "$(find /app -path "*/locale/ar/LC_MESSAGES/*.mo" -print 2>/dev/null | head -n 1)" ] \
		|| bad "no compiled Arabic catalog"

	print="$(cd /app && python -m signaling.fingerprint 2>/dev/null)" || print=""
	printf "%s\n" "$print" | grep -Eqx "[0-9a-f]{64}" \
		|| bad "signaling.fingerprint did not print a 64-character hex value"

	[ "$fail" = 0 ] && echo "OK: unprivileged, read-only code, static files, catalogs, fingerprint"
	exit "$fail"
'
