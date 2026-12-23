#!/bin/bash
# Exporta la plantilla S2 a r36sgodot3template/gamedata/game.pck con Godot 3.6.
# Uso: GODOT_BIN=/ruta/a/Godot_v3.6-stable_linux_headless.64 ./build-pck.sh
# (también vale el editor Godot 3.6 de escritorio; debe ser 3.6, nunca 4.x).
set -e
cd "$(dirname "$0")"
if [ -z "$GODOT_BIN" ]; then
  echo "error: define GODOT_BIN con la ruta a Godot 3.6 (headless o editor)" >&2
  exit 2
fi
if [ ! -x "$GODOT_BIN" ]; then
  echo "error: GODOT_BIN no es ejecutable: $GODOT_BIN" >&2
  exit 2
fi
# 1) Importar assets (genera assets/*.import y .import/). Sin esto el PCK no
#    incluye texturas/audios importados.
"$GODOT_BIN" --path project --editor --quit >/tmp/godot-import.log 2>&1 || true
# 2) Exportar el pack.
"$GODOT_BIN" --path project --export-pack "Linux/X11" r36sgodot3template/gamedata/game.pck
ls -la r36sgodot3template/gamedata/game.pck
