#!/bin/bash
# R36S LÖVE Template (stack S1) — lanzador PortMaster.
# Al crear un juego real: renombrar script, carpeta y port.json (name/items/title).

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

GAMEDIR="/$directory/ports/r36slovetemplate"
CONFDIR="$GAMEDIR/conf/"
mkdir -p "$CONFDIR"
cd "$GAMEDIR" || exit 1

> "$GAMEDIR/log.txt" && exec > >(tee "$GAMEDIR/log.txt") 2>&1

# Guardado en conf/ del puerto (XDG_DATA_HOME/love/<identity>) y mapeo SDL del CFW.
export XDG_DATA_HOME="$CONFDIR"
export SDL_GAMECONTROLLERCONFIG="$sdl_controllerconfig"

# Runtime compartido de PortMaster: no se embebe LÖVE en el puerto.
source "$controlfolder/runtimes/love_11.5/love.txt"

# El juego lee el mando por SDL; gptokeyb sin -c solo vigila el proceso.
$GPTOKEYB "$LOVE_GPTK" &
pm_platform_helper "$LOVE_BINARY"
$LOVE_RUN gamedata

pm_finish
