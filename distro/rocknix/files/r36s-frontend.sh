#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
# R36S-Dev frontend wrapper (used by essway.service):
#   - starts the native Rust launcher (r36s-launcher)
#   - if the launcher exits with code 42 (System -> Abrir EmulationStation),
#     runs EmulationStation instead (exec start_es.sh)
#   - when EmulationStation exits, systemd (Restart=always) runs this wrapper
#     again and the launcher comes back
#   - any clean exit (0) also returns to the launcher on the next restart
. /etc/profile 2>/dev/null

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/var/run/0-runtime-dir}"
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}"
export SDL_VIDEODRIVER=wayland
export SDL_AUDIODRIVER=pulseaudio
export HOME=/storage
export PATH=/usr/bin:/usr/sbin

# Same timezone mechanism EmulationStation uses, so the launcher clock matches.
TZ_VALUE=$(get_setting system.timezone 2>/dev/null)
if [ -n "$TZ_VALUE" ]; then
    export TZ="$TZ_VALUE"
    echo -n "$TZ_VALUE" > /storage/.cache/timezone 2>/dev/null
    echo -n "$TZ_VALUE" > /storage/.cache/system_timezone 2>/dev/null
fi

LAUNCHER=/usr/bin/r36s-launcher
[ -x "$LAUNCHER" ] || LAUNCHER=/storage/.local/bin/r36s-launcher
LOG=/var/log/r36s-launcher.log

# Keep the log bounded (~256 KiB).
if [ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 262144 ]; then
    mv -f "$LOG" "$LOG.1"
fi

echo "[r36s-frontend] starting $LAUNCHER" >> "$LOG"
"$LAUNCHER" >> "$LOG" 2>&1
rc=$?
echo "[r36s-frontend] launcher exited rc=$rc" >> "$LOG"

if [ "$rc" -eq 42 ]; then
    echo "[r36s-frontend] starting EmulationStation" >> "$LOG"
    exec /usr/bin/start_es.sh
fi
exit "$rc"
