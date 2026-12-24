#!/usr/bin/env bash
# Turn the daily dependency checks into one GitHub issue, before they stop a merge.
#
#   dependency-watch.sh <dashboard> <marketing> <backend> <image pins>
#
# Each argument is that check's state: clean | findings | error (it could not run).
# For the image pins, "findings" means some are older than 30 days; DEPENDENCY_WATCH_PINS
# names the file `pins.sh due` wrote. A due pin blocks no merge and gets its own paragraph.
#
#   findings, or an allowlist entry that ends within 14 days:  one issue, opened or updated
#   everything clean:                                          the issue is closed
#   error:                                                     no issue is opened or closed
#
# Exit codes: 0 nothing to do, 1 something needs attention, 2 wrong arguments. Exit 1 turns
# the scheduled run red, so GitHub also emails whoever maintains the workflow.
#
# The issue is public and the audited repositories are private, so it says WHICH check found
# something and never which package, as the audit steps in ci.yml do (ADR-0047). An allowlist
# entry's id and date are already public in .github/security/.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
lists="${DEPENDENCY_WATCH_LISTS:-$here/../security}"
body="${DEPENDENCY_WATCH_BODY:-$(mktemp)}"
# The title is how an open issue is found again, so it stays as it is.
title="Dependency check: action needed before the next merge"
notice_days=14

[ "$#" -eq 4 ] || { echo "usage: dependency-watch.sh <dashboard> <marketing> <backend> <image pins>" >&2; exit 2; }
found="" broken=0 due=""
case "$4" in
	clean) ;;
	findings) due=yes ;;
	error) broken=1 ;;
	*) echo "dependency-watch: unknown state '$4'" >&2; exit 2 ;;
esac
i=0
for state in "$1" "$2" "$3"; do
	i=$((i + 1))
	case $i in
		1) line='- **dashboard**: `PNPM_AUDIT_DETAILS=1 .github/scripts/pnpm-audit.sh dashboard`' ;;
		2) line='- **marketing**: `PNPM_AUDIT_DETAILS=1 .github/scripts/pnpm-audit.sh marketing`' ;;
		3) line='- **backend**: `.github/scripts/pip-audit.sh <site-packages>`' ;;
	esac
	case "$state" in
		clean) ;;
		findings) found+="$line"$'\n' ;;
		error) broken=1 ;;
		*) echo "dependency-watch: unknown state '$state'" >&2; exit 2 ;;
	esac
done

soon="$(date -u -d "$(date -u +%F) + $notice_days days" +%F)"
ending="$(cat "$lists/pip-audit-allowlist.txt" "$lists/pnpm-audit-allowlist.txt" |
	awk -v soon="$soon" '!/^#/ && NF >= 2 && $2 <= soon { print "- `" $1 "` ends on " $2 }')"

if [ -n "$found$ending$due" ]; then
	{
		[ -z "$found" ] || printf 'A daily check found a published vulnerability in what these ship. Until it is fixed, the `security` job fails and nothing can merge. To see the list, run:\n\n%s\n' "$found"
		[ -z "$ending" ] || printf 'These exceptions end soon. After the date, the `security` job fails until the entry is removed or triaged again:\n\n%s\n\n' "$ending"
		if [ -n "$due" ]; then
			printf 'These base image pins are older than 30 days. This does not block merges. Run `.github/scripts/pins.sh update`, as `docs/runbook/ci.md` describes:\n\n'
			sed 's/^/- /' "${DEPENDENCY_WATCH_PINS:?DEPENDENCY_WATCH_PINS is required for due pins}"
			printf '\n'
		fi
		printf 'How to fix or triage one: `docs/runbook/ci.md`, "Reading the security scans". This issue closes itself when the checks are clean.\n'
	} >"$body"
fi

open="$(gh issue list --state open --label dependencies --search "in:title \"$title\"" --json number --jq '.[0].number // empty')"
if [ -n "$found$ending$due" ]; then
	if [ -z "$open" ]; then
		gh issue create --title "$title" --label dependencies --body-file "$body"
	elif [ "$(gh issue view "$open" --json body --jq .body)" != "$(cat "$body")" ]; then
		gh issue edit "$open" --body-file "$body"
	fi
elif [ "$broken" -eq 0 ] && [ -n "$open" ]; then
	gh issue close "$open" --comment "The daily checks are clean again."
fi

[ "$broken" -eq 0 ] || echo "::error::dependency-watch: a check could not run, which is not a clean result"
[ -z "$found$ending$due" ] || echo "::error::dependency-watch: action needed, see the open issue"
[ -z "$found$ending$due" ] && [ "$broken" -eq 0 ]
