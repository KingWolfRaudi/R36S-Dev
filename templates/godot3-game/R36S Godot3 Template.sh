#!/bin/bash
# R36S Godot3 Template (stack S2, condicional a F1) — lanzador PortMaster/FRT.
# Godot 3.x corre sobre FRT (KMS/DRM) con runtime compartido; el input llega por
# teclado mapeado con gptokeyb (./r36s.gptk).

XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
if [ -d "/opt/system/Tools/PortMaster/" ]; then
  controlfolder="/opt/system/Tools/PortMaster"
elif [ -d "/opt/tools/PortMaster/" ]; then
  controlfolder="/opt/tools/PortMaster"
elif [ -d "$XDG_DATA_HOME/PortMaster/" ]; then
  controlfolder="$XDG_DATA_HOME/PortMaster"
else
  controlfolder="/roms/ports/PortMaster"
fi
source "$controlfolder/control.txt"
[ -f "${controlfolder}/mod_${CFW_NAME}.txt" ] && source "${controlfolder}/mod_${CFW_NAME}.txt"
get_controls

GAMEDIR="/$directory/ports/r36sgodot3template"
CONFDIR="$GAMEDIR/conf/"
mkdir -p "$CONFDIR"
cd "$GAMEDIR" || exit 1

> "$GAMEDIR/log.txt" && exec > >(tee "$GAMEDIR/log.txt") 2>&1

if [ ! -f "$GAMEDIR/gamedata/game.pck" ]; then
  pm_message "Falta gamedata/game.pck: exporta el proyecto Godot 3.6 (ver README)."
  sleep 5
  exit 1
fi

# FRT 3.6 es la apuesta; fallback validado en F1: frt_3.5.2.
runtime="frt_3.6"
godot_dir="$HOME/godot"
godot_file="$controlfolder/libs/${runtime}.squashfs"
if [ ! -f "$godot_file" ]; then
  pm_message "Falta el runtime ${runtime}: instala las runtimes de PortMaster (o ejecuta F1)."
  sleep 5
  exit 1
fi

$ESUDO mkdir -p "$godot_dir"
$ESUDO umount "$godot_file" 2>/dev/null || true
$ESUDO mount "$godot_file" "$godot_dir"
PATH="$godot_dir:$PATH"
export PATH

export XDG_DATA_HOME="$CONFDIR"
export FRT_NO_EXIT_SHORTCUTS=FRT_NO_EXIT_SHORTCUTS
export GODOT_SILENCE_ROOT_WARNING=1

$GPTOKEYB "$runtime" -c "./r36s.gptk" &
pm_platform_helper "$runtime"
"$runtime" $GODOT_OPTS --main-pack "gamedata/game.pck"

$ESUDO umount "$godot_dir" 2>/dev/null || true
pm_finish
