#!/usr/bin/env bash
# Tests for check-backend-image.sh. Small fixture images are built on python's slim image:
# one that keeps every rule, and one per rule that breaks it.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
check="$here/check-backend-image.sh"
tags=()
cleanup() {
	[ "${#tags[@]}" -eq 0 ] || docker image rm "${tags[@]}" >/dev/null 2>&1 || true
}
trap cleanup EXIT
fail=0

build() { # <name>: build the Dockerfile on stdin and leave its tag in $tag
	tag="kaleem-image-check-fixture:$1-$$"
	docker build -q -t "$tag" - >/dev/null
	tags+=("$tag")
}

# fixture <name> <Dockerfile line that breaks one rule>: the line runs as root on top of
# the good image, which is then switched back to the unprivileged user.
fixture() {
	build "$1" <<EOF
FROM $good
USER root
$2
USER app
EOF
}

expect() { # <name> <want rc> <needle> <image>
	local name="$1" want="$2" needle="$3" image="$4" out rc=0
	out="$("$check" "$image" 2>&1)" || rc=$?
	if [ "$rc" -ne "$want" ]; then
		echo "FAIL: $name -- want rc=$want, got rc=$rc"
		echo "    ${out//$'\n'/$'\n'    }"
		fail=1
	elif ! grep -qF -- "$needle" <<<"$out"; then
		echo "FAIL: $name -- output lacks: $needle"
		echo "    ${out//$'\n'/$'\n'    }"
		fail=1
	else
		echo "ok:   $name"
	fi
}

build good <<'EOF'
FROM python:3.13-slim
WORKDIR /app
RUN groupadd -g 10001 app && useradd -u 10001 -g app -m app \
    && mkdir -p signaling staticfiles/admin kaleem/identity/locale/ar/LC_MESSAGES \
    && echo 'print("a" * 64)' > signaling/fingerprint.py \
    && touch signaling/__init__.py staticfiles/admin/base.css \
    && touch kaleem/identity/locale/ar/LC_MESSAGES/django.mo
USER app
EOF
good="$tag"
expect "an image that keeps every rule passes" 0 "OK:" "$good"

build root <<EOF
FROM $good
USER root
EOF
expect "an image that runs as root fails" 1 "runs as uid 0" "$tag"

fixture writable 'RUN chown app /app/signaling/fingerprint.py'
expect "code the user can change fails" 1 "can be changed" "$tag"

fixture unreadable 'RUN chmod 600 /app/signaling/__init__.py'
expect "code the user cannot read fails" 1 "cannot be read" "$tag"

fixture nohome 'RUN chown root /home/app && chmod 755 /home/app'
expect "a home the user cannot write fails" 1 "home directory" "$tag"

fixture notmp 'RUN chmod 755 /tmp'
expect "a /tmp the user cannot write fails" 1 "/tmp is not writable" "$tag"

fixture nostatic 'RUN rm -r staticfiles/admin'
expect "no collected static files fails" 1 "no collected static files" "$tag"

fixture nocatalog 'RUN rm kaleem/identity/locale/ar/LC_MESSAGES/django.mo'
expect "no compiled Arabic catalog fails" 1 "no compiled Arabic catalog" "$tag"

fixture nofingerprint 'RUN echo "raise SystemExit(1)" > signaling/fingerprint.py'
expect "a fingerprint that does not run fails" 1 "fingerprint" "$tag"

exit "$fail"
