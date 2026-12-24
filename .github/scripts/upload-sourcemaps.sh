#!/usr/bin/env bash
# Uploads the dashboard's source maps to the error tracker, by release (lb-error-tracking).
#
#   upload-sourcemaps.sh <release>        run from the repository root, after the image push
#
# The maps come out of the Dockerfile's `sourcemaps` stage, built from the same cache as the
# image, so they match what was pushed. The served image holds none.
#
# Environment: TRACKER_URL and TRACKER_UPLOAD_TOKEN (repository secrets; the tracker's address
# and the token tracker-setup.sh printed), TOKENS_REPO_TOKEN for the build. While either tracker
# secret is unset nothing is built or sent. A failure is a warning and exit 0, and both docker
# calls have a time limit (UPLOAD_TIMEOUT: the upload's, in seconds): a dead monitor never
# blocks a deploy.
set -uo pipefail

# Telemetry, update checks and rewriting are off: the maps must describe the files as served.
image="getsentry/sentry-cli:4.9.0@sha256:515b091acc4582709f6aefe649223b7fa9236e38a0999640adf543d9d22b53f0"

release="${1:?usage: upload-sourcemaps.sh <release>}"
if [ -z "${TRACKER_URL:-}" ] || [ -z "${TRACKER_UPLOAD_TOKEN:-}" ]; then
	echo "source maps: not uploaded, the error tracker is not configured"
	exit 0
fi

warn() {
	echo "::warning::source maps were not uploaded: $1"
	exit 0
}

# Left for the runner to clean up with its temporary directory.
maps="$(mktemp -d "${RUNNER_TEMP:-/tmp}/sourcemaps.XXXXXX")" || warn "no temporary directory"

timeout -k 10 300 docker buildx build -f dashboard/Dockerfile --target sourcemaps \
	--secret id=tokens_token,env=TOKENS_REPO_TOKEN \
	--cache-from type=registry,ref=ghcr.io/kaleem-lms/dashboard:buildcache \
	--output "type=local,dest=${maps}" dashboard/ || warn "the export failed"

# Passed to the container by name, so neither is on a command line. v4 of the client reads the
# server from SENTRY_URL.
export SENTRY_URL="${TRACKER_URL}" SENTRY_AUTH_TOKEN="${TRACKER_UPLOAD_TOKEN}"
# --init: as the container's first process the client ignores the signal that ends it at the time
# limit, so a tracker that accepts a connection and never answers would hold the deploy.
# The trailing slash on the prefix matters: the client joins it to the file name as it is.
# shellcheck disable=SC2088  # "~" is the tracker's "any host", not a home directory
timeout -k 10 "${UPLOAD_TIMEOUT:-120}" docker run --rm --init -e SENTRY_URL -e SENTRY_AUTH_TOKEN \
	-e SENTRY_CLI_NO_TELEMETRY=1 -e SENTRY_CLI_NO_UPDATE_CHECK=1 -e DO_NOT_TRACK=1 \
	-v "${maps}:/maps:ro" \
	"${image}" sourcemap upload kaleem/staging-dashboard /maps/assets \
	--release "${release}" --url-prefix '~/assets/' --no-rewrite --no-wait ||
	warn "the upload failed"
