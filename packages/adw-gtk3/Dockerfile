# Prebuilt light and dark themes from the upstream release tarball.
# Upstream: https://github.com/lassekongo83/adw-gtk3

ARG BASE_IMAGE
FROM ${BASE_IMAGE:-debian:trixie-slim}

RUN apt-get update -qq && apt-get install -y --no-install-recommends \
    curl \
    ca-certificates \
    xz-utils \
  && rm -rf /var/lib/apt/lists/*

ARG VERSION

WORKDIR /work

RUN set -e; \
    curl -fsSL \
      "https://github.com/lassekongo83/adw-gtk3/releases/download/v${VERSION}/adw-gtk3v${VERSION}.tar.xz" \
      -o adw-gtk3.tar.xz; \
    \
    mkdir -p /output/staged/usr/share/themes; \
    tar -xJf adw-gtk3.tar.xz --no-same-owner \
      -C /output/staged/usr/share/themes adw-gtk3 adw-gtk3-dark; \
    \
    echo "Staged $(find /output/staged/usr/share/themes -type f | wc -l) files."
