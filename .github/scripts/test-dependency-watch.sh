#!/usr/bin/env bash
# Table-driven tests for dependency-watch.sh. No network: `gh` is a shim that records its
# arguments and answers `issue list` from $SHIM_OPEN (an issue number, or empty).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
watch="$here/dependency-watch.sh"
fail=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/lists"
cat >"$work/bin/gh" <<SHIM
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$work/gh.txt"
case "\$1 \$2" in
	"issue list") printf '%s\n' "\${SHIM_OPEN:-}" ;;
	"issue view") cat "$work/old-body.md" 2>/dev/null || true ;;
esac
exit "\${SHIM_GH_RC:-0}"
SHIM
chmod +x "$work/bin/gh"
day() { date -u -d "$(date -u +%F) $1" +%F; }
lists() { printf '# comment\n%s\n' "$1" >"$work/lists/pip-audit-allowlist.txt"; printf '# none\n' >"$work/lists/pnpm-audit-allowlist.txt"; }

# run <name> <want-rc> <open issue or ''> <dashboard> <marketing> <backend> [images]
run() {
	local name="$1" want="$2" rc=0
	: >"$work/gh.txt"
	: >"$work/body.md"
	SHIM_OPEN="$3" PATH="$work/bin:$PATH" DEPENDENCY_WATCH_LISTS="$work/lists" DEPENDENCY_WATCH_BODY="$work/body.md" \
		DEPENDENCY_WATCH_PINS="$work/pins.txt" \
		"$watch" "$4" "$5" "$6" "${7:-clean}" >"$work/out.txt" 2>&1 || rc=$?
	if [ "$rc" -eq "$want" ]; then echo "ok: $name"; else
		echo "FAIL: $name -- want rc=$want, got rc=$rc"; sed 's/^/      | /' "$work/out.txt"; fail=1
	fi
}
has() { if grep -qF -- "$3" "$work/$2"; then echo "ok:   $1"; else echo "FAIL: $1 -- $2 lacks '$3'"; sed 's/^/      | /' "$work/$2"; fail=1; fi; }
hasnt() { if grep -qF -- "$3" "$work/$2"; then echo "FAIL: $1 -- $2 has '$3'"; fail=1; else echo "ok:   $1"; fi; }

lists ''
run "all clean, no open issue: nothing to do" 0 '' clean clean clean
hasnt "and no issue is written" gh.txt "issue create"
run "all clean closes the open issue" 0 41 clean clean clean
has "the issue is closed" gh.txt "issue close 41"
run "a finding opens an issue and fails the run" 1 '' clean findings clean
has "one issue is created" gh.txt "issue create"
has "the body names the check" body.md "marketing"
hasnt "a clean check is not listed" body.md "dashboard"
run "a finding with an issue already open updates it" 1 41 findings clean clean
has "it is edited" gh.txt "issue edit 41"
hasnt "no second issue" gh.txt "issue create"
cp "$work/body.md" "$work/old-body.md"
run "the same finding the next day" 1 41 findings clean clean
hasnt "an unchanged issue is left alone" gh.txt "issue edit"
rm -f "$work/old-body.md"
run "a check that could not run fails the run" 1 '' error clean clean
hasnt "but opens no issue" gh.txt "issue create"
run "a check that could not run does not close an open issue" 1 41 error clean clean
hasnt "the issue stays open" gh.txt "issue close"
lists "CVE-2026-0001 $(day '+ 14 days') not used"
run "an exception that ends in 14 days warns" 1 '' clean clean clean
has "with its date" body.md "$(day '+ 14 days')"
has "and its id" body.md "CVE-2026-0001"
lists "CVE-2026-0001 $(day '+ 15 days') not used"
run "an exception that ends in 15 days does not" 0 '' clean clean clean
lists "CVE-2026-0001 $(day '- 1 day') not used"
run "an exception that has ended warns" 1 '' clean clean clean
lists ''
run "an unknown state is an error" 2 '' clean maybe clean
SHIM_GH_RC=1 run "a failing gh fails the run" 1 '' clean findings clean

# A base image pin that is due blocks no merge, so it gets its own paragraph.
lists ''
printf 'backend/Dockerfile: python:3.13-slim pinned 2026-01-01\n' >"$work/pins.txt"
run "a due image pin opens an issue" 1 '' clean clean clean findings
has "one issue is created for it" gh.txt "issue create"
has "it lists the pin" body.md "python:3.13-slim pinned 2026-01-01"
has "it says merges go on" body.md "does not block merges"
has "and how to update it" body.md "pins.sh update"
hasnt "no vulnerability is claimed" body.md "published vulnerability"
run "a finding and a due pin share one issue" 1 41 clean findings clean findings
has "the finding is there" body.md "published vulnerability"
has "and the pin" body.md "python:3.13-slim"
run "the pins check that could not run fails the run" 1 '' clean clean clean error
hasnt "and opens no issue" gh.txt "issue create"
run "and does not close an open one" 1 41 clean clean clean error
hasnt "the issue stays" gh.txt "issue close"
rc=0
PATH="$work/bin:$PATH" DEPENDENCY_WATCH_LISTS="$work/lists" "$watch" clean clean clean >"$work/out.txt" 2>&1 || rc=$?
if [ "$rc" -eq 2 ]; then echo "ok: three states are not enough"; else echo "FAIL: three states -- want rc=2, got rc=$rc"; fail=1; fi

[ "$fail" -eq 0 ] || { echo "dependency-watch self-test FAILED"; exit 1; }
echo "dependency-watch self-test passed"
