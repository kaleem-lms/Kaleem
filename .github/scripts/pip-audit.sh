#!/usr/bin/env bash
# `pip-audit` over the installed production dependencies, with an expiring allowlist.
#
#   pip-audit.sh <site-packages>
#
# Exit codes:  3 the allowlist or the arguments are wrong (nothing was audited)
#              anything else is pip-audit's own: 0 clean, 1 findings or an audit error
#
# The allowlist is `.github/security/pip-audit-allowlist.txt` (override with
# $PIP_AUDIT_ALLOWLIST): `<CVE|GHSA|PYSEC id> <review-by YYYY-MM-DD> <reason...>`, one per
# line, under the same rule as pnpm-audit.sh (ADR-0047 point 5, ADR-0078): only a finding
# that is not reachable in what ships; past its date it fails the job; at most 90 days
# ahead, so none is permanent. Every advisory that is not listed still blocks.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
allowlist="${PIP_AUDIT_ALLOWLIST:-$here/../security/pip-audit-allowlist.txt}"
max_days=90

fail() {
	echo "::error::pip-audit: $*" >&2
	exit 3
}

[ "$#" -eq 1 ] || fail "usage: pip-audit.sh <site-packages>"
[ -d "$1" ] || fail "site-packages directory not found: $1"
[ -f "$allowlist" ] || fail "allowlist file not found: $allowlist"

today="$(date -u +%F)"
horizon="$(date -u -d "$today + $max_days days" +%F)"
ignore=()
count=0
lineno=0
while IFS= read -r line || [ -n "$line" ]; do
	lineno=$((lineno + 1))
	case "$line" in '' | '#'*) continue ;; esac
	read -r id review reason <<<"$line"
	[[ "$id" =~ ^(CVE|GHSA|PYSEC)-[A-Za-z0-9-]+$ ]] ||
		fail "allowlist line $lineno: '$id' is not an advisory id (CVE-, GHSA- or PYSEC-)"
	[[ "$review" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && date -u -d "$review" +%F >/dev/null 2>&1 ||
		fail "allowlist line $lineno: '$id' needs a review-by date (YYYY-MM-DD) as its second field"
	[ -n "${reason// /}" ] || fail "allowlist line $lineno: '$id' needs a reason after the date"
	if [[ "$review" < "$today" ]]; then
		fail "allowlist entry '$id' expired on $review (line $lineno): upgrade the package, re-triage it, or delete the line"
	fi
	if [[ "$review" > "$horizon" ]]; then
		fail "allowlist entry '$id' (line $lineno) is reviewed on $review, more than $max_days days ahead: pick a date on or before $horizon"
	fi
	ignore+=(--ignore-vuln "$id")
	count=$((count + 1))
done <"$allowlist"

echo "pip-audit: $count allowlisted"
exec pip-audit --progress-spinner off --path "$1" ${ignore[@]+"${ignore[@]}"}
