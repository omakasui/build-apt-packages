# Requires: GTK >= 4.18, libadwaita >= 1.7 (satisfied by trixie and resolute).
# Upstream: https://github.com/PintaProject/Pinta

ARG BASE_IMAGE
FROM ${BASE_IMAGE:-debian:trixie-slim}

SHELL ["/bin/bash", "-c"]

ARG VERSION
ARG TARGETARCH

RUN apt-get update -qq && apt-get install -y --no-install-recommends \
    curl \
    ca-certificates \
    build-essential \
    autoconf \
    autotools-dev \
    autoconf-archive \
    gettext \
    intltool \
    libadwaita-1-dev \
    webp-pixbuf-loader \
  && rm -rf /var/lib/apt/lists/*

# Install the .NET SDK via official tarball (distro-agnostic).
# Pinta targets .NET 8, out of support since November 2026: TargetFramework is
# its own way to pick another version.
ENV TargetFramework=net10.0
ENV DOTNET_ROOT=/opt/dotnet-sdk
ENV PATH="${DOTNET_ROOT}:${PATH}"

RUN set -e; \
    curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh; \
    chmod +x /tmp/dotnet-install.sh; \
    /tmp/dotnet-install.sh \
      --channel 10.0 \
      --install-dir "${DOTNET_ROOT}" \
      --no-path; \
    rm /tmp/dotnet-install.sh; \
    dotnet --version

WORKDIR /build

RUN curl -fsSL \
    "https://github.com/PintaProject/Pinta/releases/download/${VERSION}/pinta-${VERSION}.tar.gz" \
    -o pinta.tar.gz && \
    tar -xzf pinta.tar.gz

WORKDIR /build/pinta-${VERSION}

RUN ./configure --prefix=/usr

RUN make -j"$(nproc)"

# Install Pinta files to staged tree.
RUN make install DESTDIR=/output/staged

# Bundle the .NET runtime (not the full SDK) alongside Pinta.
# Installed to /opt/dotnet-pinta/ — isolated, does not conflict with
# any system dotnet installation.
RUN set -e; \
    RUNTIME_DIR="/output/staged/opt/dotnet-pinta"; \
    mkdir -p "${RUNTIME_DIR}"; \
    curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh; \
    chmod +x /tmp/dotnet-install.sh; \
    /tmp/dotnet-install.sh \
      --channel 10.0 \
      --runtime dotnet \
      --install-dir "${RUNTIME_DIR}" \
      --no-path; \
    rm /tmp/dotnet-install.sh; \
    echo "Bundled runtime: $(ls ${RUNTIME_DIR}/shared/Microsoft.NETCore.App/)"

# Upstream's launcher runs the dotnet found in PATH: use the bundled one instead.
RUN set -e; \
    test -f /output/staged/usr/lib/pinta/Pinta.dll; \
    test -x /output/staged/opt/dotnet-pinta/dotnet; \
    printf '%s\n' \
      '#!/bin/sh' \
      'exec /opt/dotnet-pinta/dotnet /usr/lib/pinta/Pinta.dll "$@"' \
      > /output/staged/usr/bin/pinta; \
    chmod 755 /output/staged/usr/bin/pinta; \
    echo "Staged: $(find /output/staged -type f | wc -l) files"
