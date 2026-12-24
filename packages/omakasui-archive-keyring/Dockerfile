# The key that signs packages.omakasui.org and its APT source.

ARG BASE_IMAGE
FROM ${BASE_IMAGE:-debian:trixie-slim}

RUN apt-get update -qq && apt-get install -y --no-install-recommends gpg \
  && rm -rf /var/lib/apt/lists/*

ARG VERSION
ARG SUITE

# As in archive.yml: the build fails if the key in the tree is another one.
ENV FINGERPRINT="8FD94FD8253906F6366878368A0351B499A0E7A4"

WORKDIR /build
COPY omakasui-packages.gpg.key omakasui.sources.in ./

RUN set -e; \
    gpg --show-keys --with-colons omakasui-packages.gpg.key | grep -q "^fpr:.*:${FINGERPRINT}:$"; \
    mkdir -p /output/staged/usr/share/keyrings /output/staged/etc/apt/sources.list.d; \
    gpg --dearmor < omakasui-packages.gpg.key > /output/staged/usr/share/keyrings/omakasui-packages.gpg; \
    sed "s/@SUITE@/${SUITE}/" omakasui.sources.in > /output/staged/etc/apt/sources.list.d/omakasui.sources
