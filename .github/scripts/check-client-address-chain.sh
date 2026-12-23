#!/usr/bin/env bash
# The forwarded chain the API sees behind the gateway, on a real Traefik (ADR-0080).
#
#   check-client-address-chain.sh <compose-file>
#
# The API takes a request's client address from a fixed place in X-Forwarded-For, so the shape
# of that chain is part of the contract, and the image tag it depends on floats. This starts
# the real image on the compose file's own `command:` flags, plus a file provider that routes
# `websecure` to an echo container, on a private network with nothing published. A client
# container then sends a request that already carries a forwarded chain, twice:
#
#   no peer listed      the echo sees one entry, the client's own address
#   the client listed   it sees what was sent, then the client's address: a listed peer is a
#                       trusted proxy, and the entry it vouches for is second from the end
#
# Every address sent is from a documentation range. Every `${VAR:?...}` gets a dummy value,
# so the check needs no secrets.
#
# Exit codes: 0 both shapes are as expected   1 one is not   2 could not run the check
set -euo pipefail

if [ "$#" -ne 1 ]; then
	echo "usage: $0 <compose-file>" >&2
	exit 2
fi
file="$1"
[ -f "$file" ] || { echo "no such file: $file" >&2; exit 2; }

echo_image='traefik/whoami:v1.11.0@sha256:200689790a0a0ea48ca45992e0450bc26ccab5307375b41c84dfc4f2475937ab'
sent='198.51.100.9, 203.0.113.7'

vars="$({ grep -o '\${[A-Za-z_][A-Za-z_0-9]*:?' "$file" || true; } | sed 's/^\${//; s/:?$//' | sort -u)"
env_args=()
for v in $vars; do env_args+=("$v=dummy"); done
env_args+=("ACME_EMAIL=probe@example.invalid")

tmp="$(mktemp -d)"
net="kaleem-chain-check-$$"
gateway="$net-gateway"
echoer="$net-echo"
client="$net-client"
cleanup() {
	docker rm -f "$gateway" "$echoer" "$client" >/dev/null 2>&1 || true
	docker network rm "$net" >/dev/null 2>&1 || true
	rm -rf "$tmp"
}
trap cleanup EXIT

# The file names `env_file: .env.production`, which exists only on the VPS and must never be
# in a checkout. Resolve a copy beside an empty one, in a scratch directory.
cp "$file" "$tmp/docker-compose.yml"
: >"$tmp/.env.production"

# resolve TRUSTED: sets `image` and `flags` as compose would for that TRUSTED_PROXY_IPS.
image=""
flags=()
resolve() {
	local json
	json="$(env "${env_args[@]}" "TRUSTED_PROXY_IPS=$1" docker compose -f "$tmp/docker-compose.yml" config --format json 2>"$tmp/err")" || {
		echo "docker compose could not resolve $file:" >&2
		cat "$tmp/err" >&2
		exit 2
	}
	image="$(jq -r '.services.traefik.image // empty' <<<"$json")"
	[ -n "$image" ] || { echo "no traefik service (with an image) in $file" >&2; exit 2; }
	mapfile -t flags < <(jq -r '.services.traefik.command // [] | .[]' <<<"$json")
}

cat >"$tmp/dynamic.yml" <<YAML
http:
  routers:
    echo:
      rule: PathPrefix(\`/\`)
      entryPoints: [websecure]
      tls: {}
      service: echo
  services:
    echo:
      loadBalancer:
        servers:
          - url: http://$echoer:80
YAML

resolve ""
# --internal: the three containers reach each other and nothing else.
docker network create --internal "$net" >/dev/null || { echo "could not create a network" >&2; exit 2; }
docker run -d --network "$net" --name "$echoer" "$echo_image" >/dev/null || { echo "could not start the echo container" >&2; exit 2; }
# The client is the same image as the gateway, for its wget; it only waits to be exec'd into.
docker run -d --network "$net" --name "$client" --entrypoint sleep "$image" 600 >/dev/null || { echo "could not start the client container" >&2; exit 2; }
client_ip="$(docker inspect -f "{{(index .NetworkSettings.Networks \"$net\").IPAddress}}" "$client")"
[ -n "$client_ip" ] || { echo "the client container has no address" >&2; exit 2; }

rc=0
# run_case <label> <TRUSTED_PROXY_IPS> <X-Forwarded-For the echo must see>
run_case() {
	local label="$1" want="$3" reply="" seen
	resolve "$2"
	docker rm -f "$gateway" >/dev/null 2>&1 || true
	docker create --network "$net" --name "$gateway" "$image" "${flags[@]}" --providers.file.filename=/dynamic.yml >/dev/null
	docker cp "$tmp/dynamic.yml" "$gateway:/dynamic.yml" >/dev/null
	docker start "$gateway" >/dev/null
	for _ in $(seq 1 30); do
		reply="$(docker exec "$client" wget -qO- -T 5 --no-check-certificate \
			--header "X-Forwarded-For: $sent" "https://$gateway/" 2>/dev/null)" && break
		reply=""
		[ "$(docker inspect -f '{{.State.Running}}' "$gateway" 2>/dev/null || echo false)" = true ] || break
		sleep 0.5
	done
	if [ -z "$reply" ]; then
		echo "FAIL: $label: the gateway never answered:"
		docker logs "$gateway" 2>&1 | tail -n 5 | sed 's/^/    /'
		rc=1
		return 0
	fi
	seen="$(sed -n 's/^X-Forwarded-For: //p' <<<"$reply" | tr -d '\r')"
	if [ "$seen" != "$want" ]; then
		echo "FAIL: $label: the API would see X-Forwarded-For \"$seen\", want \"$want\""
		rc=1
	fi
}

run_case "with no peer listed" "" "$client_ip"
run_case "with the peer listed" "$client_ip/32" "$sent, $client_ip"

if [ "$rc" -eq 0 ]; then
	echo "OK: the forwarded chain has the expected shape with and without a trusted peer"
fi
exit "$rc"
