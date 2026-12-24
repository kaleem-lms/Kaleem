#!/usr/bin/env bash
# Third-party code is named by what it is, not by a label that can be moved: GitHub actions
# by commit, base images by digest. The version stays readable beside each one.
#
#   pins.sh check  [root]   fail on anything unpinned (offline)
#   pins.sh due    [root]   list image pins older than 30 days
#   pins.sh update [root]   resolve each image tag again, rewrite its digest and date
#
# An action:  uses: owner/repo@<40-hex commit> # vX.Y.Z
# An image:   # pinned YYYY-MM-DD
#             FROM name:tag@sha256:<index digest> [AS stage]
#
# Actions are updated by Dependabot and images by `update`; docs/runbook/ci.md has both.
# PINS_RESOLVER names a command that takes name:tag and prints its digest (tests use it).
set -euo pipefail

command="${1:-}"
root="${2:-.}"
due_after_days=30
# The images the deploy builds. They must be there, so an empty checkout cannot pass.
required=(backend/Dockerfile dashboard/Dockerfile marketing/Dockerfile)

case "$command" in
	check | due | update) ;;
	*)
		echo "usage: pins.sh check|due|update [root]" >&2
		exit 2
		;;
esac

for file in "${required[@]}"; do
	[ -f "$root/$file" ] || {
		echo "FAIL: $file is not there; check out the submodules" >&2
		exit 1
	}
done
shopt -s nullglob
workflows=("$root"/.github/workflows/*.yml "$root"/.github/workflows/*.yaml)
[ "${#workflows[@]}" -gt 0 ] || {
	echo "FAIL: no workflow under .github/workflows" >&2
	exit 1
}
mapfile -t dockerfiles < <(
	for dir in backend dashboard marketing infra tokens; do
		[ ! -d "$root/$dir" ] || find "$root/$dir" -maxdepth 3 -name 'Dockerfile*' -not -path '*/node_modules/*'
	done | sort
)

failed=0 actions=0 images=0
bad() {
	echo "FAIL: $1"
	failed=1
}

# scan_images <file> <callback>: call `callback <file> <line number> <image> <date>` for
# every FROM that takes an image from outside the file. <date> is the `# pinned` date on
# the line above, or empty.
# shellcheck disable=SC2094  # the callbacks read the path as a name, never the file
scan_images() {
	local file="$1" callback="$2" line previous="" number=0 image date stages=" "
	while IFS= read -r line || [ -n "$line" ]; do
		number=$((number + 1))
		if [[ "$line" =~ ^[[:space:]]*[Ff][Rr][Oo][Mm][[:space:]]+(--platform=[^[:space:]]+[[:space:]]+)?([^[:space:]]+)([[:space:]]+[Aa][Ss][[:space:]]+([^[:space:]]+))? ]]; then
			image="${BASH_REMATCH[2]}"
			local stage="${BASH_REMATCH[4]}"
			if [ "$image" != scratch ] && [[ "$stages" != *" $image "* ]]; then
				date=""
				[[ "$previous" =~ ^#\ pinned\ ([0-9]{4}-[0-9]{2}-[0-9]{2})$ ]] && date="${BASH_REMATCH[1]}"
				"$callback" "$file" "$number" "$image" "$date"
			fi
			[ -z "$stage" ] || stages+="$stage "
		fi
		previous="$line"
	done <"$file"
}

# is_pinned <image>: name:tag@sha256:<digest>, leaving name:tag in $tagged.
is_pinned() {
	[[ "$1" =~ ^([^@[:space:]\$]+:[A-Za-z0-9_][A-Za-z0-9._-]*)@sha256:[0-9a-f]{64}$ ]] || return 1
	tagged="${BASH_REMATCH[1]}"
}

check_image() {
	local where="${1#"$root"/}:$2"
	images=$((images + 1))
	if ! is_pinned "$3"; then
		bad "$where: $3 is not name:tag@sha256:<digest>"
	elif [ -z "$4" ]; then
		bad "$where: $3 has no '# pinned YYYY-MM-DD' line above it"
	fi
}

check_actions() {
	local file="$1" line number=0 value comment where
	while IFS= read -r line || [ -n "$line" ]; do
		number=$((number + 1))
		[[ "$line" =~ ^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]*([^[:space:]#]+)([[:space:]]+#[[:space:]]*(.*[^[:space:]]))?[[:space:]]*$ ]] || continue
		value="${BASH_REMATCH[2]//[\"\']/}"
		comment="${BASH_REMATCH[4]}"
		where="${file#"$root"/}:$number"
		[[ "$value" != ./* ]] || continue
		actions=$((actions + 1))
		if [[ "$value" == docker://* ]]; then
			[[ "$value" =~ @sha256:[0-9a-f]{64}$ ]] || bad "$where: $value has no digest"
		elif ! [[ "$value" =~ ^[^@]+/[^@]+@[0-9a-f]{40}$ ]]; then
			bad "$where: $value is not pinned by a full commit"
		elif ! [[ "$comment" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
			bad "$where: $value has no '# vX.Y.Z' comment"
		fi
	done <"$file"
}

cutoff="$(date -u -d "$(date -u +%F) - $due_after_days days" +%F)"
list_due() {
	is_pinned "$3" || return 0
	if [ -n "$4" ] && [[ "$4" < "$cutoff" ]]; then
		echo "${1#"$root"/}: $tagged pinned $4"
	fi
}

declare -A digests=()
resolve() {
	if [ -n "${PINS_RESOLVER:-}" ]; then
		"$PINS_RESOLVER" "$1"
	else
		docker buildx imagetools inspect "$1" --format '{{.Manifest.Digest}}'
	fi
}
collect() {
	is_pinned "$3" || return 0
	[ -z "${digests[$tagged]:-}" ] || return 0
	local digest
	if ! digest="$(resolve "$tagged")" || ! [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
		echo "FAIL: could not resolve $tagged; nothing was changed" >&2
		exit 1
	fi
	digests[$tagged]="$digest"
	echo "$tagged $digest"
}

declare -A new_lines=()
plan_line() {
	is_pinned "$3" || return 0
	new_lines[$2]="$3 $tagged@${digests[$tagged]}"
}

rewrite() {
	local file="$1" line number=0 old new today
	local -a lines=()
	today="$(date -u +%F)"
	new_lines=()
	scan_images "$file" plan_line
	while IFS= read -r line || [ -n "$line" ]; do
		number=$((number + 1))
		if [ -n "${new_lines[$number]:-}" ]; then
			read -r old new <<<"${new_lines[$number]}"
			line="${line/"$old"/"$new"}"
			if [ "${#lines[@]}" -gt 0 ] && [[ "${lines[-1]}" == "# pinned "* ]]; then
				lines[-1]="# pinned $today"
			fi
		fi
		lines+=("$line")
	done <"$file"
	printf '%s\n' "${lines[@]}" >"$file"
}

case "$command" in
	check)
		for file in "${workflows[@]}"; do check_actions "$file"; done
		for file in "${dockerfiles[@]}"; do scan_images "$file" check_image; done
		[ "$failed" -eq 0 ] || {
			echo "See docs/runbook/ci.md, \"Pinned actions and base images\"."
			exit 1
		}
		echo "OK: $actions actions, $images base images pinned"
		;;
	due)
		for file in "${dockerfiles[@]}"; do scan_images "$file" list_due; done
		;;
	update)
		for file in "${dockerfiles[@]}"; do scan_images "$file" collect; done
		for file in "${dockerfiles[@]}"; do rewrite "$file"; done
		;;
esac
