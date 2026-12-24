#!/usr/bin/env bash
# lib/metadata.sh — YAML metadata helpers. Source after common.sh.

pkg_version() {
  local key="$1" ver
  ver=$(yq e ".${key}.version // \"\"" "$(repo_root)/versions.yml")
  [[ -n "$ver" && "$ver" != "null" ]] || die "${key} not found in versions.yml"
  echo "$ver"
}

# Raised by hand when the recipe changes and the version stays.
pkg_revision() {
  yq e ".${1}.revision // 1" "$(repo_root)/versions.yml"
}

# Channel a push publishes to.
pkg_channel() {
  if [[ "$(yq e ".${1}.stable_release // false" "$(repo_root)/versions.yml")" == "true" ]]; then
    echo "stable"
  else
    echo "dev"
  fi
}

pkg_depends_on() {
  yq e ".${1}.depends_on | join(\",\")" "$(repo_root)/versions.yml"
}

# Suites where the package keeps an older version, one per line.
pkg_frozen_suites() {
  yq e ".${1}.frozen // {} | keys | .[]" "$(repo_root)/versions.yml"
}

pkg_all_keys() {
  yq e 'keys | .[]' "$(repo_root)/versions.yml"
}

_pkg_yaml() {
  local f
  f="$(repo_root)/packages/${1}/package.yml"
  [[ -f "$f" ]] || die "packages/${1}/package.yml not found"
  echo "$f"
}

pkg_field() {
  local yaml default="${3:-}"
  yaml=$(_pkg_yaml "$1")
  local val
  val=$(yq e "$2" "$yaml")
  [[ "$val" == "null" || -z "$val" ]] && val="$default"
  echo "$val"
}

pkg_type()        { pkg_field "$1" '.type // "build"'; }
pkg_arch()        { pkg_field "$1" '.arch // ""'; }
pkg_layer_cache() { pkg_field "$1" '.layer_cache // false' "false"; }

pkg_produces() {
  local yaml
  yaml=$(_pkg_yaml "$1")
  local names
  mapfile -t names < <(yq e '.produces // [] | .[]' "$yaml")
  if [[ ${#names[@]} -eq 0 ]]; then
    echo "$1"
  else
    printf '%s\n' "${names[@]}"
  fi
}

# A repackage recipe assembles its .deb itself, and has no debian/.
pkg_copyright_file() {
  local folder="debian"

  if [[ "$(pkg_type "$1")" == "repackage" ]]; then
    folder="packaging"
  fi

  echo "$(repo_root)/packages/${1}/${folder}/copyright"
}

pkg_distros() {
  local yaml
  yaml=$(_pkg_yaml "$1")
  yq e '.distros[]' "$yaml"
}

# Arch-specific URL wins over the generic one. Passthrough packages only.
pkg_source_url() {
  local yaml url
  yaml=$(_pkg_yaml "$1")
  url=$(yq e ".source.url_${2} // \"\"" "$yaml")
  [[ -z "$url" || "$url" == "null" ]] && url=$(yq e '.source.url // ""' "$yaml")
  [[ -n "$url" && "$url" != "null" ]] || \
    die "No source URL in ${yaml}. Set source.url or source.url_${2}."
  echo "$url"
}

# Arch keys of a passthrough package's upstream files, one per line: "all" or
# the package's single arch when package.yml sets one, otherwise every arch its
# distros build for. versions.yml pins one sha256 per key.
pkg_source_arches() {
  local key="$1" pkg_arch distro

  pkg_arch=$(pkg_arch "$key")
  if [[ -n "$pkg_arch" ]]; then
    echo "$pkg_arch"
    return
  fi

  while IFS= read -r distro; do
    matrix_arches "$distro"
  done < <(pkg_distros "$key") | sort -u
}

# Upstream URL of one arch key at one version. Arch "all" downloads as amd64,
# as the build does.
pkg_source_url_for() {
  local key="$1" arch_key="$2" version="$3"
  local download_arch="$arch_key"
  local url

  if [[ "$arch_key" == "all" ]]; then
    download_arch="amd64"
  fi

  url=$(pkg_source_url "$key" "$download_arch")
  url="${url//@VERSION@/${version}}"
  url="${url//@ARCH@/${download_arch}}"
  echo "$url"
}

# Pinned sha256 of the upstream file for one arch key; empty when missing.
pkg_source_sha256() {
  local val
  val=$(yq e ".${1}.sha256.${2} // \"\"" "$(repo_root)/versions.yml")
  [[ "$val" == "null" ]] && val=""
  echo "$val"
}

matrix_base_image() {
  local val
  val=$(yq e ".distros.${1}.base_image // \"\"" "$(repo_root)/build-matrix.yml")
  [[ -n "$val" && "$val" != "null" ]] || die "distro '${1}' not found in build-matrix.yml"
  echo "$val"
}

matrix_suite() {
  local val
  val=$(yq e ".distros.${1}.suite // \"\"" "$(repo_root)/build-matrix.yml")
  [[ -n "$val" && "$val" != "null" ]] || die "distro '${1}' not found in build-matrix.yml"
  echo "$val"
}

matrix_default_distro() {
  yq e '.distros | keys | .[0]' "$(repo_root)/build-matrix.yml"
}

matrix_distro_keys() {
  yq e '.distros | keys | .[]' "$(repo_root)/build-matrix.yml"
}

matrix_arches() {
  yq e ".distros.${1}.architectures[]" "$(repo_root)/build-matrix.yml"
}