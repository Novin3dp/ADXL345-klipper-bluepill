#!/usr/bin/env python3
"""
Novin3dp ADXL345 include toggle watcher.

Watches Moonraker's gcode_store for RESPOND messages emitted by the
ENABLE_ADXL / DISABLE_ADXL / ADXL_STATUS Klipper macros.

Safety: printer.cfg is never changed and firmware_restart is never requested
unless Moonraker confirms that print_stats.state is a known idle state.
"""
import json
import os
import re
import shutil
import time
import urllib.request
import urllib.parse

USER_HOME = os.environ.get("ADXL_USER_HOME", os.path.expanduser("~"))
PRINTER_CFG = os.environ.get(
    "ADXL_PRINTER_CFG", os.path.join(USER_HOME, "printer_data/config/printer.cfg")
)
BACKUP_DIR = os.environ.get(
    "ADXL_BACKUP_DIR", os.path.join(USER_HOME, "adxl-toggle-backups")
)
INCLUDE_LINE = "[include adxl345.cfg]"
MOONRAKER_BASE = os.environ.get("ADXL_MOONRAKER_URL", "http://localhost:7125").rstrip("/")
GCODE_STORE_URL = f"{MOONRAKER_BASE}/server/gcode_store?count=10"
GCODE_SCRIPT_URL = f"{MOONRAKER_BASE}/printer/gcode/script"
FIRMWARE_RESTART_URL = f"{MOONRAKER_BASE}/printer/firmware_restart"
PRINTER_INFO_URL = f"{MOONRAKER_BASE}/printer/info"
PRINT_STATS_URL = f"{MOONRAKER_BASE}/printer/objects/query?print_stats"

ENABLE_MARKER = "ADXL_TOGGLE_EVENT:ENABLE"
DISABLE_MARKER = "ADXL_TOGGLE_EVENT:DISABLE"
STATUS_MARKER = "ADXL_STATUS_REQUEST"

POLL_INTERVAL = 0.5
READY_TIMEOUT = 45

SAVE_CONFIG_RE = re.compile(r"^#\*#\s*<-+\s*SAVE_CONFIG\s*-+>")
ADXL_INCLUDE_RE = re.compile(r"^#?\s*" + re.escape(INCLUDE_LINE) + r"\s*$")
IDLE_PRINT_STATES = {"standby", "complete", "cancelled", "error", "idle"}


def save_config_index(lines):
    """Index of SAVE_CONFIG marker line, or len(lines) if absent."""
    for i, line in enumerate(lines):
        if SAVE_CONFIG_RE.match(line.strip()):
            return i
    return len(lines)


def insert_before_save_config(lines, new_line):
    """Klipper rewrites everything after SAVE_CONFIG, so includes go before it."""
    idx = save_config_index(lines)
    block = [new_line + "\n"]
    if idx < len(lines):
        block.append("\n")
    elif lines and not lines[-1].endswith("\n"):
        lines[-1] += "\n"
    lines[idx:idx] = block
    return lines


def http_get(url, timeout=3):
    with urllib.request.urlopen(url, timeout=timeout) as response:
        return json.load(response)


def http_post(url, timeout=5):
    req = urllib.request.Request(url, method="POST", data=b"")
    with urllib.request.urlopen(req, timeout=timeout) as response:
        return response.read()


def run_gcode(script):
    qs = urllib.parse.urlencode({"script": script})
    http_post(f"{GCODE_SCRIPT_URL}?{qs}")


def respond(message):
    safe = message.replace('"', "'")
    try:
        run_gcode(f'RESPOND MSG="{safe}"')
    except Exception as exc:
        print(f"respond() failed: {exc}", flush=True)


def print_state():
    """Return print_stats.state, or None when Moonraker cannot confirm it."""
    try:
        data = http_get(PRINT_STATS_URL)
        return (
            data.get("result", {})
            .get("status", {})
            .get("print_stats", {})
            .get("state")
        )
    except Exception as exc:
        print(f"Unable to verify print state: {exc}", flush=True)
        return None


def is_safe_to_restart():
    state = print_state()
    if state in IDLE_PRINT_STATES:
        return True
    if state in ("printing", "paused"):
        print(f"ADXL toggle refused: print state is {state}.", flush=True)
    else:
        print(f"ADXL toggle refused: print state is unknown ({state!r}).", flush=True)
    return False


def backup_printer_cfg():
    if not os.path.isfile(PRINTER_CFG):
        raise FileNotFoundError(f"printer.cfg not found: {PRINTER_CFG}")
    os.makedirs(BACKUP_DIR, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    dest = os.path.join(BACKUP_DIR, f"printer.cfg.{stamp}.bak")
    shutil.copy2(PRINTER_CFG, dest)
    return dest


def include_is_active():
    if not os.path.isfile(PRINTER_CFG):
        return None
    with open(PRINTER_CFG, "r", encoding="utf-8") as f:
        for line in f:
            stripped = line.strip()
            if stripped == INCLUDE_LINE:
                return True
            if re.match(r"^#\s*" + re.escape(INCLUDE_LINE) + r"\s*$", stripped):
                return False
    return None


def _matcher(text):
    if text.lstrip("#") == INCLUDE_LINE:
        return lambda t: bool(ADXL_INCLUDE_RE.match(t))
    return lambda t: t == text


def normalize_lines(lines, wanted):
    """Ensure each requested line exists exactly once above SAVE_CONFIG."""
    result = list(lines)
    for text in wanted:
        match = _matcher(text)
        idx = save_config_index(result)
        head, tail = result[:idx], result[idx:]
        moved = [line for line in tail if not line.startswith("#*#") and match(line.strip())]
        tail = [line for line in tail if line not in moved]
        result = head + tail
        if any(match(line.strip()) for line in head):
            continue
        insert_before_save_config(result, moved[-1].strip() if moved else text)
    return result


def write_cfg(new_lines):
    backup_path = backup_printer_cfg()
    print(f"Backed up printer.cfg -> {backup_path}", flush=True)
    tmp_path = PRINTER_CFG + ".tmp"
    with open(tmp_path, "w", encoding="utf-8") as f:
        f.writelines(new_lines)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp_path, PRINTER_CFG)


def set_include(enable):
    if not os.path.isfile(PRINTER_CFG):
        raise FileNotFoundError(f"printer.cfg not found: {PRINTER_CFG}")

    with open(PRINTER_CFG, "r", encoding="utf-8") as f:
        original = f.readlines()

    present = any(
        ADXL_INCLUDE_RE.match(line.strip())
        for line in original if not line.startswith("#*#")
    )
    if not present and not enable:
        print(f"'{INCLUDE_LINE}' not present; nothing to disable.", flush=True)
        return False

    lines = normalize_lines(original, [INCLUDE_LINE])
    target = INCLUDE_LINE if enable else "#" + INCLUDE_LINE
    lines = [
        target + "\n"
        if ADXL_INCLUDE_RE.match(line.strip()) and not line.startswith("#*#")
        else line
        for line in lines
    ]

    if lines == original:
        print(f"ADXL include already {'enabled' if enable else 'disabled'}.", flush=True)
        return True
    write_cfg(lines)
    return True


def wait_for_ready(timeout=READY_TIMEOUT):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            info = http_get(PRINTER_INFO_URL, timeout=2)
            if info.get("result", {}).get("state") == "ready":
                return True
        except Exception:
            pass
        time.sleep(1)
    return False


def handle_toggle(enable):
    if not is_safe_to_restart():
        respond("ADXL_TOGGLE_REFUSED: printer is busy or print state is unknown")
        return

    label = "ENABLE" if enable else "DISABLE"
    print(f"Handling {label}_ADXL ...", flush=True)
    try:
        if not set_include(enable):
            respond(f"ADXL_TOGGLE_FAILED: could not update printer.cfg for {label}")
            return
    except Exception as exc:
        print(f"Unable to update printer.cfg: {exc}", flush=True)
        respond(f"ADXL_TOGGLE_FAILED: {label}")
        return

    try:
        http_post(FIRMWARE_RESTART_URL)
    except Exception as exc:
        print(f"firmware_restart request failed: {exc}", flush=True)
        respond("ADXL_TOGGLE_FAILED: firmware_restart request failed")
        return

    if wait_for_ready():
        respond(f"ADXL_TOGGLE_DONE: {label}")
        print(f"{label}_ADXL complete, printer ready.", flush=True)
    else:
        print("Timed out waiting for Klipper to become ready.", flush=True)
        respond("ADXL_TOGGLE_WARNING: restart timed out, check printer state")


def handle_status_request():
    active = include_is_active()
    if active is True:
        respond("ADXL_STATUS: ENABLED")
    elif active is False:
        respond("ADXL_STATUS: DISABLED")
    else:
        respond("ADXL_STATUS: NOT_CONFIGURED")


def ensure_lines_cli(path, wanted):
    global PRINTER_CFG
    PRINTER_CFG = path
    with open(path, "r", encoding="utf-8") as f:
        original = f.readlines()
    updated = normalize_lines(original, wanted)
    if updated != original:
        backup_printer_cfg()
        with open(path, "w", encoding="utf-8") as f:
            f.writelines(updated)


def ensure_adxl_disabled_cli(path):
    """Ensure exactly one canonical disabled ADXL include exists above SAVE_CONFIG."""
    global PRINTER_CFG
    PRINTER_CFG = path
    with open(path, "r", encoding="utf-8") as f:
        original = f.readlines()

    marker_idx = save_config_index(original)
    matches = [
        (idx, line) for idx, line in enumerate(original)
        if not line.startswith("#*#") and ADXL_INCLUDE_RE.match(line.strip())
    ]
    canonical = "#" + INCLUDE_LINE
    if (
        len(matches) == 1
        and matches[0][0] < marker_idx
        and matches[0][1].strip() == canonical
    ):
        return  # Already correct: preserve whitespace and avoid needless writes.

    # Remove every active/commented copy outside Klipper's generated SAVE_CONFIG
    # block, then insert exactly one disabled include before the marker.
    cleaned = [
        line for line in original
        if line.startswith("#*#") or not ADXL_INCLUDE_RE.match(line.strip())
    ]
    updated = insert_before_save_config(cleaned, canonical)

    if updated != original:
        backup_printer_cfg()
        tmp_path = path + ".tmp"
        with open(tmp_path, "w", encoding="utf-8") as f:
            f.writelines(updated)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_path, path)


def main():
    print(
        f"Novin3dp ADXL345 toggle watcher running. printer.cfg={PRINTER_CFG}",
        flush=True,
    )
    # Avoid replaying console messages from before the service started.
    last_seen_time = time.time()
    while True:
        try:
            data = http_get(GCODE_STORE_URL)
            entries = data.get("result", {}).get("gcode_store", [])
            newest = last_seen_time
            for entry in sorted(entries, key=lambda item: item.get("time", 0)):
                timestamp = float(entry.get("time", 0) or 0)
                message = str(entry.get("message", ""))
                if timestamp > last_seen_time:
                    if ENABLE_MARKER in message:
                        handle_toggle(True)
                    elif DISABLE_MARKER in message:
                        handle_toggle(False)
                    elif STATUS_MARKER in message:
                        handle_status_request()
                newest = max(newest, timestamp)
            last_seen_time = newest
        except Exception as exc:
            print(f"watcher error: {exc}", flush=True)
        time.sleep(POLL_INTERVAL)


if __name__ == "__main__":
    import sys

    if len(sys.argv) > 2 and sys.argv[1] == "--ensure-lines":
        ensure_lines_cli(sys.argv[2], sys.argv[3:])
    elif len(sys.argv) == 3 and sys.argv[1] == "--ensure-adxl-disabled":
        ensure_adxl_disabled_cli(sys.argv[2])
    else:
        main()
