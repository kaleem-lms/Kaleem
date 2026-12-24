#!/usr/bin/env bash
# Tests for upload-sourcemaps.sh. `docker` is a stub on PATH that records its arguments and
# answers from STUB_* variables; nothing is built, started or sent.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/upload-sourcemaps.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail=0

mkdir -p "$work/bin"
cat >"$work/bin/docker" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STUB_DIR/argv"
case "$1" in
buildx) exit "${STUB_BUILD_EXIT:-0}" ;;
run)
	# The token reaches the container through the environment, by name.
	printf '%s' "${SENTRY_AUTH_TOKEN:-}" >"$STUB_DIR/token"
	printf '%s' "${SENTRY_URL:-}" >"$STUB_DIR/url"
	if [ -n "${STUB_RUN_HANGS:-}" ]; then
		# A client that does not end when asked to. One process, as docker's is: `exec`
		# keeps the ignored signal, and some versions of timeout kill only their child.
		trap '' TERM
		exec sleep 60
	fi
	exit "${STUB_RUN_EXIT:-0}"
	;;
esac
STUB
chmod +x "$work/bin/docker"

TOKEN='sentinel-upload-token'
URL='https://tracker.invalid'

# run <VAR=value>...: the script with exactly these variables, a fresh record of docker calls.
run() {
	STUB_DIR="$(mktemp -d "$work/case.XXXXXX")"
	: >"$STUB_DIR/argv"
	rc=0
	out="$(env -i PATH="$work/bin:$PATH" STUB_DIR="$STUB_DIR" RUNNER_TEMP="$work" "$@" bash "$script" abc1234 2>&1)" || rc=$?
}

ok() { echo "ok:   $1"; }
bad() {
	echo "FAIL: $1"
	echo "    rc=$rc"
	printf '%s\n' "$out" | sed 's/^/    /'
	sed 's/^/    docker /' "$STUB_DIR/argv"
	fail=1
}

for unset_case in "" "TRACKER_URL=$URL" "TRACKER_UPLOAD_TOKEN=$TOKEN" "TRACKER_URL= TRACKER_UPLOAD_TOKEN="; do
	# shellcheck disable=SC2086  # each entry is a list of assignments
	run $unset_case
	if [ "$rc" = 0 ] && grep -q 'not configured' <<<"$out" && [ ! -s "$STUB_DIR/argv" ]; then
		ok "skips with a message and no docker call when a secret is unset (${unset_case%%=*})"
	else
		bad "unset secrets: ${unset_case%%=*}"
	fi
done

run TRACKER_URL="$URL" TRACKER_UPLOAD_TOKEN="$TOKEN"
if [ "$rc" = 0 ] && ! grep -q '::warning::' <<<"$out" &&
	grep -q -- '^buildx build .*--target sourcemaps .*--output type=local,dest=' "$STUB_DIR/argv" &&
	grep -q -- '^run --rm --init ' "$STUB_DIR/argv" &&
	grep -q -- 'getsentry/sentry-cli:4\.9\.0@sha256:[0-9a-f]\{64\} sourcemap upload kaleem/staging-dashboard /maps/assets --release abc1234 --url-prefix ~/assets/ --no-rewrite --no-wait$' "$STUB_DIR/argv" &&
	grep -q -- '-e SENTRY_CLI_NO_TELEMETRY=1 .*-e DO_NOT_TRACK=1' "$STUB_DIR/argv" &&
	[ "$(cat "$STUB_DIR/token")" = "$TOKEN" ] && [ "$(cat "$STUB_DIR/url")" = "$URL" ]; then
	ok "exports the maps and uploads them for the release, without rewriting"
else
	bad "a configured upload"
fi
if grep -qF -e "$TOKEN" -e "$URL" "$STUB_DIR/argv" || grep -qF "$TOKEN" <<<"$out"; then
	bad "the token and the address are on no command line and in no output"
else
	ok "the token and the address are on no command line and in no output"
fi

run TRACKER_URL="$URL" TRACKER_UPLOAD_TOKEN="$TOKEN" STUB_BUILD_EXIT=1
if [ "$rc" = 0 ] && grep -q '^::warning::' <<<"$out" && ! grep -q '^run ' "$STUB_DIR/argv"; then
	ok "a failed export warns, uploads nothing and exits 0"
else
	bad "a failed export"
fi

run TRACKER_URL="$URL" TRACKER_UPLOAD_TOKEN="$TOKEN" STUB_RUN_EXIT=1
if [ "$rc" = 0 ] && grep -q '^::warning::' <<<"$out"; then
	ok "a failed upload warns and exits 0"
else
	bad "a failed upload"
fi

SECONDS=0
run TRACKER_URL="$URL" TRACKER_UPLOAD_TOKEN="$TOKEN" UPLOAD_TIMEOUT=1 STUB_RUN_HANGS=1
if [ "$rc" = 0 ] && grep -q '^::warning::' <<<"$out" && [ "$SECONDS" -lt 30 ]; then
	ok "an upload that hangs and ignores the stop signal is killed, warns and exits 0"
else
	bad "a hanging upload (${SECONDS} s)"
fi

exit "$fail"
