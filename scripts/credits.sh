#!/usr/bin/env bash
# credits.sh — Write what omakasui.org/apt says of each package in the archive.
# Usage: credits.sh <dir>
#
# <dir> is a checkout of the archive branch. Tabs separate the fields:
#   index/credits.tsv  <package> <licence> <source> <authors>
#   index/frozen.tsv   <package> <suite> <date> <reason>

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=lib/metadata.sh
source "${SCRIPT_DIR}/lib/metadata.sh"
# shellcheck source=lib/deb.sh
source "${SCRIPT_DIR}/lib/deb.sh"

require_cmd yq

[[ $# -eq 1 && -f "$1/index/packages.tsv" ]] || die "Usage: credits.sh <dir>"

INDEX_DIR="$1/index"

# "<package> <recipe>" for every package in the archive. The recipe is in the
# path of the file, pool/<recipe>-<version>/<file>: the longest key that fits,
# as bitwarden-cli-1.0 fits bitwarden too.
published_packages() {
  awk '
    NR == FNR { recipes[$1]; next }

    {
      split($5, path, "/")
      recipe = ""

      for (key in recipes) {
        if (index(path[2], key "-") == 1 && length(key) > length(recipe)) {
          recipe = key
        }
      }

      if (recipe != "") {
        print $3, recipe
      }
    }
  ' <(pkg_all_keys) "${INDEX_DIR}/packages.tsv" | LC_ALL=C sort -u
}

: > "${INDEX_DIR}/credits.tsv"
: > "${INDEX_DIR}/frozen.tsv"

while read -r package recipe; do
  credit="$(copyright_credit "$(pkg_copyright_file "$recipe")")"
  printf '%s\t%s\n' "$package" "$credit" >> "${INDEX_DIR}/credits.tsv"

  while IFS= read -r suite; do
    date="$(yq e ".${recipe}.frozen.${suite}.date" "${REPO_ROOT}/versions.yml")"
    reason="$(yq e ".${recipe}.frozen.${suite}.reason" "${REPO_ROOT}/versions.yml")"
    printf '%s\t%s\t%s\t%s\n' "$package" "$suite" "$date" "$reason" >> "${INDEX_DIR}/frozen.tsv"
  done < <(pkg_frozen_suites "$recipe")
done < <(published_packages)

info "$(wc -l < "${INDEX_DIR}/credits.tsv") packages credited"
