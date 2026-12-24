#!/usr/bin/env bash
# detect-changes.sh — Emit the CI build matrix: one entry per package, distro and arch.
# Usage: detect-changes.sh --mode push|dispatch|distro|all [--since <commit>] [--package <name>] [--distro <name>] [--channel <name>]
#
# push takes the packages whose version or revision changed since a commit, the previous one by default.
# --channel replaces the channel that versions.yml gives each package.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=lib/metadata.sh
source "${SCRIPT_DIR}/lib/metadata.sh"
# shellcheck source=lib/deb.sh
source "${SCRIPT_DIR}/lib/deb.sh"

require_cmd yq jq git

MODE=""
SINCE="HEAD~1"
PACKAGE=""
DISTRO=""
CHANNEL=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)    MODE="$2";    shift 2 ;;
    --since)   SINCE="$2";   shift 2 ;;
    --package) PACKAGE="$2"; shift 2 ;;
    --distro)  DISTRO="$2";  shift 2 ;;
    --channel) CHANNEL="$2"; shift 2 ;;
    *) die "unknown argument: $1" ;;
  esac
done

cd "$(repo_root)" || die "cannot enter repo root"

# "<package> <version>-<revision>" lines of a versions.yml.
package_versions() {
  yq e 'to_entries | .[] | .key + " " + .value.version + "-" + (.value.revision // 1 | tostring)' "$1"
}

changed_packages() {
  local previous

  previous="$(mktemp)"
  git show "${SINCE}:versions.yml" > "$previous" || die "cannot read versions.yml at ${SINCE}"

  comm -13 <(package_versions "$previous" | sort) <(package_versions versions.yml | sort) | cut -d' ' -f1
  rm -f "$previous"
}

selected_packages() {
  case "$MODE" in
    push)
      changed_packages
      ;;
    dispatch)
      pkg_all_keys | grep -xF -- "$PACKAGE" || die "package '${PACKAGE}' not found in versions.yml"
      ;;
    distro | all)
      pkg_all_keys
      ;;
    *)
      die "--mode must be push, dispatch, distro or all"
      ;;
  esac
}

# One JSON object per build of a package.
package_builds() {
  local package="$1"
  local version type package_arch channel frozen_suites distro arch

  version=$(pkg_version "$package")
  type=$(pkg_type "$package")
  package_arch=$(pkg_arch "$package")
  channel="${CHANNEL:-$(pkg_channel "$package")}"
  frozen_suites=$(pkg_frozen_suites "$package")

  while IFS= read -r distro; do
    if [[ "$MODE" == "distro" && "$distro" != "$DISTRO" ]]; then
      continue
    fi

    if grep -qxF "$(matrix_suite "$distro")" <<< "$frozen_suites"; then
      info "Skip: ${package} is frozen on ${distro}" >&2
      continue
    fi

    while IFS= read -r arch; do
      if ! deb_control_arch "$package_arch" "$arch" > /dev/null; then
        continue
      fi

      jq -cn \
        --arg package "$package" \
        --arg type "$type" \
        --arg distro "$distro" \
        --arg arch "$arch" \
        --arg tag "${package}-${version}" \
        --arg channel "$channel" \
        '$ARGS.named'
    done < <(matrix_arches "$distro")
  done < <(pkg_distros "$package")
}

PACKAGES=$(selected_packages)

MATRIX=$(
  while IFS= read -r package; do
    if [[ -n "$package" ]]; then
      package_builds "$package"
    fi
  done <<< "$PACKAGES" | jq -cs '{include: .}'
)

info "Builds: $(jq '.include | length' <<< "$MATRIX")"
jq -r '.include[] | "     \(.tag) \(.distro) \(.arch) (\(.channel))"' <<< "$MATRIX"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  echo "matrix=${MATRIX}" >> "$GITHUB_OUTPUT"
fi
