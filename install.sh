#!/usr/bin/env bash
# Atalho de um comando para o instalador do Ubuntu.
#   sudo bash install.sh
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
exec bash "${ROOT_DIR}/scripts/install-ubuntu.sh" "$@"
