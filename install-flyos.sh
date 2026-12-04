#!/usr/bin/env bash
# One-command bootstrap installer for FlyOS-Fast.
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Novin3dp/ADXL345-klipper-bluepill/claude/happy-dirac-0xibhm/install-flyos.sh | bash
set -euo pipefail

REPO_URL="https://github.com/Novin3dp/ADXL345-klipper-bluepill.git"
SOURCE_DIR="/data/novin3dp-adxl-toggle-source"

fail() { echo "ERROR: $*" >&2; exit 1; }

[[ "$(id -u)" -eq 0 ]] || fail "FlyOS installation must run as root."
[[ -r /etc/os-release ]] || fail "Cannot identify operating system."
. /etc/os-release
if [[ "${ID:-}" != "flyos-fast" && "${ID:-}" != "flyos" && " ${ID_LIKE:-} " != *" flyos "* ]]; then
    fail "This bootstrap is for FlyOS-Fast. Use bash install.sh on a supported ordinary Linux host."
fi

command -v git >/dev/null || fail "git is required."
command -v systemctl >/dev/null || fail "systemd is required."

echo "[ADXL Toggle] Getting the latest Novin3DP repository..."
if [[ -d "$SOURCE_DIR/.git" ]]; then
    git -C "$SOURCE_DIR" fetch --quiet origin
    git -C "$SOURCE_DIR" pull --ff-only
elif [[ -e "$SOURCE_DIR" ]]; then
    fail "$SOURCE_DIR exists but is not a Git repository. Rename it or remove it, then retry."
else
    mkdir -p "$(dirname "$SOURCE_DIR")"
    git clone --depth 1 "$REPO_URL" "$SOURCE_DIR"
fi

[[ -f "$SOURCE_DIR/install.sh" ]] || fail "Repository download did not contain install.sh."
exec bash "$SOURCE_DIR/install.sh" --yes
