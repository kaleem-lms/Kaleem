#!/usr/bin/env bash
# Install Playwright's Chromium and its system packages, retrying a stalled download.
# Run it from the directory whose Playwright is used (dashboard or marketing).
#
# The download normally takes well under a minute, and now and then it hangs: 519 s on
# 2026-12-14, and over 860 s on 2026-12-23, when it used up a whole job and a green PR was set
# aside. A new attempt is usually fast. Each part gets two tries with a limit and a last one
# without, so a download that is only slow still finishes inside the job's own timeout.
set -uo pipefail
limit="${INSTALL_CHROMIUM_LIMIT:-120}"

attempt() { # <label> <command...>
	local label="$1" try
	shift
	for try in 1 2; do
		timeout -k 5 "$limit" "$@" && return 0
		echo "::warning::$label: try $try failed or took over ${limit}s, trying again"
		# A killed apt can leave its lock and a half-configured package behind.
		sudo -n pkill -x apt-get 2>/dev/null
		sudo -n dpkg --configure -a >/dev/null 2>&1
	done
	"$@"
}

attempt "browser" pnpm exec playwright install chromium || exit 1
attempt "system packages" pnpm exec playwright install-deps chromium || exit 1
