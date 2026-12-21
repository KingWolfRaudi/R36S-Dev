#!/bin/bash
# R36S Native Template (stack S3) — lanzador PortMaster.
# Binario Rust + SDL2 estático + OpenGL ES 3.2; corre directo bajo Sway
# (Wayland), sin westonpack.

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

GAMEDIR="/$directory/ports/r36snativetemplate"
CONFDIR="$GAMEDIR/conf/"
mkdir -p "$CONFDIR"
cd "$GAMEDIR" || exit 1

> "$GAMEDIR/log.txt" && exec > >(tee "$GAMEDIR/log.txt") 2>&1

game_executable="gamedata/r36s-native-template"
if [ ! -x "$GAMEDIR/$game_executable" ]; then
  pm_message "Falta el binario aarch64 en $game_executable (ver README de la plantilla S3)."
  sleep 5
  exit 1
fi

# Guardado y mapeo SDL del CFW (GameController para el mando R36S).
export XDG_DATA_HOME="$CONFDIR"
export SDL_GAMECONTROLLERCONFIG="$sdl_controllerconfig"

# El juego lee el mando por SDL; gptokeyb sin -c solo vigila el proceso.
$GPTOKEYB "r36s-native-template" &
pm_platform_helper "$GAMEDIR/$game_executable"
"$GAMEDIR/$game_executable"

pm_finish
