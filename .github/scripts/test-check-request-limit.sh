#!/usr/bin/env bash
# Tests for check-request-limit.sh. The checker starts a real Traefik on a private network,
# so this needs a Docker daemon. Each failing fixture is the good one with exactly one thing
# changed, so a checker that stopped looking at that one thing would pass it.
# shellcheck disable=SC2016  # the fixtures carry compose's own ${...}, which must not expand here
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
check="$here/check-request-limit.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail=0

colour() { # <blue|green> <limit>: one Django service's labels, as the production file has them
	local c="$1" limit="$2" router
	printf '  django-%s:\n    profiles: [%s]\n    image: nginx:alpine\n    labels:\n' "$c" "$c"
	printf '      - "traefik.enable=true"\n'
	for router in "django-$c" "django-$c-webhook"; do
		printf '      - "traefik.http.routers.%s.entrypoints=websecure"\n' "$router"
		printf '      - "traefik.http.routers.%s.tls.certresolver=letsencrypt"\n' "$router"
		printf '      - "traefik.http.routers.%s.service=django-%s"\n' "$router" "$c"
	done
	printf '      - "traefik.http.routers.django-%s.rule=Host(`${API_DOMAIN}`)"\n' "$c"
	printf '      - "traefik.http.routers.django-%s-webhook.rule=Host(`${API_DOMAIN}`) && Path(`/api/v1/billing/webhook/`)"\n' "$c"
	if [ "$limit" != "-" ]; then
		printf '      - "traefik.http.routers.django-%s.middlewares=django-%s-body"\n' "$c" "$c"
		printf '      - "traefik.http.middlewares.django-%s-body.buffering.maxRequestBodyBytes=%s"\n' "$c" "$limit"
	fi
	printf '      - "traefik.http.services.django-%s.loadbalancer.server.port=8000"\n' "$c"
}

relay() { # <name> <extra router label or ->
	printf '  %s:\n    image: nginx:alpine\n    labels:\n' "$1"
	printf '      - "traefik.enable=true"\n'
	printf '      - "traefik.http.routers.%s.rule=Host(`${WS_DOMAIN:?WS_DOMAIN is required}`)"\n' "$1"
	[ "$2" = "-" ] || printf '      - "%s"\n' "$2"
}

fixture() { # <path> <blue limit> <green limit> <signaling extra label>
	{
		echo "services:"
		printf '  traefik:\n    image: traefik:v3\n'
		colour blue "$2"
		colour green "$3"
		relay signaling "$4"
		relay inbox -
		relay flower -
	} >"$1"
}

expect() { # <name> <want rc> <needle> cmd...
	local name="$1" want="$2" needle="$3"
	shift 3
	local out rc=0
	out="$("$@" 2>&1)" || rc=$?
	if [ "$rc" -ne "$want" ]; then
		echo "FAIL: $name -- want rc=$want, got rc=$rc"
		echo "${out//$'\n'/$'\n'    }"
		fail=1
	elif ! grep -qF -- "$needle" <<<"$out"; then
		echo "FAIL: $name -- output lacks: $needle"
		echo "${out//$'\n'/$'\n'    }"
		fail=1
	else
		echo "ok:   $name"
	fi
}

limit=94371840

fixture "$work/good.yml" "$limit" "$limit" -
expect "the production shape limits the API and not the webhook" 0 "OK:" "$check" "$work/good.yml"

fixture "$work/one-colour.yml" "$limit" - -
expect "one colour without the middleware fails" 1 "django-green has no request size limit" "$check" "$work/one-colour.yml"

fixture "$work/low.yml" 52428800 52428800 -
expect "a limit under what the API accepts fails" 1 "not above" "$check" "$work/low.yml"

fixture "$work/uneven.yml" "$limit" 104857600 -
expect "colours that disagree fail" 1 "differ" "$check" "$work/uneven.yml"

fixture "$work/socket.yml" "$limit" "$limit" 'traefik.http.routers.signaling.middlewares=django-blue-body'
expect "the limit on the lesson socket fails" 1 "signaling" "$check" "$work/socket.yml"

fixture "$work/webhook.yml" "$limit" "$limit" -
sed -i 's|^\(.*routers.django-blue-webhook.service=django-blue"\)$|\1\n      - "traefik.http.routers.django-blue-webhook.middlewares=django-blue-body"|' "$work/webhook.yml"
expect "the limit on the payment webhook fails" 1 "webhook" "$check" "$work/webhook.yml"

# Only the running gateway can tell this one: every label is right, but a priority hands
# the webhook to the limited router.
fixture "$work/beaten.yml" "$limit" "$limit" -
sed -i 's#^\(.*routers.django-\(blue\|green\)-webhook.service=django-[a-z]*"\)$#\1\n      - "traefik.http.routers.django-\2-webhook.priority=1"#' "$work/beaten.yml"
[ "$(grep -c 'webhook.priority=1' "$work/beaten.yml")" = 2 ] || { echo "FAIL: the fixture was not made"; exit 1; }
expect "a webhook rule that does not win fails" 1 "the webhook is limited" "$check" "$work/beaten.yml"

exit "$fail"
