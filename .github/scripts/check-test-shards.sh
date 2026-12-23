#!/usr/bin/env bash
# Every backend test ran in exactly one shard.
#
#   check-test-shards.sh <full-list> <ran-file>...
#
# <full-list> is a whole collection, made without `--shard`; each <ran-file> holds the
# ids one shard actually ran (`pytest --ran-file`). One id per line. Passes only when
# the ran files together hold exactly the full list: nothing missing, nothing extra,
# nothing twice, and no shard with no tests at all.
set -euo pipefail

refuse() {
	echo "::error::$*"
	exit 1
}

full="${1:-}"
[ -s "${full}" ] || refuse "the full collection is empty or missing: ${full:-<not given>}"
shift
[ "$#" -gt 0 ] || refuse "no shard lists were given"

for ran in "$@"; do
	[ -s "${ran}" ] || refuse "a shard ran no tests, or its list is missing: ${ran}"
	echo "$(basename "${ran}"): $(grep -c '' "${ran}")"
done

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
# The C locale compares bytes. No `uniq`: a test that ran twice must show as a difference.
LC_ALL=C sort -- "${full}" >"${work}/full"
LC_ALL=C sort -- "$@" >"${work}/ran"

rc=0
diff "${work}/full" "${work}/ran" >"${work}/diff" || rc=$?
case "${rc}" in
0) echo "$(grep -c '' "${work}/full") tests ran, each exactly once" ;;
1)
	sed -n -e 's/^< /did not run: /p' \
		-e 's/^> /not in the collection, or ran more than once: /p' "${work}/diff"
	refuse "what the shards ran is not the full collection (ids above)"
	;;
*) refuse "diff failed with ${rc}" ;;
esac
