#!/usr/bin/env bash
# Tests for pins.sh on generated trees. Nothing is resolved over the network: `update`
# runs against a stub resolver.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
pins="$here/pins.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail=0

sha=3d3c42e5aac5ba805825da76410c181273ba90b1
old="sha256:$(printf 'a%.0s' {1..64})"
new="sha256:$(printf 'b%.0s' {1..64})"
day() { date -u -d "$(date -u +%F) $1" +%F; }
today="$(day '+ 0 days')"

# tree <name> [pin date]: a tree that keeps every rule; its path is left in $tree.
tree() {
	tree="$work/$1"
	local date="${2:-$today}" app
	mkdir -p "$tree/.github/workflows" "$tree/backend" "$tree/dashboard" "$tree/marketing"
	cat >"$tree/.github/workflows/ci.yml" <<EOF
jobs:
  a:
    steps:
      - uses: actions/checkout@$sha # v7.0.1
      - name: A named step
        uses: pnpm/action-setup@$sha # v6.1.1
      - uses: ./.github/actions/local
      # uses: commented/out@v1
EOF
	for app in backend dashboard marketing; do
		cat >"$tree/$app/Dockerfile" <<EOF
# pinned $date
FROM node:22-alpine@$old AS build
RUN true

FROM build AS dev
RUN true

FROM scratch AS empty

# pinned $date
FROM nginx:alpine@$old AS production
COPY --from=build /app /app
EOF
	done
}

expect() { # <name> <want rc> <needle|-> cmd...
	local name="$1" want="$2" needle="$3"
	shift 3
	local out rc=0
	out="$("$@" 2>&1)" || rc=$?
	if [ "$rc" -ne "$want" ]; then
		echo "FAIL: $name -- want rc=$want, got rc=$rc"
		echo "    ${out//$'\n'/$'\n'    }"
		fail=1
	elif [ "$needle" != "-" ] && ! grep -qF -- "$needle" <<<"$out"; then
		echo "FAIL: $name -- output lacks: $needle"
		echo "    ${out//$'\n'/$'\n'    }"
		fail=1
	else
		echo "ok:   $name"
	fi
}

# --- check --------------------------------------------------------------------------------

tree good
expect "a tree pinned throughout passes" 0 "2 actions, 6 base images" "$pins" check "$tree"

# refuses <name> <file> <sed expression> <needle>: one change to a good tree.
refuses() {
	tree "$1"
	sed -i "$3" "$tree/$2"
	expect "$1" 1 "$4" "$pins" check "$tree"
}
wf=.github/workflows/ci.yml
refuses "an action at a tag" $wf "s|checkout@$sha # v7.0.1|checkout@v7|" "ci.yml:4:"
refuses "an action at a branch" $wf "s|checkout@$sha # v7.0.1|checkout@main # v7.0.1|" "ci.yml:4:"
refuses "an action at a short commit" $wf "s|checkout@$sha|checkout@3d3c42e|" "ci.yml:4:"
refuses "a commit with no version comment" $wf "s|checkout@$sha # v7.0.1|checkout@$sha|" "ci.yml:4:"
refuses "a comment that is not a version" $wf "s|# v7.0.1|# latest|" "ci.yml:4:"
refuses "a named step at a tag" $wf "s|action-setup@$sha # v6.1.1|action-setup@v6|" "ci.yml:6:"
refuses "a container action without a digest" $wf "s|uses: ./.github/actions/local|uses: docker://alpine:3|" "ci.yml:7:"
refuses "an image without a digest" backend/Dockerfile "s|nginx:alpine@$old|nginx:alpine|" "backend/Dockerfile:11:"
refuses "an image without a tag" dashboard/Dockerfile "s|nginx:alpine@$old|nginx@$old|" "dashboard/Dockerfile:11:"
refuses "an image with no date above it" marketing/Dockerfile "0,/# pinned/s|# pinned .*|# the build stage|" "marketing/Dockerfile:2:"
refuses "an image named by a build argument" backend/Dockerfile "s|nginx:alpine@$old|\${BASE}|" "backend/Dockerfile:11:"
refuses "a lower-case from" backend/Dockerfile "s|^FROM nginx:alpine@$old|from nginx:alpine|" "backend/Dockerfile:11:"
refuses "a platform flag hiding a tag" backend/Dockerfile "s|^FROM nginx:alpine@$old|FROM --platform=linux/amd64 nginx:alpine|" "backend/Dockerfile:11:"

tree missing
rm "$tree/dashboard/Dockerfile"
expect "a Dockerfile that is not there is not a pass" 1 "dashboard/Dockerfile" "$pins" check "$tree"
tree noflows
rm "$tree/.github/workflows/ci.yml"
expect "no workflow is not a pass" 1 "no workflow" "$pins" check "$tree"

# --- due ----------------------------------------------------------------------------------

tree fresh "$(day '- 30 days')"
expect "a pin 30 days old is not due" 0 - "$pins" due "$tree"
if [ -z "$("$pins" due "$tree")" ]; then
	echo "ok:   and nothing is listed"
else
	echo "FAIL: a 30-day pin was listed"
	fail=1
fi
tree stale "$(day '- 31 days')"
expect "a pin 31 days old is listed" 0 "backend/Dockerfile: node:22-alpine pinned $(day '- 31 days')" "$pins" due "$tree"
expect "with every file that holds one" 0 "marketing/Dockerfile: nginx:alpine" "$pins" due "$tree"

# --- update -------------------------------------------------------------------------------

stub="$work/resolve"
cat >"$stub" <<EOF
#!/usr/bin/env bash
[ "\$1" != "\${STUB_FAIL_ON:-}" ] || exit 1
printf '%s\n' "\${STUB_DIGEST:-$new}"
EOF
chmod +x "$stub"

tree update "$(day '- 90 days')"
cp -R "$tree" "$work/before"
expect "update runs" 0 "node:22-alpine" env PINS_RESOLVER="$stub" "$pins" update "$tree"
changed="$(diff -r "$work/before" "$tree" | grep -c '^>' || true)"
if [ "$changed" = 12 ]; then
	echo "ok:   only digests and dates change (two lines a pin)"
else
	echo "FAIL: update changed $changed lines, want 12"
	diff -r "$work/before" "$tree" || true
	fail=1
fi
expect "the new digest is written" 0 - grep -q "FROM nginx:alpine@$new AS production" "$tree/backend/Dockerfile"
expect "and today's date" 0 - grep -q "^# pinned $today\$" "$tree/marketing/Dockerfile"
expect "the updated tree passes check" 0 - "$pins" check "$tree"
expect "and nothing is due" 0 - test -z "$("$pins" due "$tree")"

tree brokenresolver "$(day '- 90 days')"
# Only the last file holds this one, so the files before it resolve.
sed -i "s|nginx:alpine@|nginx:stable@|" "$tree/marketing/Dockerfile"
cp -R "$tree" "$work/broken-before"
expect "a resolver that fails fails the update" 1 - env PINS_RESOLVER="$stub" STUB_FAIL_ON=nginx:stable "$pins" update "$tree"
expect "and leaves every file as it was" 0 - diff -r "$work/broken-before" "$tree"
expect "a resolver that prints no digest fails the update" 1 "node:22-alpine" env PINS_RESOLVER="$stub" STUB_DIGEST=latest "$pins" update "$tree"
expect "and again changes nothing" 0 - diff -r "$work/broken-before" "$tree"

expect "an unknown command is an error" 2 "usage" "$pins" frobnicate "$tree"

exit "$fail"
