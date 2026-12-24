#!/bin/bash
# Maintains the APT archive of archive.yml in a checkout of the archive branch:
# add, promote and remove change the index, build writes the signed metadata,
# push publishes it.
#
#   archive add <dir> <distro> <stable|dev> <tag> <deb>...
#                             register packages, assets of the release <tag>
#   archive promote <dir> [--target <path>] [<name>...]
#                             dev entries to stable: all, or the ones named by
#                             binary (elephant-files) or by package (elephant)
#   archive remove <dir> <target> <name> [<channel>]
#                             drop a package from a target
#   archive build <dir> [--sign]
#                             Packages, by-hash, Release and InRelease
#   archive push <dir> <message>
#                             commit and push the checkout
#
# The index, index/packages.tsv, holds one line per package and channel:
#   <target> <arch> <name> <version> <filename> <size> <md5> <sha1> <sha256> <control_b64> <channel>
# <filename> is relative to the target's base, as in Packages: pool/<tag>/<file>,
# which the Worker redirects to the release asset.
#
# ARCHIVE_KEY signs instead of the archive's key, for tests.

set -euo pipefail

repo_dir="$(dirname -- "$(dirname -- "$(readlink -f -- "$0")")")"
archive_file="$repo_dir/archive.yml"
index_key="index/packages.tsv"
superseded_key="index/superseded.tsv"

# Indexes replaced by a publication stay this long, for clients that read the
# InRelease naming them.
retain_days="${ARCHIVE_RETAIN_DAYS:-2}"

usage() {
  sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 1
}

die() {
  echo "archive: $*" >&2
  exit 1
}

# --- configuration -----------------------------------------------------------

config() {
  local query="$1"

  yq -e "$query" "$archive_file"
}

target_paths() {
  config '.targets[].path'
}

target_of_distro() {
  local distro="$1"

  config ".targets.\"$distro\".path" 2>/dev/null || die "archive.yml has no target for $distro"
}

target_label() {
  local target="$1"

  config ".targets[] | select(.path == \"$target\") | .label"
}

# omabuntu/noble -> omabuntu; a target without a folder has an empty base.
target_base() {
  local target="$1"

  if [[ $target == */* ]]; then
    echo "${target%/*}"
  fi
}

target_suite() {
  echo "${1##*/}"
}

# The path in the checkout of a path relative to a target's base.
base_path() {
  local base="$1" path="$2"

  if [[ -n $base ]]; then
    echo "$base/$path"
  else
    echo "$path"
  fi
}

# --- index -------------------------------------------------------------------

index_file() {
  local dir="$1"

  if [[ ! -f $dir/$index_key ]]; then
    die "$dir has no index: not a checkout of the archive branch"
  fi

  echo "$dir/$index_key"
}

# Writes the index back sorted, so its diffs stay readable.
replace_index() {
  local index="$1" new_rows="$2"

  LC_ALL=C sort -k1,1 -k3,3 -k2,2 -k11,11 "$new_rows" >"$index"
  rm -f "$new_rows"
}

# A version is published once: other bytes under it would never reach the
# systems that have it, and would fail the clients holding its index. An older
# one is a publication that comes late, and would undo a newer one.
check_version() {
  local index="$1" target="$2" name="$3" version="$4" arch="$5" sha256="$6"
  local published_arch published_version published_sha256

  while read -r published_arch published_version published_sha256; do
    if dpkg --compare-versions "$version" lt "$published_version"; then
      die "$target already has $name $published_version, newer than $version"
    fi

    if [[ $published_arch == "$arch" && $published_version == "$version" && $published_sha256 != "$sha256" ]]; then
      die "$name $version is already published in $target with other content: raise the version, or its revision"
    fi
  done < <(awk -v target="$target" -v name="$name" '$1 == target && $3 == name { print $2, $4, $9 }' "$index")
}

add_package() {
  local index="$1" target="$2" channel="$3" tag="$4" deb="$5"
  local name version arch file sha256 rows

  name="$(dpkg-deb -f "$deb" Package)"
  version="$(dpkg-deb -f "$deb" Version)"
  arch="$(dpkg-deb -f "$deb" Architecture)"
  file="$(basename "$deb")"
  sha256="$(sha256sum "$deb" | cut -d' ' -f1)"

  # GitHub renames an asset with any other character, and the index would
  # name a file that does not exist.
  if [[ ! $file =~ ^[A-Za-z0-9._+-]+$ ]]; then
    die "$file cannot be the name of a release asset"
  fi

  check_version "$index" "$target" "$name" "$version" "$arch" "$sha256"

  # A package has an entry per architecture, or a single one for all of them.
  # A stable entry replaces the dev one too, which is never newer.
  rows="$(mktemp)"
  awk -v target="$target" -v arch="$arch" -v name="$name" -v channel="$channel" '
    function replaced() {
      return $1 == target && $3 == name &&
        ($2 == arch || $2 == "all" || arch == "all") &&
        ($11 == channel || channel == "stable")
    }
    !replaced()
  ' "$index" >"$rows"
  printf '%s %s %s %s %s %s %s %s %s %s %s\n' \
    "$target" "$arch" "$name" "$version" "pool/$tag/$file" \
    "$(stat -c %s "$deb")" \
    "$(md5sum "$deb" | cut -d' ' -f1)" \
    "$(sha1sum "$deb" | cut -d' ' -f1)" \
    "$sha256" \
    "$(dpkg-deb -f "$deb" | base64 -w0)" \
    "$channel" >>"$rows"
  replace_index "$index" "$rows"

  echo "archive: $target $name $version ($channel)"
}

cmd_add() {
  local dir="$1" distro="$2" channel="$3" tag="$4"
  shift 4

  local index target deb

  if [[ $channel != stable && $channel != dev ]]; then
    die "channel must be stable or dev: $channel"
  fi

  index="$(index_file "$dir")"
  target="$(target_of_distro "$distro")"

  for deb in "$@"; do
    add_package "$index" "$target" "$channel" "$tag" "$deb"
  done
}

cmd_promote() {
  local dir="$1"
  shift

  local index target="" names=() rows promoted

  index="$(index_file "$dir")"

  if [[ ${1:-} == --target ]]; then
    target="${2:?target}"
    shift 2
  fi
  names=("$@")

  # A promoted entry replaces the stable one of its architecture. One for all
  # architectures replaces every other, and the other way round.
  rows="$(mktemp)"
  awk -v target="$target" -v names="${names[*]}" '
    BEGIN {
      count = split(names, list, " ")
      for (i = 1; i <= count; i++) {
        wanted[list[i]] = 1
      }
    }
    # The package is in the tag: pool/<package>-<version>/<deb> or
    # pool/<package>/v<version>/<deb>.
    function package_name(   name) {
      name = $5
      sub(/^pool\//, "", name)
      sub(/[-\/]v?[0-9].*$/, "", name)
      return name
    }
    function selected() {
      return (target == "" || $1 == target) &&
        (count == 0 || ($3 in wanted) || (package_name() in wanted))
    }
    function replaced() {
      return (($1, $2, $3) in promoted) || (($1, "all", $3) in promoted) ||
        ($2 == "all" && ($1, "any", $3) in promoted)
    }
    FNR == NR {
      if ($11 == "dev" && selected()) {
        promoted[$1, $2, $3] = 1
        promoted[$1, "any", $3] = 1
      }
      next
    }
    $11 == "dev" && selected() {
      $11 = "stable"
      print
      next
    }
    $11 == "dev" || !replaced()
  ' "$index" "$index" >"$rows"

  promoted="$(awk '$11 == "dev"' "$index" | wc -l)"
  replace_index "$index" "$rows"
  promoted=$((promoted - $(awk '$11 == "dev"' "$index" | wc -l)))

  if ((promoted == 0)); then
    die "nothing to promote"
  fi
  echo "archive: promoted $promoted entries"
}

cmd_remove() {
  local dir="$1" target="$2" name="$3" channel="${4:-}"
  local index rows before

  index="$(index_file "$dir")"
  before="$(wc -l <"$index")"

  rows="$(mktemp)"
  awk -v target="$target" -v name="$name" -v channel="$channel" \
    '!($1 == target && $3 == name && (channel == "" || $11 == channel))' "$index" >"$rows"
  replace_index "$index" "$rows"

  if (($(wc -l <"$index") == before)); then
    die "$name is not in $target"
  fi
  echo "archive: removed $name from $target"
}

# --- metadata ----------------------------------------------------------------

# The entries of one published suite, one index line each: the stable ones,
# and for dev the dev ones over them. Architecture all goes in every binary-*.
suite_rows() {
  local index="$1" target="$2" arch="$3" channel="$4"

  awk -v target="$target" -v arch="$arch" -v channel="$channel" '
    $1 != target || ($2 != arch && $2 != "all") {
      next
    }
    FNR == NR {
      if ($11 == "dev") {
        overridden[$3] = 1
      }
      next
    }
    $11 == channel || (channel == "dev" && $11 == "stable" && !($3 in overridden)) {
      print
    }
  ' "$index" "$index" | sort -k3,3
}

write_packages() {
  local index="$1" target="$2" arch="$3" channel="$4" packages="$5"
  local row_arch name version filename size md5 sha1 sha256 control

  : >"$packages"

  while read -r _ row_arch name version filename size md5 sha1 sha256 control _; do
    {
      printf 'Package: %s\nVersion: %s\nArchitecture: %s\n' "$name" "$version" "$row_arch"
      base64 -d <<<"$control" | grep -v -E '^(Package|Version|Architecture):|^$'
      printf 'Filename: %s\nSize: %s\nMD5sum: %s\nSHA1: %s\nSHA256: %s\n\n' \
        "$filename" "$size" "$md5" "$sha1" "$sha256"
    } >>"$packages"
  done < <(suite_rows "$index" "$target" "$arch" "$channel")
}

# Each index is also kept under its hash, so a client reading an InRelease
# that was just replaced still finds the Packages it lists.
write_by_hash() {
  local binary_dir="$1" file hash_file

  mkdir -p "$binary_dir/by-hash/SHA256"

  for file in "$binary_dir"/Packages "$binary_dir"/Packages.gz "$binary_dir"/Packages.xz; do
    hash_file="$binary_dir/by-hash/SHA256/$(sha256sum "$file" | cut -d' ' -f1)"
    cp "$file" "$hash_file"
    current_by_hash[$hash_file]=1
  done
}

# Drops the by-hash files superseded for longer than the retention. A checkout
# keeps no file times, so index/superseded.tsv records when each one was
# replaced: "<epoch seconds> <path>".
expire_by_hash() {
  local dir="$1" now cutoff epoch path hash_file still_kept
  local -A superseded=()

  now="$(date +%s)"
  cutoff=$((now - retain_days * 86400))
  still_kept="$(mktemp)"

  if [[ -f $dir/$superseded_key ]]; then
    while read -r epoch path; do
      superseded[$path]="$epoch"
    done <"$dir/$superseded_key"
  fi

  while read -r hash_file; do
    if [[ -n ${current_by_hash[$hash_file]:-} ]]; then
      continue
    fi

    path="${hash_file#"$dir"/}"
    epoch="${superseded[$path]:-$now}"

    if ((epoch < cutoff)); then
      rm -f "$hash_file"
    else
      echo "$epoch $path" >>"$still_kept"
    fi
  done < <(find "$dir" -path '*/by-hash/SHA256/*' -type f | sort)

  mv "$still_kept" "$dir/$superseded_key"
  chmod 0644 "$dir/$superseded_key"
}

write_release() {
  local suite_dir="$1" published_suite="$2" label="$3"
  local release

  # apt-ftparchive would list the previous one among the indexes.
  rm -f "$suite_dir/Release"

  release="$(mktemp)"
  apt-ftparchive \
    -o APT::FTPArchive::Release::Origin="$(config .origin)" \
    -o APT::FTPArchive::Release::Label="$label" \
    -o APT::FTPArchive::Release::Suite="$published_suite" \
    -o APT::FTPArchive::Release::Codename="$published_suite" \
    -o APT::FTPArchive::Release::Architectures="amd64 arm64" \
    -o APT::FTPArchive::Release::Components="main" \
    -o APT::FTPArchive::Release::Acquire-By-Hash="yes" \
    -o APT::FTPArchive::Release::MD5=false \
    -o APT::FTPArchive::Release::SHA1=false \
    -o APT::FTPArchive::Release::SHA512=false \
    release "$suite_dir" >"$release"
  mv "$release" "$suite_dir/Release"
  chmod 0644 "$suite_dir/Release"
}

sign_release() {
  local suite_dir="$1" key="$2"

  gpg --batch --yes --local-user "$key" --digest-algo SHA512 \
    --armor --detach-sign -o "$suite_dir/Release.gpg" "$suite_dir/Release"
  gpg --batch --yes --local-user "$key" --digest-algo SHA512 \
    --clearsign -o "$suite_dir/InRelease" "$suite_dir/Release"
}

cmd_build() {
  local dir="${1%/}" sign="${2:-}"
  local index key="" target base suite label published_suite channel suite_dir binary_dir arch
  local -A current_by_hash=()

  index="$(index_file "$dir")"

  if [[ $sign == --sign ]]; then
    key="${ARCHIVE_KEY:-$(config .key)}"
    if ! gpg --list-secret-keys "$key" >/dev/null 2>&1; then
      die "no secret key $key to sign with"
    fi
  fi

  for target in $(target_paths); do
    base="$(target_base "$target")"
    suite="$(target_suite "$target")"
    label="$(target_label "$target")"

    for channel in stable dev; do
      published_suite="$suite"
      if [[ $channel == dev ]]; then
        published_suite="$suite-dev"
      fi

      suite_dir="$dir/$(base_path "$base" "dists/$published_suite")"

      for arch in amd64 arm64; do
        binary_dir="$suite_dir/main/binary-$arch"
        mkdir -p "$binary_dir"
        write_packages "$index" "$target" "$arch" "$channel" "$binary_dir/Packages"
        gzip -9 -n -k -f "$binary_dir/Packages"
        xz -k -f "$binary_dir/Packages"
        write_by_hash "$binary_dir"
      done

      write_release "$suite_dir" "$published_suite" "$label"
      if [[ -n $key ]]; then
        sign_release "$suite_dir" "$key"
      fi

      echo "archive: $target $published_suite: $(grep -c '^Package:' "$suite_dir/main/binary-amd64/Packages") packages"
    done
  done

  expire_by_hash "$dir"
}

# --- push --------------------------------------------------------------------

cmd_push() {
  local dir="$1" message="$2"

  git -C "$dir" add --all

  if git -C "$dir" diff --cached --quiet; then
    echo "archive: nothing changed"
    return
  fi

  git -C "$dir" -c user.name="omakasui-bot" -c user.email="bot@omakasui.org" \
    commit --quiet --message "$message"
  git -C "$dir" push --quiet origin HEAD
  echo "archive: pushed $(git -C "$dir" rev-parse --short HEAD)"
}

# --- main --------------------------------------------------------------------

command="${1:-}"
shift || true

case "$command" in
  add)
    (($# >= 5)) || usage
    cmd_add "$@"
    ;;
  promote)
    (($# >= 1)) || usage
    cmd_promote "$@"
    ;;
  remove)
    (($# == 3 || $# == 4)) || usage
    cmd_remove "$@"
    ;;
  build)
    (($# == 1 || $# == 2)) || usage
    cmd_build "$@"
    ;;
  push)
    (($# == 2)) || usage
    cmd_push "$@"
    ;;
  *)
    usage
    ;;
esac
