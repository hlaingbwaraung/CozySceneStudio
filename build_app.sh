#!/usr/bin/env bash
set -euo pipefail

# Build CozySceneStudio.app locally without installing into /Applications
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKIP_INSTALL=1 "${SCRIPT_DIR}/install_mac.sh"
echo "Done! Launch with: open CozySceneStudio.app"
