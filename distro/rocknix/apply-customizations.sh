#!/usr/bin/env bash
# Apply R36S-Dev customizations to a clone of the ROCKNIX fork (branch next).
# Usage: apply-customizations.sh <path-to-RocknixR36S> [path-to-r36s-pad-agent-aarch64]
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "usage: $0 <path-to-RocknixR36S> [r36s-pad-agent-aarch64]" >&2
    exit 2
fi

FORK_DIR=$(cd "$1" && pwd)
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
DEV="$FORK_DIR/projects/ROCKNIX/devices/RK3326"

if [ ! -f "$DEV/options" ]; then
    echo "error: $DEV/options not found - is $FORK_DIR a ROCKNIX clone?" >&2
    exit 1
fi

echo "== 1) zram 512 MB por defecto (lz4) =="
sed -i 's/^\(\s*\)ZRAM_SWAP_SIZE="0"/\1ZRAM_SWAP_SIZE="512"/' "$DEV/options"
grep -n 'ZRAM_SWAP_SIZE\|ZRAM_COMPRESSION_ALGO' "$DEV/options"

echo "== 1b) FDT R36S por defecto en extlinux.conf (evita que U-Boot elija R33S) =="
EXTL="$FORK_DIR/projects/ROCKNIX/devices/RK3326/packages/u-boot/config/extlinux/extlinux.conf"
python3 - "$EXTL" <<'PY'
import sys
path = sys.argv[1]
data = open(path, "rb").read()
marker = b"FDT /rk3326-gameconsole-r36s.dtb"
if marker not in data:
    nl = b"\r\n" if b"\r\n" in data else b"\n"
    anchor = b"FDTDIR /" + nl
    if anchor not in data:
        sys.exit("error: FDTDIR anchor not found in extlinux.conf")
    data = data.replace(anchor, anchor + b"  FDT /rk3326-gameconsole-r36s.dtb" + nl, 1)
    open(path, "wb").write(data)
    print("inserted FDT /rk3326-gameconsole-r36s.dtb")
else:
    print("FDT /rk3326-gameconsole-r36s.dtb already present")
PY
grep -n 'FDT' "$EXTL"

echo "== 1c) defaults: idioma es_ES y zona horaria America/Caracas =="
SYSCFG="$FORK_DIR/projects/ROCKNIX/packages/rocknix/config/system/configs/system.cfg"
python3 - "$SYSCFG" <<'PY'
import sys
path = sys.argv[1]
data = open(path, "rb").read()
for old, new in (
    (b"system.language=en_US", b"system.language=es_ES"),
    (b"system.timezone=America/New_York", b"system.timezone=America/Caracas"),
    (b"ssh.enabled=0", b"ssh.enabled=1"),
):
    if old in data:
        data = data.replace(old, new)
        print("set", new.decode())
    elif new in data:
        print("already", new.decode())
    else:
        sys.exit("error: expected default not found: " + old.decode())
open(path, "wb").write(data)
PY
grep -nE 'system\.(language|timezone)=' "$SYSCFG"

echo "== 2) overlay de panel r36s-panel4 horneado =="
mkdir -p "$DEV/filesystem/usr/share/bootloader/overlays"
cp "$ROOT/assets/overlays/r36s-panel4/mipi-panel.dtbo" \
   "$DEV/filesystem/usr/share/bootloader/overlays/mipi-panel.dtbo"
sha256sum "$DEV/filesystem/usr/share/bootloader/overlays/mipi-panel.dtbo"

if [ $# -ge 2 ] && [ -n "${2:-}" ]; then
    echo "== 3) binario r36s-pad-agent en la imagen =="
    if [ ! -f "$2" ]; then
        echo "error: binary not found: $2" >&2
        exit 1
    fi
    mkdir -p "$DEV/filesystem/usr/bin"
    cp "$2" "$DEV/filesystem/usr/bin/r36s-pad-agent"
    chmod 755 "$DEV/filesystem/usr/bin/r36s-pad-agent"
    ls -la "$DEV/filesystem/usr/bin/r36s-pad-agent"
fi

echo "== 4) updater OTA propio (GitHub Releases de KingWolfRaudi/RocknixR36S) =="
mkdir -p "$DEV/filesystem/usr/bin"
cp "$HERE/files/rocknix-update" "$DEV/filesystem/usr/bin/rocknix-update"
chmod 755 "$DEV/filesystem/usr/bin/rocknix-update"
ls -la "$DEV/filesystem/usr/bin/rocknix-update"

echo "== 5) workflow de release OTA en el fork =="
mkdir -p "$FORK_DIR/.github/workflows"
cp "$HERE/files/release-r36s.yml" "$FORK_DIR/.github/workflows/release-r36s.yml"
ls -la "$FORK_DIR/.github/workflows/release-r36s.yml"

echo
echo "Hecho. Revisa el diff en $FORK_DIR:"
echo "  cd \"$FORK_DIR\" && git status"
echo "  # asegurar bit ejecutable en el indice:"
echo "  git update-index --chmod=+x projects/ROCKNIX/devices/RK3326/filesystem/usr/bin/rocknix-update"
echo "Nota: tras commitear, revisa el diff en $FORK_DIR:"
echo "  cd \"$FORK_DIR\" && git status && git diff"
