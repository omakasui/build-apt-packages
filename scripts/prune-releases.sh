#!/usr/bin/env bash
# prune-releases.sh — Delete the releases that no client of the archive needs any more.
# Usage: prune-releases.sh <archive dir> [--dry-run]
#
# The needed ones are named by the metadata, superseded indexes included: a
# client may still hold one for as long as by-hash keeps it.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

require_cmd gh

ARCHIVE_DIR="${1:-}"
DRY_RUN="${2:-}"

[[ -d "$ARCHIVE_DIR/dists" ]] || die "'${ARCHIVE_DIR}' is not a checkout of the archive branch"
[[ -z "$DRY_RUN" || "$DRY_RUN" == "--dry-run" ]] || die "unknown argument: ${DRY_RUN}"

export LC_ALL=C

# Filename: pool/<tag>/<file>
NEEDED=$(grep -rhI '^Filename: pool/' "$ARCHIVE_DIR/dists" | cut -d/ -f2 | sort -u || true)
[[ -n "$NEEDED" ]] || die "the archive names no release: not deleting them all"

RELEASES=$(gh release list --exclude-drafts --limit 1000 --json tagName --jq '.[].tagName' | sort -u)
mapfile -t UNNEEDED < <(comm -13 <(echo "$NEEDED") <(echo "$RELEASES"))

for tag in "${UNNEEDED[@]}"; do
  if [[ -n "$DRY_RUN" ]]; then
    step "Would delete ${tag}"
    continue
  fi

  step "Deleting ${tag}"
  gh release delete "$tag" --yes --cleanup-tag
done

info "${#UNNEEDED[@]} release(s) no longer needed"
