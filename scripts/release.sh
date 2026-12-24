#!/usr/bin/env bash
# release.sh — Publish files as assets of a GitHub release, created when missing.
# Usage: release.sh <tag> <file>...
#
# The release is a draft until every file is there.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

require_cmd gh

[[ $# -ge 2 ]] || die "Usage: release.sh <tag> <file>..."

TAG="$1"
shift

# Uploads of large files fail now and then.
upload() {
  local file="$1"
  local name attempt

  name="$(basename "$file")"

  for attempt in 1 2 3; do
    if gh release upload "$TAG" "$file" --clobber; then
      step "Uploaded ${name}"
      return
    fi

    warn "upload of ${name} failed (attempt ${attempt} of 3)"
    sleep $((attempt * 10))
  done

  die "upload of ${name} failed"
}

if ! gh release view "$TAG" >/dev/null 2>&1; then
  info "Creating the release ${TAG}"
  gh release create "$TAG" --draft --title "$TAG" --notes ""
fi

for file in "$@"; do
  upload "$file"
done

gh release edit "$TAG" --draft=false --latest
