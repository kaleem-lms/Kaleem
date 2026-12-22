#!/usr/bin/env bash
# Tests for check-client-address-chain.sh. The checker starts a real Traefik between two
# containers on a private network, so this needs a Docker daemon. Each failing fixture is the
# good one with exactly one thing changed, so a checker that stopped looking at that one
# thing would pass it.
# shellcheck disable=SC2016  # the flags carry compose's own ${...}, which must not expand here
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
check="$here/check-client-address-chain.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail=0

trusted='--entrypoints.websecure.forwardedHeaders.trustedIPs=${TRUSTED_PROXY_IPS:-}'
base_flags=(
	'--entrypoints.web.address=:80'
	'--entrypoints.websecure.address=:443'
	"$trusted"
	'--certificatesresolvers.letsencrypt.acme.email=${ACME_EMAIL:?ACME_EMAIL is required}'
	'--log.format=json'
)

fixture() { # <path> <flag to remove, or -> <flag to add, or ->
	local path="$1" remove="$2" add="$3" f
	{
		echo "services:"
		echo "  traefik:"
		echo "    image: traefik:v3"
		echo "    command:"
		for f in "${base_flags[@]}"; do
			if [ "$remove" != "-" ] && [[ "$f" == "$remove"* ]]; then continue; fi
			printf '      - %s\n' "$f"
		done
		if [ "$add" != "-" ]; then printf '      - %s\n' "$add"; fi
	} >"$path"
}

expect() { # <name> <want rc> <needle|-> cmd...
	local name="$1" want="$2" needle="$3"
	shift 3
	local out rc=0
	out="$("$@" 2>&1)" || rc=$?
	if [ "$rc" -ne "$want" ]; then
		echo "FAIL: $name -- want rc=$want, got rc=$rc"
		echo "${out//$'\n'/$'\n'    }"
		fail=1
	elif [ "$needle" != "-" ] && ! grep -qF -- "$needle" <<<"$out"; then
		echo "FAIL: $name -- output lacks: $needle"
		echo "${out//$'\n'/$'\n'    }"
		fail=1
	else
		echo "ok:   $name"
	fi
}

fixture "$work/good.yml" - -
expect "the gateway flags give both chain shapes" 0 "OK:" "$check" "$work/good.yml"

fixture "$work/no-trusted.yml" "${trusted%%=*}" -
expect "without the flag a listed peer's chain is lost" 1 "with the peer listed" "$check" "$work/no-trusted.yml"

fixture "$work/insecure.yml" - '--entrypoints.websecure.forwardedHeaders.insecure=true'
expect "trusting every peer lets an unlisted one state the address" 1 "with no peer listed" "$check" "$work/insecure.yml"

fixture "$work/broken.yml" - '--entrypoints.websecure.forwardedHeaders.trustedIP=192.0.2.0/24'
expect "a gateway that does not start is a failure, not a pass" 1 "never answered" "$check" "$work/broken.yml"

expect "no compose file is a usage error" 2 "usage" "$check"
printf 'services:\n  web:\n    image: nginx:alpine\n' >"$work/none.yml"
expect "a compose file with no traefik service is an error" 2 "no traefik service" "$check" "$work/none.yml"

# Every run removes what it started, whichever way it ended.
left="$({ docker ps -a --format '{{.Names}}'; docker network ls --format '{{.Name}}'; } | grep -c '^kaleem-chain-check-' || true)"
expect "no container or network is left behind" 0 "-" test "$left" = 0

exit "$fail"
