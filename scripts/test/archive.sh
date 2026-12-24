#!/bin/bash
# End-to-end test of scripts/archive.sh and worker/: publishes test packages
# with a throwaway key to a local archive branch, serves it through the Worker
# and checks with apt, in a container per suite, that:
#   - dev gets a package first, stable after promotion;
#   - a package published to stable reaches dev too;
#   - the keyring bootstrap address serves the stable keyring;
#   - a client holding the InRelease of the previous publication still
#     updates, through by-hash;
#   - a superseded index goes away only after the retention.
#
#   scripts/test/archive.sh [<suite>...]     default: noble resolute trixie

set -euo pipefail

repo_dir="$(dirname -- "$(dirname -- "$(dirname -- "$(readlink -f -- "$0")")")")"
archive_tool="$repo_dir/scripts/archive.sh"

declare -A IMAGE=([noble]=ubuntu:24.04 [resolute]=ubuntu:26.04 [trixie]=debian:trixie)
declare -A DISTRO=([noble]=ubuntu2404 [resolute]=ubuntu2604 [trixie]=debian13)

suites=("$@")
if ((${#suites[@]} == 0)); then
  suites=(noble resolute trixie)
fi

test_dir="$(mktemp -d)"
server_pid=""

cleanup() {
  if [[ -n $server_pid ]]; then
    kill "$server_pid" 2>/dev/null || true
  fi
  rm -rf "$test_dir"
}
trap cleanup EXIT

export GNUPGHOME="$test_dir/gnupg"
# The user's git settings may sign commits, with a key that is not here.
export GIT_CONFIG_GLOBAL=/dev/null

origin="$test_dir/origin.git"
work="$test_dir/work"
site="$test_dir/site"
github="$test_dir/github"
results="$test_dir/results"

check() {
  local description="$1"
  shift

  if "$@"; then
    echo "ok    $description" | tee -a "$results"
  else
    echo "FAIL  $description" | tee -a "$results"
  fi
}

# Runs a function once per suite, all at the same time.
in_every_suite() {
  local suite pid pids=()

  for suite in "${suites[@]}"; do
    "$1" "$suite" &
    pids+=("$!")
  done

  for pid in "${pids[@]}"; do
    wait "$pid"
  done
}

archive() {
  "$archive_tool" "$@" >/dev/null
}

is_refused() {
  ! archive "$@" 2>/dev/null
}

# --- the archive branch and the releases -------------------------------------

make_key() {
  mkdir -m 700 "$GNUPGHOME"
  gpg --batch --quiet --pinentry-mode loopback --passphrase '' \
    --quick-gen-key 'Omakasui archive test <test@invalid>' ed25519 sign never 2>/dev/null
  ARCHIVE_KEY="$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr:/ { print $10 }')"
  export ARCHIVE_KEY
  gpg --export "$ARCHIVE_KEY" >"$test_dir/key.gpg"
}

# The archive branch with an empty index.
make_origin() {
  git init --quiet --bare --initial-branch=archive "$origin"
  git clone --quiet "$origin" "$work" 2>/dev/null
  mkdir "$work/index"
  : >"$work/index/packages.tsv"
  archive push "$work" "empty archive"
}

# A fresh checkout per publication, as in CI.
checkout() {
  rm -rf "$work"
  git clone --quiet "$origin" "$work"
}

# Signs, pushes and brings the site up to date, as GitHub Pages does.
publish() {
  local message="$1"

  archive build "$work" --sign
  archive push "$work" "$message"
  rm -rf "$site"
  git clone --quiet "$origin" "$site"
}

# make_deb <name> <version> <suite> [<arch>]: an empty package, named as the
# builds name them.
make_deb() {
  local name="$1" version="$2" suite="$3" arch="${4:-all}"
  local file="${name}_$version+${suite}_$arch"
  local root="$test_dir/debs/$file"

  mkdir -p "$root/DEBIAN"
  cat >"$root/DEBIAN/control" <<CONTROL
Package: $name
Version: $version+$suite
Architecture: $arch
Maintainer: Archive Test <test@invalid>
Description: test package of the archive
CONTROL
  dpkg-deb --build --root-owner-group "$root" "$root.deb" >/dev/null
  echo "$root.deb"
}

# release <tag> <deb>: the asset at the address GitHub gives it.
release() {
  local tag="$1" deb="$2"

  install -D -m 0644 -t "$github/omakasui/omakasui-packages/releases/download/$tag" "$deb"
}

# add_everywhere <name> <version> <channel>: builds, releases and registers a
# package for every suite.
add_everywhere() {
  local name="$1" version="$2" channel="$3"
  local tag="$name-$version" suite deb

  for suite in "${suites[@]}"; do
    deb="$(make_deb "$name" "$version" "$suite")"
    release "$tag" "$deb"
    archive add "$work" "${DISTRO[$suite]}" "$channel" "$tag" "$deb"
  done
}

serve() {
  local port_file="$test_dir/port"

  node "$repo_dir/scripts/test/archive-server.mjs" "$site" "$github" "$port_file" >"$test_dir/access.log" &
  server_pid=$!

  while [[ ! -s $port_file ]]; do
    if ! kill -0 "$server_pid" 2>/dev/null; then
      echo "the test server did not start" >&2
      exit 1
    fi
    sleep 0.1
  done
  base_url="http://127.0.0.1:$(cat "$port_file")"
}

# --- apt ---------------------------------------------------------------------

# Installs the test package in a container of the suite, with the archive as
# its only source, and prints the version it got.
installed_version() {
  local suite="$1" channel="$2" apt_suite="$1"

  if [[ $channel == dev ]]; then
    apt_suite="$suite-dev"
  fi

  docker run --rm -i --network host \
    -v "$test_dir/key.gpg:/etc/apt/keyrings/test.gpg:ro" \
    -e URI="$base_url" -e SUITE="$apt_suite" \
    "${IMAGE[$suite]}" bash -s <<'SCRIPT'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

rm -f /etc/apt/sources.list /etc/apt/sources.list.d/*
cat >/etc/apt/sources.list.d/test.sources <<SOURCES
Types: deb
URIs: $URI
Suites: $SUITE
Components: main
Signed-By: /etc/apt/keyrings/test.gpg
SOURCES

{
  apt-get update -qq -o APT::Update::Error-Mode=any
  apt-get install -y -qq archive-test
} >/tmp/apt.log 2>&1 || {
  cat /tmp/apt.log >&2
  exit 1
}
dpkg-query -W -f '${Version}\n' archive-test
SCRIPT
}

check_version() {
  local description="$1" suite="$2" channel="$3" expected="$4"

  check "$suite: $description" \
    test "$(installed_version "$suite" "$channel")" == "$expected+$suite"
}

check_promoted() {
  local suite="$1" downloaded="$test_dir/keyring-$1.deb"

  check_version "stable installs 1.0.0 after promotion" "$suite" stable 1.0.0-1

  curl -fsSL -o "$downloaded" "$base_url/omakasui-archive-keyring/$suite.deb" || true
  check "$suite: the bootstrap address serves the keyring" \
    cmp -s "$downloaded" "$test_dir/debs/omakasui-archive-keyring_1.0.0-1+${suite}_all.deb"
}

check_updated() {
  local suite="$1"

  check_version "dev installs 2.0.0" "$suite" dev 2.0.0-1
  check_version "stable keeps 1.0.0" "$suite" stable 1.0.0-1
}

check_between_publications() {
  check_version "an update between two publications succeeds" "$1" dev 1.0.0-1
}

check_stable_release() {
  local suite="$1"

  check_version "stable installs 3.0.0, published to stable" "$suite" stable 3.0.0-1
  check_version "dev has it too, over the 2.0.0 it had" "$suite" dev 3.0.0-1
}

check_after_expiry() {
  check_version "dev installs after the old indexes expired" "$1" dev 3.0.0-1
}

dev_inrelease() {
  echo "$site/dists/$1-dev/InRelease"
}

# --- publications ------------------------------------------------------------

make_key
make_origin

checkout
add_everywhere archive-test 1.0.0-1 dev
add_everywhere omakasui-archive-keyring 1.0.0-1 dev
publish "publish 1.0.0"

checkout
archive promote "$work"
publish "promote 1.0.0"

serve
in_every_suite check_promoted

# What a client that updated just before the next publication holds.
for suite in "${suites[@]}"; do
  cp "$(dev_inrelease "$suite")" "$test_dir/InRelease-$suite"
done

checkout
add_everywhere archive-test 2.0.0-1 dev
publish "publish 2.0.0"
in_every_suite check_updated

# Its InRelease names indexes that were replaced meanwhile: by-hash has them.
for suite in "${suites[@]}"; do
  cp "$test_dir/InRelease-$suite" "$(dev_inrelease "$suite")"
done
in_every_suite check_between_publications
check "apt downloads the indexes by hash" grep -q '/by-hash/SHA256/' "$test_dir/access.log"

checkout
add_everywhere archive-test 3.0.0-1 stable
publish "publish 3.0.0"
in_every_suite check_stable_release

# --- two publications at the same time ---------------------------------------

late="$test_dir/late"
git clone --quiet "$origin" "$late"

checkout
add_everywhere parallel-first 1.0.0-1 dev
publish "the first of two"

first_suite="${suites[0]}"
second_deb="$(make_deb parallel-second 1.0.0-1 "$first_suite")"
archive add "$late" "${DISTRO[$first_suite]}" dev parallel-second-1.0.0 "$second_deb"
archive build "$late" --sign

check "a publication cannot overwrite another" \
  is_refused push "$late" "the second, from the archive before the first"

# --- what add refuses --------------------------------------------------------

published_deb="$test_dir/debs/archive-test_3.0.0-1+${first_suite}_all.deb"

add_again=(add "$work" "${DISTRO[$first_suite]}" stable archive-test-3.0.0)

checkout
check "adding the same file again is fine" archive "${add_again[@]}" "$published_deb"
check "an older version is refused" \
  is_refused "${add_again[@]}" "$test_dir/debs/archive-test_2.0.0-1+${first_suite}_all.deb"

other_root="$test_dir/other/root"
mkdir -p "$other_root/DEBIAN"
sed 's/^Description: .*/Description: other content/' \
  "${published_deb%.deb}/DEBIAN/control" >"$other_root/DEBIAN/control"
dpkg-deb --build --root-owner-group "$other_root" "$test_dir/other/$(basename "$published_deb")" >/dev/null
check "a published version cannot change content" \
  is_refused "${add_again[@]}" "$test_dir/other/$(basename "$published_deb")"

cp "$published_deb" "$test_dir/other/archive-test_4.0.0~rc1_all.deb"
check "a name that GitHub would change is refused" \
  is_refused "${add_again[@]}" "$test_dir/other/archive-test_4.0.0~rc1_all.deb"

# --- the entries of a package ------------------------------------------------

# "<arch> <version> <channel>" of a package in the first suite.
entries() {
  awk -v suite="$first_suite" -v name="$1" \
    '$1 == suite && $3 == name { print $2, $4, $11 }' "$work/index/packages.tsv" | xargs
}

add_split() {
  local version="$1" channel="$2" arch deb

  for arch in amd64 arm64; do
    deb="$(make_deb split-test "$version" "$first_suite" "$arch")"
    archive add "$work" "${DISTRO[$first_suite]}" "$channel" "split-$version" "$deb"
  done
}

archive add "$work" "${DISTRO[$first_suite]}" stable split-1.0.0 \
  "$(make_deb split-test 1.0.0-1 "$first_suite")"
add_split 2.0.0-1 dev
archive promote "$work" split
check "a package leaves architecture all when promoted, by the name of its release" \
  test "$(entries split-test)" == "amd64 2.0.0-1+$first_suite stable arm64 2.0.0-1+$first_suite stable"

archive add "$work" "${DISTRO[$first_suite]}" stable split-3.0.0 \
  "$(make_deb split-test 3.0.0-1 "$first_suite")"
check "a package goes back to architecture all" \
  test "$(entries split-test)" == "all 3.0.0-1+$first_suite stable"

# --- retention ---------------------------------------------------------------

checkout
read -r _ old_index <"$work/index/superseded.tsv"

archive build "$work" --sign
check "a superseded index is kept" test -e "$work/$old_index"

awk -v past="$(date -d '30 days ago' +%s)" '{ print past, $2 }' "$work/index/superseded.tsv" >"$test_dir/aged"
cp "$test_dir/aged" "$work/index/superseded.tsv"
publish "expire old indexes"
check "a superseded index goes away after the retention" test ! -e "$work/$old_index"
in_every_suite check_after_expiry

if grep -q '^FAIL' "$results"; then
  echo "$(grep -c '^FAIL' "$results") checks failed"
  exit 1
fi
echo "archive: all checks passed"
