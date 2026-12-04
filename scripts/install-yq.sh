#!/usr/bin/env bash
# install-yq.sh — Install mikefarah yq v4 to /usr/local/bin (idempotent).

set -euo pipefail

# Check the exact install path to avoid matching Python yq.
if [[ -x /usr/local/bin/yq ]]; then
  # Captured first: piping into grep -q under pipefail can fail on SIGPIPE.
  yq_version=$(/usr/local/bin/yq --version 2>&1)

  if grep -qE 'mikefarah|v[4-9]\.' <<< "$yq_version"; then
    echo "yq already installed: ${yq_version}"
    exit 0
  fi
fi

echo "Installing yq..."
sudo wget -qO /usr/local/bin/yq \
  https://github.com/mikefarah/yq/releases/latest/download/yq_linux_amd64
sudo chmod +x /usr/local/bin/yq
echo "yq installed: $(yq --version)"