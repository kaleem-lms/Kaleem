#!/usr/bin/env bash
# Is the monitor itself alive? Asks its public health address, up to three times a minute apart,
# and fails if none answers 200, so GitHub mails the repository's owner
# (.github/workflows/monitor-watch.yml, docs/runbook/monitoring.md).
#
#   MONITOR_HEALTH_URL=https://... monitor-watch.sh
#
# Unset is green and says "not configured". The address is never printed: this repository's run
# logs are public. Exit codes: 0 answered or not configured, 1 did not answer, 2 not an HTTPS
# address.
set -euo pipefail

url="${MONITOR_HEALTH_URL:-}"
if [ -z "${url}" ]; then
	echo "monitor watch: not configured (the MONITOR_HEALTH_URL secret is unset)"
	exit 0
fi
if [[ "${url}" != https://* ]]; then
	echo "::error::monitor watch: MONITOR_HEALTH_URL must start with https://"
	exit 2
fi

for attempt in 1 2 3; do
	# curl's messages name the host, so they are dropped. It prints 000 when nothing answered.
	code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "${url}" 2>/dev/null)" || true
	echo "monitor watch: attempt ${attempt}: status ${code}"
	if [ "${code}" = 200 ]; then exit 0; fi
	if [ "${attempt}" -lt 3 ]; then sleep "${WATCH_INTERVAL:-60}"; fi
done
echo "::error::monitor watch: the monitor did not answer (docs/runbook/monitoring.md)"
exit 1
