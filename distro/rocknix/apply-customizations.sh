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

echo
echo "Hecho. Revisa el diff en $FORK_DIR:"
echo "  cd \"$FORK_DIR\" && git status && git diff"
