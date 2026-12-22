#!/usr/bin/env bash
# Table-driven tests for the scan wrappers in this directory:
#
#   gitleaks-history.sh   history scan plus the completeness guard
#   sca-gate.sh           the date guard (report-only before, blocking from)
#   pnpm-audit.sh         pnpm audit, allowlist filter, expiry, counts-only output
#   pip-audit.sh          pip-audit, expiring allowlist
#   trivy-counts.sh       trivy report to counts-only output
#   semgrep-scan.sh       semgrep report to a verdict: completeness guard, suppressions, counts
#
# This runs as the first step of the `security` job, so the scanners that decide
# whether a PR may merge are themselves checked on every run (the
# test-classify-changes.sh precedent). A verifier nobody verified is how a scan
# reads "clean" while having looked at nothing.
#
# Needs docker (the pinned gitleaks image) and git. No other network. The fake
# credential is assembled at runtime from fragments so that neither this file nor
# the fixtures can trip the tree scan that runs right after it.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
gitleaks_history="$here/gitleaks-history.sh"
sca_gate="$here/sca-gate.sh"
pnpm_audit="$here/pnpm-audit.sh"
pip_audit="$here/pip-audit.sh"
trivy_counts="$here/trivy-counts.sh"
semgrep_scan="$here/semgrep-scan.sh"
fixtures="$here/fixtures"
fail=0

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Run a command, assert its exit code and, optionally, that its combined output
# contains a string. Usage: expect <name> <want-rc> <want-substring|-> cmd...
expect() {
	local name="$1" want="$2" needle="$3"
	shift 3
	local out rc=0
	out="$("$@" 2>&1)" || rc=$?
	if [ "$rc" -ne "$want" ]; then
		echo "FAIL: $name -- want rc=$want, got rc=$rc"
		printf '%s\n' "$out" | sed 's/^/      | /'
		fail=1
		return
	fi
	if [ "$needle" != "-" ] && ! printf '%s' "$out" | grep -qF -- "$needle"; then
		echo "FAIL: $name -- rc ok but output lacks '$needle'"
		printf '%s\n' "$out" | sed 's/^/      | /'
		fail=1
		return
	fi
	echo "ok: $name"
}

# Like expect, but for "any non-zero exit" (the exact code is not part of the contract).
expect_nonzero() {
	local name="$1" needle="$2"
	shift 2
	local out rc=0
	out="$("$@" 2>&1)" || rc=$?
	if [ "$rc" -eq 0 ]; then
		echo "FAIL: $name -- want a non-zero exit, got 0"
		printf '%s\n' "$out" | sed 's/^/      | /'
		fail=1
		return
	fi
	if [ "$needle" != "-" ] && ! printf '%s' "$out" | grep -qF -- "$needle"; then
		echo "FAIL: $name -- rc=$rc but output lacks '$needle'"
		printf '%s\n' "$out" | sed 's/^/      | /'
		fail=1
		return
	fi
	echo "ok: $name"
}

git_quiet() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }

# A repo with two clean commits. Echoes its path.
make_clean_repo() {
	local d="$work/$1"
	mkdir -p "$d"
	git_quiet -C "$d" init -q -b main
	printf 'one\n' >"$d/a.txt"
	git_quiet -C "$d" add a.txt
	git_quiet -C "$d" commit -q -m one
	printf 'two\n' >>"$d/a.txt"
	git_quiet -C "$d" commit -q -am two
	echo "$d"
}

today="$(date -u +%F)"
past="2000-01-01"
future="2999-12-31"
soon="$(date -u -d '+30 days' +%F)"
edge="$(date -u -d '+90 days' +%F)"
beyond="$(date -u -d '+91 days' +%F)"

# ---------------------------------------------------------------------------
# sca-gate.sh <name> <rc> <finding-rc>
# ---------------------------------------------------------------------------
sg() { SCA_BLOCKING_FROM="$1" "$sca_gate" "${@:2}"; }

expect "sca-gate: a clean scan passes before the date" 0 - sg "$future" scanner 0 5
expect "sca-gate: a clean scan passes after the date" 0 - sg "$past" scanner 0 5
expect "sca-gate: a finding is a warning before the date" 0 "::warning::" sg "$future" scanner 5 5
expect "sca-gate: a finding blocks on the date itself" 1 "::error::" sg "$today" scanner 5 5
expect "sca-gate: a finding blocks after the date" 1 "::error::" sg "$past" scanner 5 5
expect "sca-gate: a scanner error blocks before the date" 1 "::error::" sg "$future" scanner 1 5
expect "sca-gate: a scanner error blocks after the date" 1 "::error::" sg "$past" scanner 1 5
expect "sca-gate: an error code keeps its value" 3 "::error::" sg "$future" scanner 3 5
expect_nonzero "sca-gate: a malformed date is refused" "SCA_BLOCKING_FROM" sg "2026-13-45" scanner 0 5
expect_nonzero "sca-gate: a relative date word is refused" "SCA_BLOCKING_FROM" sg "tomorrow" scanner 0 5
expect_nonzero "sca-gate: a date without zero padding is refused" "SCA_BLOCKING_FROM" sg "2026-2-3" scanner 0 5
expect_nonzero "sca-gate: a non-date is refused" "SCA_BLOCKING_FROM" sg "soon" scanner 0 5
expect_nonzero "sca-gate: an unset date is refused" "SCA_BLOCKING_FROM" env -u SCA_BLOCKING_FROM "$sca_gate" scanner 0 5
expect "sca-gate: missing arguments are a usage error" 2 "usage" sg "$future" scanner

# ---------------------------------------------------------------------------
# pnpm-audit.sh <dir> [--from-json <file>]   (allowlist: $PNPM_AUDIT_ALLOWLIST)
# ---------------------------------------------------------------------------
allow_future="$work/allow-future.txt"
allow_expired="$work/allow-expired.txt"
allow_empty="$work/allow-empty.txt"
allow_bad="$work/allow-bad.txt"
printf '# header\n\nGHSA-fake-aaaa-0001 %s build-time only, never reaches the shipped bundle\n' "$soon" >"$allow_future"
printf 'GHSA-fake-aaaa-0001 %s build-time only\n' "$past" >"$allow_expired"
printf '# nothing allowed\n' >"$allow_empty"
printf 'GHSA-fake-aaaa-0001 %s\n' "$soon" >"$allow_bad"

pa() { PNPM_AUDIT_ALLOWLIST="$1" "$pnpm_audit" "${@:2}"; }

expect "pnpm-audit: a clean report passes" 0 - pa "$allow_empty" fixture --from-json "$fixtures/pnpm-audit-clean.json"
expect "pnpm-audit: an unlisted advisory is a finding" 5 "1 to act on (high 1)" pa "$allow_empty" fixture --from-json "$fixtures/pnpm-audit-one.json"
expect "pnpm-audit: an allowlisted advisory is filtered out" 0 - pa "$allow_future" fixture --from-json "$fixtures/pnpm-audit-one.json"
expect "pnpm-audit: only the unlisted one remains" 5 "1 allowlisted, 1 to act on (critical 1)" pa "$allow_future" fixture --from-json "$fixtures/pnpm-audit-two.json"
allow_edge="$work/allow-edge.txt"
allow_beyond="$work/allow-beyond.txt"
allow_forever="$work/allow-forever.txt"
printf 'GHSA-fake-aaaa-0001 %s build-time only\n' "$edge" >"$allow_edge"
printf 'GHSA-fake-aaaa-0001 %s build-time only\n' "$beyond" >"$allow_beyond"
printf 'GHSA-fake-aaaa-0001 %s build-time only\n' "$future" >"$allow_forever"
expect "pnpm-audit: a review-by date exactly 90 days ahead is accepted" 0 - pa "$allow_edge" fixture --from-json "$fixtures/pnpm-audit-one.json"
expect "pnpm-audit: a review-by date 91 days ahead is an error" 3 "more than 90 days ahead" pa "$allow_beyond" fixture --from-json "$fixtures/pnpm-audit-one.json"
expect "pnpm-audit: a review-by date in the year 2999 is an error" 3 "more than 90 days ahead" pa "$allow_forever" fixture --from-json "$fixtures/pnpm-audit-one.json"
expect "pnpm-audit: the horizon is not tied to the blocking date" 0 - \
	env SCA_BLOCKING_FROM=2026-11-30 PNPM_AUDIT_ALLOWLIST="$allow_edge" "$pnpm_audit" fixture --from-json "$fixtures/pnpm-audit-one.json"
expect "pnpm-audit: an expired entry is an error" 3 "expired" pa "$allow_expired" fixture --from-json "$fixtures/pnpm-audit-clean.json"
expect "pnpm-audit: an expired entry never silences its advisory" 3 "expired" pa "$allow_expired" fixture --from-json "$fixtures/pnpm-audit-one.json"
expect "pnpm-audit: an entry with no reason is an error" 3 "reason" pa "$allow_bad" fixture --from-json "$fixtures/pnpm-audit-clean.json"
expect "pnpm-audit: a missing allowlist is an error" 3 "allowlist" pa "$work/does-not-exist.txt" fixture --from-json "$fixtures/pnpm-audit-clean.json"

printf 'this is not json\n' >"$work/garbage.json"
expect "pnpm-audit: malformed JSON is an error" 3 - pa "$allow_empty" fixture --from-json "$work/garbage.json"
expect "pnpm-audit: a registry error body is an error" 3 "metadata" pa "$allow_empty" fixture --from-json "$fixtures/pnpm-audit-no-metadata.json"
expect "pnpm-audit: a missing report is an error" 3 - pa "$allow_empty" fixture --from-json "$work/missing.json"

# The audited repositories are private and the Actions page is public, so CI output is
# COUNTS ONLY: severity totals, never a package or advisory identifier. The itemised rows
# are an opt-in for a local run, and even then never reach the step summary.
summary="$work/summary.md"
: >"$summary"
out_default="$(GITHUB_STEP_SUMMARY="$summary" PNPM_AUDIT_ALLOWLIST="$allow_empty" "$pnpm_audit" fixture --from-json "$fixtures/pnpm-audit-two.json" 2>&1 || true)"
if grep -qF "critical 1, high 1" "$summary" && printf '%s' "$out_default" | grep -qF "critical 1, high 1"; then
	echo "ok: pnpm-audit: the summary and the log carry the count per severity"
else
	echo "FAIL: pnpm-audit: the summary or log lacks the per-severity count"
	sed 's/^/      | /' "$summary"
	fail=1
fi
if grep -qE "fake-package|GHSA-fake|>=3.1.0" "$summary" || printf '%s' "$out_default" | grep -qE "fake-package|GHSA-fake|>=3.1.0"; then
	echo "FAIL: pnpm-audit: a package, advisory or patched range reached the default output"
	sed 's/^/      | /' "$summary"
	printf '%s\n' "$out_default" | sed 's/^/      | /'
	fail=1
else
	echo "ok: pnpm-audit: the default output names no package, advisory or patched range"
fi
: >"$summary"
out_details="$(GITHUB_STEP_SUMMARY="$summary" PNPM_AUDIT_DETAILS=1 PNPM_AUDIT_ALLOWLIST="$allow_empty" "$pnpm_audit" fixture --from-json "$fixtures/pnpm-audit-two.json" 2>&1 || true)"
if printf '%s' "$out_details" | grep -qF "GHSA-fake-bbbb-0002" && printf '%s' "$out_details" | grep -qF "fake-package-two" && printf '%s' "$out_details" | grep -qF ">=3.1.0"; then
	echo "ok: pnpm-audit: PNPM_AUDIT_DETAILS=1 prints severity, package, advisory and patched range"
else
	echo "FAIL: pnpm-audit: the opt-in did not print the itemised rows"
	printf '%s\n' "$out_details" | sed 's/^/      | /'
	fail=1
fi
if grep -qE "fake-package|GHSA-fake|>=3.1.0" "$summary"; then
	echo "FAIL: pnpm-audit: the opt-in leaked the itemised rows into the step summary"
	sed 's/^/      | /' "$summary"
	fail=1
else
	echo "ok: pnpm-audit: even with the opt-in the step summary stays counts only"
fi

# The real invocation must audit production dependencies only, as JSON, and must not
# swallow registry errors. A shim `pnpm` records its arguments and replays a fixture.
shim="$work/shim-pnpm"
mkdir -p "$shim"
cat >"$shim/pnpm" <<SHIM
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$work/pnpm-args.txt"
cat "$fixtures/pnpm-audit-clean.json"
exit \${SHIM_PNPM_RC:-0}
SHIM
chmod +x "$shim/pnpm"
mkdir -p "$work/frontend"
: >"$work/frontend/pnpm-lock.yaml"
PATH="$shim:$PATH" PNPM_AUDIT_ALLOWLIST="$allow_empty" "$pnpm_audit" "$work/frontend" >/dev/null 2>&1 || true
args="$(cat "$work/pnpm-args.txt" 2>/dev/null || true)"
if [ "$args" = "audit --prod --json" ]; then
	echo "ok: pnpm-audit: runs 'pnpm audit --prod --json' with no registry-error bypass"
else
	echo "FAIL: pnpm-audit: ran 'pnpm $args', want 'pnpm audit --prod --json'"
	fail=1
fi
# pnpm exits 1 when it has findings; that alone is not an error. The JSON decides.
expect "pnpm-audit: pnpm's own exit 1 with a valid report is not an error" 0 - \
	env PATH="$shim:$PATH" SHIM_PNPM_RC=1 PNPM_AUDIT_ALLOWLIST="$allow_empty" "$pnpm_audit" "$work/frontend"

# jq exits 5 on a runtime error, and 5 is this wrapper's "findings" code. A tool failure
# must never be read as a finding (nor as clean).
jshim="$work/shim-jq"
mkdir -p "$jshim"
# The report validation (`jq -e`) is delegated to the real jq so the failure lands in the
# later row-building call, which only the ERR trap can catch.
cat >"$jshim/jq" <<'SHIM'
#!/usr/bin/env bash
case " $* " in
*" -e "*) PATH="${PATH#*:}" exec jq "$@" ;;
esac
echo "jq: error: synthetic" >&2
exit 5
SHIM
chmod +x "$jshim/jq"
expect "pnpm-audit: a jq failure (exit 5) is an error, not a finding" 3 - \
	env PATH="$jshim:$PATH" PNPM_AUDIT_ALLOWLIST="$allow_empty" "$pnpm_audit" fixture --from-json "$fixtures/pnpm-audit-one.json"

# ---------------------------------------------------------------------------
# trivy-counts.sh <app> <json> <trivy-rc>
# ---------------------------------------------------------------------------
tc() { "$trivy_counts" "$@"; }
tsum="$work/trivy-summary.md"
: >"$tsum"
tout="$(GITHUB_STEP_SUMMARY="$tsum" "$trivy_counts" fixture "$fixtures/trivy-two.json" 5 2>&1 || true)"
if grep -qF "**3** HIGH or CRITICAL" "$tsum" && grep -qF "critical 1, high 2" "$tsum" && printf '%s' "$tout" | grep -qF "critical 1, high 2"; then
	echo "ok: trivy-counts: the summary and the log carry the count per severity"
else
	echo "FAIL: trivy-counts: the summary or log lacks the per-severity count"
	sed 's/^/      | /' "$tsum"
	fail=1
fi
if grep -qE "fake-trivy|CVE-0000|1\.0\.1|2\.0\.1" "$tsum" || printf '%s' "$tout" | grep -qE "fake-trivy|CVE-0000|1\.0\.1|2\.0\.1"; then
	echo "FAIL: trivy-counts: a package, CVE or fixed version reached the output"
	sed 's/^/      | /' "$tsum"
	printf '%s\n' "$tout" | sed 's/^/      | /'
	fail=1
else
	echo "ok: trivy-counts: the output names no package, CVE or fixed version"
fi
expect "trivy-counts: a clean report says none" 0 "0 HIGH or CRITICAL with a fix available (none)" tc fixture "$fixtures/trivy-clean.json" 0
expect "trivy-counts: a scanner error is left to sca-gate.sh, not counted" 0 "scanner exit 1" tc fixture "$work/trivy-absent.json" 1
expect "trivy-counts: a finished scan with no report is an error" 3 "no usable report" tc fixture "$work/trivy-absent.json" 5
expect "trivy-counts: a finished scan with a garbage report is an error" 3 "no usable report" tc fixture "$work/garbage.json" 0

# ---------------------------------------------------------------------------
# semgrep-scan.sh --from-json <report> --expected <list> <root>
# semgrep-scan.sh --rules <dir> <root>        (docker replaced by a shim)
# ---------------------------------------------------------------------------
semroot="$work/semroot"
mkdir -p "$semroot/backend/kaleem" "$semroot/backend/signaling" "$semroot/backend/inbox" "$semroot/backend/config" "$semroot/dashboard/src"
printf 'x = 1\n' >"$semroot/backend/kaleem/fake_module.py"
printf 'x = 1\n' >"$semroot/backend/signaling/fake_relay.py"
printf 'x = 1\n' >"$semroot/backend/inbox/fake_inbox.py"
printf 'x = 1\n' >"$semroot/backend/config/fake_base.py"
printf 'export const x = 1\n' >"$semroot/dashboard/src/fake_widget.ts"
sem_expected="$work/semgrep-expected.txt"
printf '%s\n' backend/kaleem/fake_module.py backend/signaling/fake_relay.py backend/inbox/fake_inbox.py backend/config/fake_base.py dashboard/src/fake_widget.ts >"$sem_expected"
sm() { "$semgrep_scan" --from-json "$1" --expected "$sem_expected" "${2:-$semroot}"; }

expect "semgrep-scan: a clean report passes and says how much it scanned" 0 "backend/kaleem: 1 of 1" sm "$fixtures/semgrep-clean.json"
expect "semgrep-scan: findings are exit 5, counted per severity" 5 "2 finding(s) (error 1, warning 1)" sm "$fixtures/semgrep-two.json"
expect "semgrep-scan: an entry in errors is incomplete, not clean" 4 "INCOMPLETE" sm "$fixtures/semgrep-errors.json"
expect "semgrep-scan: an expected file missing from paths.scanned is incomplete" 4 "1 of 5 expected file(s) missing" sm "$fixtures/semgrep-missing-file.json"
expect "semgrep-scan: incomplete outranks findings" 4 "INCOMPLETE" sm "$fixtures/semgrep-missing-file.json"
: >"$work/semgrep-empty-expected.txt"
expect "semgrep-scan: an empty expected set is incomplete, not clean" 4 "expected set is empty" \
	"$semgrep_scan" --from-json "$fixtures/semgrep-clean.json" --expected "$work/semgrep-empty-expected.txt" "$semroot"
expect "semgrep-scan: malformed JSON is an error" 3 - sm "$work/garbage.json"
expect "semgrep-scan: a report without results, errors and paths is an error" 3 "not a semgrep report" sm "$fixtures/semgrep-no-keys.json"
expect "semgrep-scan: a missing report is an error" 3 - sm "$work/semgrep-absent.json"
expect "semgrep-scan: a missing expected-file list is an error" 3 "expected-file list" \
	"$semgrep_scan" --from-json "$fixtures/semgrep-clean.json" --expected "$work/semgrep-no-list.txt" "$semroot"
expect "semgrep-scan: an unknown flag is a usage error" 2 "usage" "$semgrep_scan" --nope "$semroot"

# Suppressions: named is accepted and counted; bare (nosemgrep, or nosem) is exit 3.
supp="$work/semroot-supp"
cp -r "$semroot" "$supp"
printf '# nosemgrep: fake-rule-alpha\nx = 1\n' >"$supp/backend/kaleem/fake_module.py"
expect "semgrep-scan: a named suppression is accepted and counted" 0 "1 named suppression(s)" sm "$fixtures/semgrep-clean.json" "$supp"
printf 'const y = 1 // nosemgrep: fake-rule-beta, fake-rule-gamma\n' >>"$supp/dashboard/src/fake_widget.ts"
expect "semgrep-scan: a line naming two rules counts as one suppression" 0 "2 named suppression(s)" sm "$fixtures/semgrep-clean.json" "$supp"
printf 'x = 1  # nosemgrep\n' >"$supp/backend/signaling/fake_relay.py"
expect "semgrep-scan: a bare nosemgrep is refused" 3 "name no rule" sm "$fixtures/semgrep-clean.json" "$supp"
printf 'x = 1  # nosem\n' >"$supp/backend/signaling/fake_relay.py"
expect "semgrep-scan: the short form 'nosem' is refused as bare" 3 "name no rule" sm "$fixtures/semgrep-clean.json" "$supp"
printf 'x = 1  # nosemgrep:\n' >"$supp/backend/signaling/fake_relay.py"
expect "semgrep-scan: 'nosemgrep:' with no id is refused" 3 "name no rule" sm "$fixtures/semgrep-clean.json" "$supp"
printf 'x = 1  # a note about nosemantics\n' >"$supp/backend/signaling/fake_relay.py"
expect "semgrep-scan: a word that merely starts with nosem is not a suppression, bare or named" 0 "2 named suppression(s)" sm "$fixtures/semgrep-clean.json" "$supp"

# Non-source files (the template annotations are `.txt`) are read too; excluded test code is not.
printf 'x = 1  # nosemgrep\n' >"$supp/backend/kaleem/fake_module.txt"
expect "semgrep-scan: a bare nosemgrep in a non-source file is refused" 3 "name no rule" sm "$fixtures/semgrep-clean.json" "$supp"
rm "$supp/backend/kaleem/fake_module.txt"
mkdir -p "$supp/backend/kaleem/tests"
printf 'x = 1  # nosemgrep\n' >"$supp/backend/kaleem/tests/test_fake.py"
printf 'x = 1  // nosemgrep\n' >"$supp/dashboard/src/fake_widget.test.ts"
expect "semgrep-scan: a bare nosemgrep in excluded test code is not read" 0 "2 named suppression(s)" sm "$fixtures/semgrep-clean.json" "$supp"

# The scanned repositories are private and the Actions page is public, so CI output is
# COUNTS ONLY: never a path or a rule id. The itemised rows are an opt-in for a local run
# and even then never reach the step summary.
ssum="$work/semgrep-summary.md"
: >"$ssum"
sout="$(GITHUB_STEP_SUMMARY="$ssum" sm "$fixtures/semgrep-two.json" 2>&1 || true)"
if grep -qF "2** finding(s) (error 1, warning 1)" "$ssum" && printf '%s' "$sout" | grep -qF "2 finding(s) (error 1, warning 1)"; then
	echo "ok: semgrep-scan: the summary and the log carry the count per severity"
else
	echo "FAIL: semgrep-scan: the summary or log lacks the per-severity count"
	sed 's/^/      | /' "$ssum"
	fail=1
fi
if grep -qE "fake_module|fake_widget|fake-rule" "$ssum" || printf '%s' "$sout" | grep -qE "fake_module|fake_widget|fake-rule"; then
	echo "FAIL: semgrep-scan: a path or rule id reached the default output"
	sed 's/^/      | /' "$ssum"
	printf '%s\n' "$sout" | sed 's/^/      | /'
	fail=1
else
	echo "ok: semgrep-scan: the default output names no file and no rule"
fi
: >"$ssum"
sdet="$(GITHUB_STEP_SUMMARY="$ssum" SEMGREP_DETAILS=1 sm "$fixtures/semgrep-two.json" 2>&1 || true)"
if printf '%s' "$sdet" | grep -qF "fake-rule-alpha  backend/kaleem/fake_module.py:7" && printf '%s' "$sdet" | grep -qF "fake-rule-beta  dashboard/src/fake_widget.ts:12"; then
	echo "ok: semgrep-scan: SEMGREP_DETAILS=1 prints rule and location"
else
	echo "FAIL: semgrep-scan: the opt-in did not print the itemised rows"
	printf '%s\n' "$sdet" | sed 's/^/      | /'
	fail=1
fi
if grep -qE "fake_module|fake_widget|fake-rule" "$ssum"; then
	echo "FAIL: semgrep-scan: the opt-in leaked the itemised rows into the step summary"
	sed 's/^/      | /' "$ssum"
	fail=1
else
	echo "ok: semgrep-scan: even with the opt-in the step summary stays counts only"
fi
: >"$ssum"
sinc="$(GITHUB_STEP_SUMMARY="$ssum" sm "$fixtures/semgrep-errors.json" 2>&1 || true)"
if grep -qF "INCOMPLETE SCAN" "$ssum" && ! grep -qE "fake_widget" "$ssum" && ! printf '%s' "$sinc" | grep -qE "fake_widget"; then
	echo "ok: semgrep-scan: an incomplete scan says so in the summary and names no file"
else
	echo "FAIL: semgrep-scan: the incomplete summary is missing, or named a file"
	sed 's/^/      | /' "$ssum"
	fail=1
fi

# Scan mode. A shim `docker` records its arguments and replays a report.
sshim="$work/shim-semgrep"
mkdir -p "$sshim"
cat >"$sshim/docker" <<'SHIM'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$SHIM_ARGS"
out=""
prev=""
for a in "$@"; do
	case "$prev" in -v) case "$a" in *:/out) out="${a%:/out}" ;; esac ;; esac
	prev="$a"
done
if [ -n "${SHIM_REPORT:-}" ]; then cp "$SHIM_REPORT" "$out/report.json"; fi
exit "${SHIM_RC:-0}"
SHIM
chmod +x "$sshim/docker"

scanroot="$work/scanroot"
mkdir -p "$scanroot/backend/kaleem/tests" "$scanroot/backend/signaling" "$scanroot/backend/inbox" "$scanroot/backend/config/settings" "$scanroot/dashboard/src"
printf 'x = 1\n' >"$scanroot/backend/kaleem/a.py"
printf 'x = 1\n' >"$scanroot/backend/kaleem/tests/test_a.py"
printf 'x = 1\n' >"$scanroot/backend/signaling/s.py"
printf 'x = 1\n' >"$scanroot/backend/inbox/i.py"
printf 'x = 1\n' >"$scanroot/backend/config/settings/base.py"
printf 'x = 1\n' >"$scanroot/backend/config/settings/local.py"
printf 'x = 1\n' >"$scanroot/backend/config/settings/test.py"
printf 'export const x = 1\n' >"$scanroot/dashboard/src/w.ts"
printf 'export const x = 1\n' >"$scanroot/dashboard/src/w.test.ts"
printf 'export const x = 1\n' >"$scanroot/dashboard/src/w.test.tsx"
printf 'not source\n' >"$scanroot/dashboard/src/notes.md"
git_quiet -C "$scanroot" init -q -b main
git_quiet -C "$scanroot" add .
git_quiet -C "$scanroot" commit -q -m files
mkdir -p "$work/rules"
scan_ok="$work/scan-ok.json"
printf '{"results":[],"errors":[],"paths":{"scanned":["backend/kaleem/a.py","backend/signaling/s.py","backend/inbox/i.py","backend/config/settings/base.py","dashboard/src/w.ts","dashboard/src/notes.md"]}}\n' >"$scan_ok"
scan_extra="$work/scan-extra.json"
# semgrep may read MORE than the expected set; that is not a gap.
printf '{"results":[],"errors":[],"paths":{"scanned":["backend/kaleem/a.py","backend/kaleem/tests/test_a.py","backend/signaling/s.py","backend/inbox/i.py","backend/config/settings/base.py","backend/config/settings/local.py","dashboard/src/w.ts","dashboard/src/w.test.ts"]}}\n' >"$scan_extra"
scan_short="$work/scan-short.json"
printf '{"results":[],"errors":[],"paths":{"scanned":["backend/kaleem/a.py","backend/signaling/s.py","backend/inbox/i.py","dashboard/src/w.ts"]}}\n' >"$scan_short"
ss() { env PATH="$sshim:$PATH" SHIM_ARGS="$work/semgrep-args.txt" "$@" "$semgrep_scan" --rules "$work/rules" "$scanroot"; }

expect "semgrep-scan: a scan whose report covers the tracked source passes" 0 "backend/config: 1 of 1" ss SHIM_REPORT="$scan_ok"
expect "semgrep-scan: test code and dev settings are not expected (and the counts show it)" 0 "dashboard/src: 1 of 1" ss SHIM_REPORT="$scan_ok"
expect "semgrep-scan: reading more than the expected set is not a gap" 0 - ss SHIM_REPORT="$scan_extra"
expect "semgrep-scan: a tracked file the report lacks is incomplete" 4 "1 of 5 expected file(s) missing" ss SHIM_REPORT="$scan_short"
sargs="$(cat "$work/semgrep-args.txt")"
sargs_ok=1
for want in "--network none" "--metrics=off" "--disable-version-check" "--config /rules/python/lang/security" "--config /rules/typescript/react/security" \
	"--exclude tests" "--exclude test" "--exclude *.test.tsx" "--exclude config/settings/local.py" "@sha256:" "backend/kaleem backend/signaling backend/inbox backend/config dashboard/src"; do
	printf '%s' "$sargs" | grep -qF -- "$want" || {
		echo "FAIL: semgrep-scan: the docker invocation lacks '$want'"
		sargs_ok=0
		fail=1
	}
done
if printf '%s' "$sargs" | grep -qE -- '(^| )--error( |$)'; then
	echo "FAIL: semgrep-scan: semgrep was run with --error, so a finding would look like a failure"
	sargs_ok=0
	fail=1
fi
[ "$sargs_ok" -eq 0 ] || echo "ok: semgrep-scan: runs the pinned image offline, with the rules and exclusions and without --error"
# Semgrep's own exit codes include 3, 4 and 5. Each must land on 6, never on a verdict.
for code in 1 2 3 4 5 7 125; do
	expect "semgrep-scan: semgrep exiting $code is a tool failure (6), not a verdict" 6 "semgrep exited $code" ss SHIM_RC="$code" SHIM_REPORT="$scan_ok"
done
expect "semgrep-scan: semgrep exiting 0 with no report is an error" 3 "report file not found" ss SHIM_REPORT=
expect "semgrep-scan: a missing rules directory is an error" 3 "rules directory" \
	env PATH="$sshim:$PATH" SHIM_ARGS="$work/semgrep-args.txt" "$semgrep_scan" --rules "$work/no-rules" "$scanroot"
expect "semgrep-scan: a target that is not checked out is an error" 3 "target not found" \
	env PATH="$sshim:$PATH" SHIM_ARGS="$work/semgrep-args.txt" SEMGREP_TARGETS="backend/kaleem backend/absent" "$semgrep_scan" --rules "$work/rules" "$scanroot"
allx="$work/scanroot-allx"
mkdir -p "$allx/backend/kaleem/tests" "$allx/backend/signaling" "$allx/backend/inbox" "$allx/backend/config" "$allx/dashboard/src"
printf 'x = 1\n' >"$allx/backend/kaleem/tests/test_a.py"
printf 'x = 1\n' >"$allx/backend/signaling/README.md"
git_quiet -C "$allx" init -q -b main
git_quiet -C "$allx" add .
git_quiet -C "$allx" commit -q -m files
expect "semgrep-scan: a checkout with no source to scan is incomplete, not clean" 4 "expected set is empty" \
	env PATH="$sshim:$PATH" SHIM_ARGS="$work/semgrep-args.txt" SHIM_REPORT="$fixtures/semgrep-clean.json" "$semgrep_scan" --rules "$work/rules" "$allx"

# ---------------------------------------------------------------------------
# gitleaks-history.sh <dir>
# ---------------------------------------------------------------------------
gl() { "$gitleaks_history" "$@"; }

clean="$(make_clean_repo clean)"
expect "gitleaks-history: a clean repo passes and says how much it scanned" 0 "CLEAN: 2 commits" gl "$clean"

leaky="$(make_clean_repo leaky)"
# Assembled from fragments: the literal never appears in this file.
fake_key="sk_""live_""A1b2C3d4E5f6G7h8I9j0K1l2"
printf 'STRIPE_KEY=%s\n' "$fake_key" >"$leaky/config.env"
git_quiet -C "$leaky" add config.env
git_quiet -C "$leaky" commit -q -m "add config"
# The secret is then deleted: a history scan must still find it.
git_quiet -C "$leaky" rm -q config.env
git_quiet -C "$leaky" commit -q -m "remove config"
expect "gitleaks-history: a secret in history is found even after deletion" 1 "leaks found" gl "$leaky"

shallow="$work/shallow"
git clone -q --depth 1 "file://$clean" "$shallow"
expect "gitleaks-history: a shallow clone is refused" 4 "shallow" gl "$shallow"

expect "gitleaks-history: a directory that is not a repository is refused" 4 - gl "$work/frontend"

# The real CI shape: a submodule checkout, whose `.git` is a FILE pointing at
# `../.git/modules/<name>` in the superproject. It must resolve inside the container.
super="$work/super"
mkdir -p "$super"
git_quiet -C "$super" init -q -b main
git_quiet -C "$super" -c protocol.file.allow=always submodule add -q "file://$clean" sub
git_quiet -C "$super" commit -q -m "add submodule"
expect "gitleaks-history: a submodule checkout (gitdir pointer file) is scanned" 0 "CLEAN: 2 commits" gl "$super/sub"

# A scanner that cannot read the repository inside its container logs an error,
# scans zero commits and still exits 0 (observed 2026-10-17). Replay exactly that.
dshim="$work/shim-docker"
mkdir -p "$dshim"
cat >"$dshim/docker" <<'SHIM'
#!/usr/bin/env bash
case "${SHIM_DOCKER_MODE:-}" in
err)
	echo "7:00AM ERR [git] fatal: not a git repository"
	echo "7:00AM INF 0 commits scanned."
	echo "7:00AM INF no leaks found"
	exit 0
	;;
errfull)
	echo "7:00AM ERR [git] fatal: detected dubious ownership"
	echo "7:00AM INF 2 commits scanned."
	echo "7:00AM INF no leaks found"
	exit 0
	;;
short)
	echo "7:00AM INF 1 commits scanned."
	echo "7:00AM INF no leaks found"
	exit 0
	;;
none)
	echo "7:00AM INF no leaks found"
	exit 0
	;;
full)
	echo "7:00AM INF 2 commits scanned."
	echo "7:00AM INF no leaks found"
	exit 0
	;;
esac
exit 99
SHIM
chmod +x "$dshim/docker"
dk() { env PATH="$dshim:$PATH" SHIM_DOCKER_MODE="$1" "$gitleaks_history" "$clean"; }
expect "gitleaks-history: an ERR line with 0 commits scanned is incomplete, not clean" 4 "INCOMPLETE" dk err
expect "gitleaks-history: an ERR line is incomplete even when the count looks right" 4 "INCOMPLETE" dk errfull
expect "gitleaks-history: fewer commits scanned than the bound is incomplete" 4 "INCOMPLETE" dk short
expect "gitleaks-history: no 'commits scanned' line at all is incomplete" 4 "INCOMPLETE" dk none
expect "gitleaks-history: scanned equal to the bound is complete" 0 "CLEAN: 2 commits (bound 2)" dk full

# A commit that adds no text line (a pure deletion) cannot carry a secret, and
# gitleaks does not count it; the bound must not demand that it did.
delonly="$(make_clean_repo delonly)"
git_quiet -C "$delonly" rm -q a.txt
git_quiet -C "$delonly" commit -q -m "delete everything"
expect "gitleaks-history: a pure-deletion commit is not demanded of the scanner" 0 "CLEAN: 2 commits (bound 2)" gl "$delonly"

# pip-audit.sh <site-packages>   (allowlist: $PIP_AUDIT_ALLOWLIST)
# A shim `pip-audit` records its arguments and exits with $SHIM_PIP_RC.
pshim="$work/shim-pip"
mkdir -p "$pshim" "$work/site"
cat >"$pshim/pip-audit" <<SHIM
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$work/pip-args.txt"
exit "\${SHIM_PIP_RC:-0}"
SHIM
chmod +x "$pshim/pip-audit"
pip_allow() { # <name> <line>: write an allowlist, print its path
	printf '# comment\n%s\n' "$2" >"$work/pip-$1.txt"
	echo "$work/pip-$1.txt"
}
day() { date -u -d "$(date -u +%F) $1" +%F; }
pi() { rm -f "$work/pip-args.txt"; PATH="$pshim:$PATH" PIP_AUDIT_ALLOWLIST="$1" "$pip_audit" "${@:2}"; }
pip_args() { # <name> <exact arguments the last run must have passed>
	local got
	got="$(cat "$work/pip-args.txt" 2>/dev/null || true)"
	if [ "$got" = "$2" ]; then echo "ok: $1"; else
		echo "FAIL: $1 -- pip-audit got '$got', want '$2'"
		fail=1
	fi
}
pip_empty="$(pip_allow empty '')"
pip_ok="$(pip_allow ok "CVE-2026-0001 $(day '+ 90 days') not used")"
expect "pip-audit: a clean audit passes" 0 "0 allowlisted" pi "$pip_empty" "$work/site"
pip_args "pip-audit: an empty allowlist ignores nothing" "--progress-spinner off --path $work/site"
expect "pip-audit: an entry 90 days ahead is accepted" 0 "1 allowlisted" pi "$pip_ok" "$work/site"
pip_args "pip-audit: only the listed advisory is ignored" "--progress-spinner off --path $work/site --ignore-vuln CVE-2026-0001"
expect "pip-audit: a finding still fails with an allowlist" 1 - env SHIM_PIP_RC=1 PATH="$pshim:$PATH" PIP_AUDIT_ALLOWLIST="$pip_ok" "$pip_audit" "$work/site"
expect "pip-audit: an entry due today is still valid" 0 - pi "$(pip_allow today "CVE-2026-0001 $(day '') not used")" "$work/site"
expect "pip-audit: an expired entry is an error" 3 "expired" pi "$(pip_allow old "CVE-2026-0001 $(day '- 1 day') not used")" "$work/site"
pip_args "pip-audit: an expired entry stops before the audit" ""
expect "pip-audit: an entry 91 days ahead is an error" 3 "more than 90 days ahead" pi "$(pip_allow far "CVE-2026-0001 $(day '+ 91 days') not used")" "$work/site"
expect "pip-audit: an entry with no date is an error" 3 "review-by date" pi "$(pip_allow nodate 'CVE-2026-0001 not used')" "$work/site"
expect "pip-audit: an entry with no reason is an error" 3 "reason" pi "$(pip_allow noreason "CVE-2026-0001 $(day '')")" "$work/site"
expect "pip-audit: an id that is not an advisory is an error" 3 "advisory id" pi "$(pip_allow badid "pillow $(day '') not used")" "$work/site"
expect "pip-audit: a missing allowlist is an error" 3 "allowlist" pi "$work/no-such.txt" "$work/site"
expect "pip-audit: a missing site-packages is an error" 3 "not found" pi "$pip_empty" "$work/no-such-site"

if [ "$fail" -ne 0 ]; then
	echo "security script self-test FAILED"
	exit 1
fi
echo "security script self-test passed"
