#!/usr/bin/env bash
# The one total request size limit at the gateway, on a real Traefik.
#
#   check-request-limit.sh <compose-file>
#
# Both colours of the API carry a `buffering` middleware with the same limit, above the
# largest request the API itself accepts, so the API's own readable refusals answer first.
# The payment webhook has its own router without it, and the lesson socket, the chat relay
# and Flower are untouched.
#
# The labels are read from the compose file, checked, and then given to stand-in containers
# that a real Traefik discovers through Docker, on a private network with nothing published.
# Only their `tls.certresolver` labels are left out: there is no certificate authority here.
# Needs a Docker daemon whose socket is /var/run/docker.sock.
#
# Exit codes: 0 as expected   1 something is not   2 could not run the check
set -euo pipefail

if [ "$#" -ne 1 ]; then
	echo "usage: $0 <compose-file>" >&2
	exit 2
fi
file="$1"
[ -f "$file" ] || { echo "no such file: $file" >&2; exit 2; }

# What the API accepts at most: a teacher application (curriculum's MAX_BODY_BYTES, 85 MiB).
api_accepts=89128960
webhook_path=/api/v1/billing/webhook/
server_image='python:3.13-slim'

tmp="$(mktemp -d)"
net="kaleem-limit-check-$$"
gateway="$net-gateway"
client="$net-client"
cleanup() {
	docker ps -aq --filter "label=kaleem.check=$net" | xargs -r docker rm -f >/dev/null 2>&1 || true
	docker network rm "$net" >/dev/null 2>&1 || true
	rm -rf "$tmp"
}
trap cleanup EXIT

# Resolve a copy beside an empty `.env.production` (the real one exists only on the VPS),
# with a placeholder for every variable the file names.
cp "$file" "$tmp/docker-compose.yml"
: >"$tmp/.env.production"
env_args=()
# shellcheck disable=SC2016  # the patterns match compose's own ${...}, not shell's
for v in $({ grep -o '\${[A-Za-z_][A-Za-z_0-9]*' "$file" || true; } | sed 's/^\${//' | sort -u); do
	case "$v" in
		*_DOMAIN) value="$(tr 'A-Z_' 'a-z-' <<<"$v").check.invalid" ;;
		*) value=placeholder ;;
	esac
	env_args+=("$v=$value")
done
json="$(env "${env_args[@]}" docker compose -f "$tmp/docker-compose.yml" --profile blue --profile green \
	config --format json 2>"$tmp/err")" || {
	echo "docker compose could not resolve $file:" >&2
	cat "$tmp/err" >&2
	exit 2
}
image="$(jq -r '.services.traefik.image // empty' <<<"$json")"
[ -n "$image" ] || { echo "no traefik service (with an image) in $file" >&2; exit 2; }

rc=0
bad() {
	echo "FAIL: $*"
	rc=1
}
label() { # <service> <label key>: its value, or nothing
	jq -r --arg s "$1" --arg k "$2" '.services[$s].labels[$k] // empty' <<<"$json"
}

# --- the labels ---------------------------------------------------------------------------

declare -A limits=()
for colour in blue green; do
	svc="django-$colour"
	[ "$(jq -r --arg s "$svc" '.services | has($s)' <<<"$json")" = true ] || { echo "no $svc service in $file" >&2; exit 2; }
	for name in $(label "$svc" "traefik.http.routers.$svc.middlewares" | tr ',' ' '); do
		limit="$(label "$svc" "traefik.http.middlewares.$name.buffering.maxRequestBodyBytes")"
		[ -z "$limit" ] || limits[$colour]="$limit"
	done
	if [ -z "${limits[$colour]:-}" ]; then
		bad "$svc has no request size limit on its router"
	elif [ "${limits[$colour]}" -le "$api_accepts" ]; then
		bad "$svc's limit ${limits[$colour]} is not above the $api_accepts bytes the API accepts"
	fi
	[ -n "$(label "$svc" "traefik.http.routers.$svc-webhook.rule")" ] \
		|| bad "$svc has no webhook router of its own"
	[ -z "$(label "$svc" "traefik.http.routers.$svc-webhook.middlewares")" ] \
		|| bad "$svc's webhook router has a middleware"
done
if [ -n "${limits[blue]:-}" ] && [ -n "${limits[green]:-}" ] && [ "${limits[blue]}" != "${limits[green]}" ]; then
	bad "the colours' limits differ: ${limits[blue]} and ${limits[green]}"
fi

# Every middleware anywhere in the file that limits a body; no socket or Flower router may
# name one, and those services may define none.
buffering="$(jq -r '[.services[].labels // {} | keys[]
	| capture("^traefik\\.http\\.middlewares\\.(?<name>[^.]+)\\.buffering\\.") | .name] | unique | .[]' <<<"$json")"
for svc in signaling inbox flower; do
	while IFS='=' read -r key value; do
		case "$key" in
			traefik.http.middlewares.*.buffering.*) bad "$svc defines a request size limit" ;;
			traefik.http.routers.*.middlewares)
				for name in ${value//,/ }; do
					! grep -qxF -- "${name%@docker}" <<<"$buffering" || bad "$svc's router has the request size limit"
				done
				;;
		esac
	done < <(jq -r --arg s "$svc" '.services[$s].labels // {} | to_entries[] | "\(.key)=\(.value)"' <<<"$json")
done

[ "$rc" -eq 0 ] || exit "$rc"

# --- the running gateway ------------------------------------------------------------------

# The API's stand-in: reads the whole body, declared or chunked, and says how long it was.
server='
import http.server


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def take(self, left):
        while left:
            got = self.rfile.read(min(left, 65536))
            if not got:
                raise ConnectionError
            left -= len(got)

    def do_POST(self):
        total = 0
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            while size := int(self.rfile.readline().split(b";")[0], 16):
                self.take(size)
                total += size
                self.rfile.read(2)
            self.rfile.readline()
        else:
            total = int(self.headers.get("Content-Length", 0))
            self.take(total)
        body = f"bytes={total}".encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


http.server.ThreadingHTTPServer(("", 8000), Handler).serve_forever()
'
# The caller: <gateway> <host> <path> <bytes> <declared|chunked>.
caller='
import http.client
import ssl
import sys

gateway, host, path, size, mode = sys.argv[1:]
size = int(size)


def body():
    chunk, left = b"x" * 65536, size
    while left:
        piece = chunk[:left]
        left -= len(piece)
        yield piece


headers = {"Host": host, "Content-Type": "application/octet-stream"}
if mode == "declared":
    headers["Content-Length"] = str(size)
connection = http.client.HTTPSConnection(
    gateway, 443, context=ssl._create_unverified_context(), timeout=60
)
try:
    try:
        connection.request("POST", path, body=body(), headers=headers)
    except (BrokenPipeError, ConnectionResetError, ssl.SSLError):
        pass  # refused while still sending; the answer may still be readable
    response = connection.getresponse()
    print(response.status, response.read().decode(errors="replace")[:60])
except (http.client.HTTPException, OSError) as error:
    print("closed", type(error).__name__)
'

docker network create --internal --label "kaleem.check=$net" "$net" >/dev/null || { echo "could not create a network" >&2; exit 2; }
docker run -d --network "$net" --label "kaleem.check=$net" --name "$client" "$server_image" sleep 900 >/dev/null \
	|| { echo "could not start the client container" >&2; exit 2; }
# Only containers of this run are read: whatever else the daemon runs is none of its business.
docker run -d --network "$net" --label "kaleem.check=$net" --name "$gateway" \
	-v /var/run/docker.sock:/var/run/docker.sock:ro "$image" \
	--entrypoints.websecure.address=:443 --entrypoints.websecure.http.tls=true \
	--providers.docker=true --providers.docker.exposedbydefault=false \
	"--providers.docker.constraints=Label(\`kaleem.check\`,\`$net\`)" \
	"--providers.docker.network=$net" --log.level=ERROR >/dev/null \
	|| { echo "could not start the gateway" >&2; exit 2; }

api_host="api-domain.check.invalid"

# start_colour <blue|green>: a stand-in carrying that service's labels.
start_colour() {
	local colour="$1" line
	local -a args=()
	while IFS= read -r line; do args+=(--label "$line"); done < <(jq -r --arg s "django-$colour" \
		'.services[$s].labels | to_entries[] | select(.key | endswith(".tls.certresolver") | not)
		| "\(.key)=\(.value)"' <<<"$json")
	docker run -d --network "$net" --label "kaleem.check=$net" "${args[@]}" \
		--name "$net-$colour" "$server_image" python -c "$server" >/dev/null \
		|| { echo "could not start the $colour stand-in" >&2; exit 2; }
}

send() { # <path> <bytes> <declared|chunked>
	docker exec -i "$client" python - "$gateway" "$api_host" "$1" "$2" "$3" <<<"$caller"
}

wait_for_route() {
	local _
	for _ in $(seq 1 60); do
		case "$(send /health/ 1 declared)" in "200 "*) return 0 ;; esac
		sleep 0.5
	done
	echo "FAIL: the gateway never routed to the stand-in:"
	docker logs "$gateway" 2>&1 | tail -n 10 | sed 's/^/    /'
	exit 1
}

for colour in blue green; do
	start_colour "$colour"
	wait_for_route
	over=$((limits[$colour] + 1))
	for mode in declared chunked; do
		reply="$(send /api/v1/ "$api_accepts" "$mode")"
		[ "$reply" = "200 bytes=$api_accepts" ] \
			|| bad "$colour, $mode length: a request the API accepts got \"$reply\""
		reply="$(send /api/v1/ "$over" "$mode")"
		case "$reply" in
			"413 "* | "closed "*) ;;
			*) bad "$colour, $mode length: one byte over the limit got \"$reply\"" ;;
		esac
		reply="$(send "$webhook_path" "$over" "$mode")"
		[ "$reply" = "200 bytes=$over" ] || bad "$colour, $mode length: the webhook is limited: \"$reply\""
	done
	docker rm -f "$net-$colour" >/dev/null
done

# A deploy runs both colours side by side for a while: they must load together.
start_colour blue
start_colour green
wait_for_route
sleep 2
errors="$(docker logs "$gateway" 2>&1 | grep -E '(^| )ERR |level=error|"level":"error"' || true)"
[ -z "$errors" ] || bad "with both colours up the gateway logged: $(head -n 3 <<<"$errors")"

if [ "$rc" -eq 0 ]; then
	echo "OK: ${limits[blue]} bytes on the API of both colours, none on the webhook or the sockets"
fi
exit "$rc"
