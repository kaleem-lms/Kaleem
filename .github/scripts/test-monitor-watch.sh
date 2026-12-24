#!/usr/bin/env bash
# Tests for monitor-watch.sh. curl is a stub: nothing is contacted.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
watch="${here}/monitor-watch.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
fail=0

# The stub answers one code per call from ${work}/codes (000 also fails the call), and complains
# about the address on stderr the way curl does.
mkdir -p "${work}/bin"
cat >"${work}/bin/curl" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${STUB_WORK}/calls"
code="$(head -1 "${STUB_WORK}/codes")"
sed -i 1d "${STUB_WORK}/codes"
printf '%s' "${code}"
if [ "${code}" = 000 ]; then
	echo "curl: (6) Could not resolve host: sentinel-monitor.invalid" >&2
	exit 6
fi
STUB
chmod +x "${work}/bin/curl"

url="https://sentinel-monitor.invalid/health"

expect() { # <name> <want rc> <want curl calls> <needle> <url> [code ...]
	local name="$1" want="$2" calls="$3" needle="$4" address="$5"
	shift 5
	local out rc=0 got
	printf '%s\n' "$@" >"${work}/codes"
	: >"${work}/calls"
	out="$(STUB_WORK="${work}" PATH="${work}/bin:${PATH}" WATCH_INTERVAL=0 MONITOR_HEALTH_URL="${address}" "${watch}" 2>&1)" || rc=$?
	got="$(wc -l <"${work}/calls")"
	if [ "${rc}" -ne "${want}" ]; then
		echo "FAIL: ${name} -- want rc=${want}, got rc=${rc}"
	elif [ "${got}" -ne "${calls}" ]; then
		echo "FAIL: ${name} -- want ${calls} request(s), made ${got}"
	elif ! grep -qF -- "${needle}" <<<"${out}"; then
		echo "FAIL: ${name} -- output lacks: ${needle}"
	elif grep -q 'sentinel' <<<"${out}"; then
		# This repository's run logs are public.
		echo "FAIL: ${name} -- the address is in the output"
	else
		echo "ok:   ${name}"
		return 0
	fi
	printf '    %s\n' "${out//$'\n'/$'\n'    }"
	fail=1
}

expect "no address is not configured, and green" 0 0 "not configured" ""
expect "a monitor that answers is green" 0 1 "200" "${url}" 200
expect "one failure then an answer is green" 0 2 "200" "${url}" 502 200
expect "three failures are red" 1 3 "did not answer" "${url}" 502 404 503
expect "an unreachable monitor is red, address unprinted" 1 3 "000" "${url}" 000 000 000
expect "a redirect is not an answer" 1 3 "301" "${url}" 301 301 301
expect "plain http is refused before any request" 2 0 "https" "http://sentinel-monitor.invalid/health" 200

exit "${fail}"
