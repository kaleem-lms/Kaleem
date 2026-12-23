#!/usr/bin/env bash
# Tests for check-test-shards.sh. The `backend-test` job runs these before it trusts
# the checker with the shards' lists.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
check="${here}/check-test-shards.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
fail=0

# list <name> <id>...: writes one id per line and prints the file's path.
list() {
	local file="${work}/$1"
	shift
	if [ "$#" -gt 0 ]; then printf '%s\n' "$@" >"${file}"; else : >"${file}"; fi
	echo "${file}"
}

expect() { # <name> <want rc> <needle> cmd...
	local name="$1" want="$2" needle="$3"
	shift 3
	local out rc=0
	# No stdin: a checker that fell back to reading it must fail here, not hang.
	out="$("$@" 2>&1 </dev/null)" || rc=$?
	if [ "${rc}" -ne "${want}" ]; then
		echo "FAIL: ${name} -- want rc=${want}, got rc=${rc}"
		echo "${out}" | sed 's/^/    /'
		fail=1
	elif ! grep -qF -- "${needle}" <<<"${out}"; then
		echo "FAIL: ${name} -- output lacks: ${needle}"
		echo "${out}" | sed 's/^/    /'
		fail=1
	else
		echo "ok:   ${name}"
	fi
}

a='pkg/tests/test_a.py::test_one'
b='pkg/tests/test_a.py::test_two'
c='pkg/tests/test_b.py::test_three'
full="$(list full "${a}" "${b}" "${c}")"

expect "equal_lists_pass" 0 "3 tests ran, each exactly once" \
	"${check}" "${full}" "$(list r1 "${c}" "${a}")" "$(list r2 "${b}")"
expect "the_count_of_each_shard_is_shown" 0 "r1: 2" \
	"${check}" "${full}" "$(list r1 "${c}" "${a}")" "$(list r2 "${b}")"

expect "a_test_that_ran_in_no_shard_fails_and_is_named" 1 "did not run: ${b}" \
	"${check}" "${full}" "$(list r1 "${a}")" "$(list r2 "${c}")"
expect "a_test_the_collection_does_not_have_fails_and_is_named" 1 \
	"not in the collection, or ran more than once: pkg/tests/test_b.py::test_new" \
	"${check}" "${full}" "$(list r1 "${a}" "${b}")" "$(list r2 "${c}" 'pkg/tests/test_b.py::test_new')"
expect "a_test_in_two_shards_fails_and_is_named" 1 "ran more than once: ${a}" \
	"${check}" "${full}" "$(list r1 "${a}" "${b}")" "$(list r2 "${c}" "${a}")"

# The lists agree here, so only the empty-file check can refuse this.
expect "a_shard_that_ran_nothing_fails" 1 "ran no tests" \
	"${check}" "${full}" "$(list r1 "${a}" "${b}" "${c}")" "$(list r2)"
expect "a_missing_ran_file_fails" 1 "ran no tests" \
	"${check}" "${full}" "$(list r1 "${a}" "${b}" "${c}")" "${work}/never-written"
expect "an_empty_full_list_fails" 1 "full collection is empty or missing" \
	"${check}" "$(list none)" "$(list r1 "${a}")"
expect "a_missing_full_list_fails" 1 "full collection is empty or missing" \
	"${check}" "${work}/never-written" "$(list r1 "${a}")"
expect "no_ran_files_fails" 1 "no shard lists" "${check}" "${full}"
expect "no_arguments_fails" 1 "full collection is empty or missing" "${check}"

# Parametrized ids hold spaces, brackets, quotes, backslashes and globs.
s1='pkg/tests/test_c.py::test_value[two words]'
s2='pkg/tests/test_c.py::test_value[  padded  ]'
s3="pkg/tests/test_c.py::test_value[a'b\"c \\u0645 *]"
spaced="$(list spaced "${s1}" "${s2}" "${s3}")"
expect "ids_with_spaces_and_quotes_compare_whole" 0 "3 tests ran, each exactly once" \
	"${check}" "${spaced}" "$(list r1 "${s2}" "${s3}")" "$(list r2 "${s1}")"
expect "ids_differing_only_in_spaces_are_different" 1 "did not run: ${s2}" \
	"${check}" "${spaced}" "$(list r1 'pkg/tests/test_c.py::test_value[ padded ]' "${s3}")" "$(list r2 "${s1}")"

exit "${fail}"
