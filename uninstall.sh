#!/usr/bin/env bash
# Removes the ADXL toggle watcher, its service, and its Klipper macros.
# adxl345.cfg and its disabled include are intentionally preserved.
set -euo pipefail

SERVICE="adxl-toggle-watcher.service"
OS_ID=""
OS_ID_LIKE=""
if [[ -r /etc/os-release ]]; then
    . /etc/os-release
    OS_ID="${ID:-}"
    OS_ID_LIKE="${ID_LIKE:-}"
fi
IS_FLYOS=0
if [[ "$OS_ID" == "flyos-fast" || "$OS_ID" == "flyos" || " $OS_ID_LIKE " == *" flyos "* ]]; then
    IS_FLYOS=1
fi

if [[ "$IS_FLYOS" -eq 1 ]]; then
    [[ "$(id -u)" -eq 0 ]] || { echo "Run as root on FlyOS." >&2; exit 1; }
    USER_HOME="/root"
    INSTALL_DIR="/data/novin3dp-adxl-toggle"
    BACKUP_DIR="/root/adxl-toggle-backups"
    DEFAULT_PRINTER_CFG="/usr/share/printer_data/config/printer.cfg"
    PRIV=()
else
    [[ "$(id -u)" -ne 0 ]] || { echo "Run as a normal user on ordinary Linux hosts." >&2; exit 1; }
    USER_NAME="${USER:-$(id -un)}"
    USER_HOME="$(getent passwd "$USER_NAME" | cut -d: -f6)"
    INSTALL_DIR="/opt/novin3dp-adxl-toggle"
    BACKUP_DIR="$USER_HOME/adxl-toggle-backups"
    DEFAULT_PRINTER_CFG="$USER_HOME/printer_data/config/printer.cfg"
    PRIV=(sudo)
    command -v sudo >/dev/null || { echo "sudo is required." >&2; exit 1; }
    sudo -v
fi

PRINTER_CFG="${ADXL_PRINTER_CFG:-$DEFAULT_PRINTER_CFG}"
if [[ ! -f "$PRINTER_CFG" && -f "$USER_HOME/klipper_config/printer.cfg" ]]; then
    PRINTER_CFG="$USER_HOME/klipper_config/printer.cfg"
fi

"${PRIV[@]}" systemctl disable --now "$SERVICE" 2>/dev/null || true
"${PRIV[@]}" rm -f "/etc/systemd/system/$SERVICE"
"${PRIV[@]}" systemctl daemon-reload
"${PRIV[@]}" rm -rf "$INSTALL_DIR"

if [[ -n "$PRINTER_CFG" && -f "$PRINTER_CFG" ]]; then
    CFG_DIR="$(dirname "$PRINTER_CFG")"
    mkdir -p "$BACKUP_DIR"
    cp -a "$PRINTER_CFG" "$BACKUP_DIR/printer.cfg.$(date +%Y%m%d-%H%M%S).preuninstall.bak"
    sed -i '/^[[:space:]]*\[include adxl_toggle\.cfg\][[:space:]]*$/d' "$PRINTER_CFG"
    rm -f "$CFG_DIR/adxl_toggle.cfg"
fi

echo "Removed ADXL toggle service and macros."
echo "Preserved: $CFG_DIR/adxl345.cfg (if present) and its include line in printer.cfg."
echo "A printer.cfg backup is stored in: $BACKUP_DIR"
echo "Restart Klipper when the printer is idle to unload the macros: systemctl restart klipper"
