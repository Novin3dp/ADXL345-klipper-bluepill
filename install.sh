#!/usr/bin/env bash
# Novin3dp ADXL345 toggle installer.
# Supports ordinary Klipper hosts and FlyOS-Fast (root-only, persistent /data).
set -euo pipefail

REPO_URL="https://github.com/Novin3dp/ADXL345-klipper-bluepill"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE="adxl-toggle-watcher.service"
ASSUME_YES=0
[[ "${1:-}" == "--yes" || "${1:-}" == "-y" ]] && ASSUME_YES=1

log()  { printf '\n[ADXL Toggle] %s\n' "$*"; }
fail() { echo "ERROR: $*" >&2; exit 1; }

# ---- detect FlyOS -----------------------------------------------------------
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
    [[ "$(id -u)" -eq 0 ]] || fail "On FlyOS, run this installer as root."
    USER_NAME="root"
    USER_HOME="/root"
    INSTALL_DIR="/data/novin3dp-adxl-toggle"
    BACKUP_DIR="/root/adxl-toggle-backups"
    DEFAULT_PRINTER_CFG="/usr/share/printer_data/config/printer.cfg"
    PRIV=()
    log "Detected FlyOS. Installing persistently under /data."
else
    [[ "$(id -u)" -ne 0 ]] || fail "On ordinary Linux hosts, run as a normal user (not root)."
    USER_NAME="${USER:-$(id -un)}"
    USER_HOME="$(getent passwd "$USER_NAME" | cut -d: -f6)"
    [[ -n "$USER_HOME" && -d "$USER_HOME" ]] || fail "Could not resolve home directory for $USER_NAME."
    INSTALL_DIR="/opt/novin3dp-adxl-toggle"
    BACKUP_DIR="$USER_HOME/adxl-toggle-backups"
    DEFAULT_PRINTER_CFG="$USER_HOME/printer_data/config/printer.cfg"
    PRIV=(sudo)
    command -v sudo >/dev/null || fail "sudo is required."
    sudo -v
fi

# ---- locate printer.cfg ----------------------------------------------------
PRINTER_CFG="${ADXL_PRINTER_CFG:-}"
if [[ -z "$PRINTER_CFG" ]]; then
    for candidate in "$DEFAULT_PRINTER_CFG" \
                     "$USER_HOME/klipper_config/printer.cfg" \
                     "$USER_HOME/printer_data/config/printer.cfg"; do
        if [[ -f "$candidate" ]]; then
            PRINTER_CFG="$candidate"
            break
        fi
    done
fi
[[ -n "$PRINTER_CFG" && -f "$PRINTER_CFG" ]] || fail "printer.cfg not found. Set ADXL_PRINTER_CFG=/path/to/printer.cfg."
CFG_DIR="$(dirname "$PRINTER_CFG")"

command -v systemctl >/dev/null || fail "systemd is required."
if ! command -v python3 >/dev/null; then
    if [[ "$IS_FLYOS" -eq 1 ]]; then
        fail "python3 is missing. FlyOS installer will not invoke apt or modify the OS package image."
    fi
    log "Installing python3"
    sudo apt-get update
    sudo apt-get install -y python3
fi

[[ -f "$PROJECT_DIR/klipper/adxl_toggle.cfg" ]] || fail "Repository files not found in $PROJECT_DIR. Use install-flyos.sh for one-command installation."

# ---- backup before modifying any user config -------------------------------
log "Backing up printer.cfg"
mkdir -p "$BACKUP_DIR"
cp -a "$PRINTER_CFG" "$BACKUP_DIR/printer.cfg.$(date +%Y%m%d-%H%M%S).preinstall.bak"
if [[ -f "$CFG_DIR/adxl_toggle.cfg" ]]; then
    cp -a "$CFG_DIR/adxl_toggle.cfg" "$BACKUP_DIR/adxl_toggle.cfg.$(date +%Y%m%d-%H%M%S).preinstall.bak"
fi

# ---- install Klipper macros ------------------------------------------------
log "Installing macros into $CFG_DIR"
cp "$PROJECT_DIR/klipper/adxl_toggle.cfg" "$CFG_DIR/adxl_toggle.cfg"
python3 "$PROJECT_DIR/scripts/adxl_toggle_watcher.py" --ensure-lines \
    "$PRINTER_CFG" "[include adxl_toggle.cfg]"

# ---- create ADXL config only when absent -----------------------------------
if [[ ! -f "$CFG_DIR/adxl345.cfg" ]]; then
    SERIAL="${ADXL_MCU_SERIAL:-}"
    if [[ -z "$SERIAL" ]]; then
        shopt -s nullglob
        found=(/dev/serial/by-id/*stm32f103*)
        shopt -u nullglob
        [[ ${#found[@]} -eq 1 ]] && SERIAL="${found[0]}"
    fi

    if [[ -z "$SERIAL" ]]; then
        log "Blue Pill not detected yet; creating the ADXL config with a serial placeholder."
        log "After flashing and connecting the Blue Pill, set serial: in $CFG_DIR/adxl345.cfg."
    fi

    sed "s#__ADXL_MCU_SERIAL__#${SERIAL:-REPLACE_WITH_/dev/serial/by-id/usb-Klipper_stm32f103xb_...}#" \
        "$PROJECT_DIR/klipper/adxl345.cfg.example" > "$CFG_DIR/adxl345.cfg"
else
    log "Existing adxl345.cfg found; leaving it untouched."
fi

# Keep exactly one ADXL include disabled until the Blue Pill serial and wiring are verified.
log "Ensuring '#[include adxl345.cfg]' exists exactly once before SAVE_CONFIG"
python3 "$PROJECT_DIR/scripts/adxl_toggle_watcher.py" --ensure-adxl-disabled "$PRINTER_CFG"

# Verify the postcondition instead of silently completing with a missing include.
disabled_count="$(grep -Ec '^[[:space:]]*#[[:space:]]*\[include adxl345\.cfg\][[:space:]]*
log "Installing watcher into $INSTALL_DIR"
"${PRIV[@]}" mkdir -p "$INSTALL_DIR/scripts"
"${PRIV[@]}" install -m 755 "$PROJECT_DIR/scripts/adxl_toggle_watcher.py" \
    "$INSTALL_DIR/scripts/adxl_toggle_watcher.py"

SERVICE_TMP="$(mktemp)"
sed \
    -e "s|__ADXL_USER__|$USER_NAME|g" \
    -e "s|__ADXL_USER_HOME__|$USER_HOME|g" \
    -e "s|__ADXL_PRINTER_CFG__|$PRINTER_CFG|g" \
    -e "s|__ADXL_BACKUP_DIR__|$BACKUP_DIR|g" \
    -e "s|__ADXL_INSTALL_DIR__|$INSTALL_DIR|g" \
    "$PROJECT_DIR/services/$SERVICE" > "$SERVICE_TMP"
"${PRIV[@]}" install -m 644 "$SERVICE_TMP" "/etc/systemd/system/$SERVICE"
rm -f "$SERVICE_TMP"

"${PRIV[@]}" systemctl daemon-reload
"${PRIV[@]}" systemctl enable --now "$SERVICE"

# ---- restart Klipper only if Moonraker confirms an idle printer -------------
print_state="$(python3 - <<'PY'
import json
import urllib.request
try:
    with urllib.request.urlopen(
        "http://127.0.0.1:7125/printer/objects/query?print_stats", timeout=3
    ) as response:
        payload = json.load(response)
    state = payload.get("result", {}).get("status", {}).get("print_stats", {}).get("state")
    print(state or "unknown")
except Exception:
    print("unknown")
PY
)"
case "$print_state" in
    standby|complete|cancelled|error|idle)
        log "Printer state is '$print_state'; restarting Klipper to load macros."
        "${PRIV[@]}" systemctl restart klipper
        ;;
    printing|paused)
        log "A print is $print_state. Klipper was NOT restarted; restart it when the printer is idle."
        ;;
    *)
        log "Could not verify an idle printer state (reported '$print_state'). Klipper was NOT restarted."
        log "After confirming no print is active, run: systemctl restart klipper"
        ;;
esac

cat <<MSG

ADXL Toggle installation finished.
Platform:        $([[ "$IS_FLYOS" -eq 1 ]] && echo FlyOS || echo Linux)
Config:          $PRINTER_CFG
Install dir:     $INSTALL_DIR
Backups:         $BACKUP_DIR
Service:         systemctl status $SERVICE --no-pager
Blue Pill path:  $CFG_DIR/adxl345.cfg

The ADXL include is disabled by default.
After flashing/connecting the STM32F103 Blue Pill, check its /dev/serial/by-id path,
update serial: in adxl345.cfg, then run ENABLE_ADXL from the Klipper console.
MSG
 "$PRINTER_CFG" || true)"
active_count="$(grep -Ec '^[[:space:]]*\[include adxl345\.cfg\][[:space:]]*
log "Installing watcher into $INSTALL_DIR"
"${PRIV[@]}" mkdir -p "$INSTALL_DIR/scripts"
"${PRIV[@]}" install -m 755 "$PROJECT_DIR/scripts/adxl_toggle_watcher.py" \
    "$INSTALL_DIR/scripts/adxl_toggle_watcher.py"

SERVICE_TMP="$(mktemp)"
sed \
    -e "s|__ADXL_USER__|$USER_NAME|g" \
    -e "s|__ADXL_USER_HOME__|$USER_HOME|g" \
    -e "s|__ADXL_PRINTER_CFG__|$PRINTER_CFG|g" \
    -e "s|__ADXL_BACKUP_DIR__|$BACKUP_DIR|g" \
    -e "s|__ADXL_INSTALL_DIR__|$INSTALL_DIR|g" \
    "$PROJECT_DIR/services/$SERVICE" > "$SERVICE_TMP"
"${PRIV[@]}" install -m 644 "$SERVICE_TMP" "/etc/systemd/system/$SERVICE"
rm -f "$SERVICE_TMP"

"${PRIV[@]}" systemctl daemon-reload
"${PRIV[@]}" systemctl enable --now "$SERVICE"

# ---- restart Klipper only if Moonraker confirms an idle printer -------------
print_state="$(python3 - <<'PY'
import json
import urllib.request
try:
    with urllib.request.urlopen(
        "http://127.0.0.1:7125/printer/objects/query?print_stats", timeout=3
    ) as response:
        payload = json.load(response)
    state = payload.get("result", {}).get("status", {}).get("print_stats", {}).get("state")
    print(state or "unknown")
except Exception:
    print("unknown")
PY
)"
case "$print_state" in
    standby|complete|cancelled|error|idle)
        log "Printer state is '$print_state'; restarting Klipper to load macros."
        "${PRIV[@]}" systemctl restart klipper
        ;;
    printing|paused)
        log "A print is $print_state. Klipper was NOT restarted; restart it when the printer is idle."
        ;;
    *)
        log "Could not verify an idle printer state (reported '$print_state'). Klipper was NOT restarted."
        log "After confirming no print is active, run: systemctl restart klipper"
        ;;
esac

cat <<MSG

ADXL Toggle installation finished.
Platform:        $([[ "$IS_FLYOS" -eq 1 ]] && echo FlyOS || echo Linux)
Config:          $PRINTER_CFG
Install dir:     $INSTALL_DIR
Backups:         $BACKUP_DIR
Service:         systemctl status $SERVICE --no-pager
Blue Pill path:  $CFG_DIR/adxl345.cfg

The ADXL include is disabled by default.
After flashing/connecting the STM32F103 Blue Pill, check its /dev/serial/by-id path,
update serial: in adxl345.cfg, then run ENABLE_ADXL from the Klipper console.
MSG
 "$PRINTER_CFG" || true)"
if [[ "$disabled_count" -ne 1 || "$active_count" -ne 0 ]]; then
    fail "Could not ensure exactly one disabled [include adxl345.cfg] in $PRINTER_CFG. No sensor enable was performed."
fi

# ---- install watcher and systemd service -----------------------------------
log "Installing watcher into $INSTALL_DIR"
"${PRIV[@]}" mkdir -p "$INSTALL_DIR/scripts"
"${PRIV[@]}" install -m 755 "$PROJECT_DIR/scripts/adxl_toggle_watcher.py" \
    "$INSTALL_DIR/scripts/adxl_toggle_watcher.py"

SERVICE_TMP="$(mktemp)"
sed \
    -e "s|__ADXL_USER__|$USER_NAME|g" \
    -e "s|__ADXL_USER_HOME__|$USER_HOME|g" \
    -e "s|__ADXL_PRINTER_CFG__|$PRINTER_CFG|g" \
    -e "s|__ADXL_BACKUP_DIR__|$BACKUP_DIR|g" \
    -e "s|__ADXL_INSTALL_DIR__|$INSTALL_DIR|g" \
    "$PROJECT_DIR/services/$SERVICE" > "$SERVICE_TMP"
"${PRIV[@]}" install -m 644 "$SERVICE_TMP" "/etc/systemd/system/$SERVICE"
rm -f "$SERVICE_TMP"

"${PRIV[@]}" systemctl daemon-reload
"${PRIV[@]}" systemctl enable --now "$SERVICE"

# ---- restart Klipper only if Moonraker confirms an idle printer -------------
print_state="$(python3 - <<'PY'
import json
import urllib.request
try:
    with urllib.request.urlopen(
        "http://127.0.0.1:7125/printer/objects/query?print_stats", timeout=3
    ) as response:
        payload = json.load(response)
    state = payload.get("result", {}).get("status", {}).get("print_stats", {}).get("state")
    print(state or "unknown")
except Exception:
    print("unknown")
PY
)"
case "$print_state" in
    standby|complete|cancelled|error|idle)
        log "Printer state is '$print_state'; restarting Klipper to load macros."
        "${PRIV[@]}" systemctl restart klipper
        ;;
    printing|paused)
        log "A print is $print_state. Klipper was NOT restarted; restart it when the printer is idle."
        ;;
    *)
        log "Could not verify an idle printer state (reported '$print_state'). Klipper was NOT restarted."
        log "After confirming no print is active, run: systemctl restart klipper"
        ;;
esac

cat <<MSG

ADXL Toggle installation finished.
Platform:        $([[ "$IS_FLYOS" -eq 1 ]] && echo FlyOS || echo Linux)
Config:          $PRINTER_CFG
Install dir:     $INSTALL_DIR
Backups:         $BACKUP_DIR
Service:         systemctl status $SERVICE --no-pager
Blue Pill path:  $CFG_DIR/adxl345.cfg

The ADXL include is disabled by default.
After flashing/connecting the STM32F103 Blue Pill, check its /dev/serial/by-id path,
update serial: in adxl345.cfg, then run ENABLE_ADXL from the Klipper console.
MSG
