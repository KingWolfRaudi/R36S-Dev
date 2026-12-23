# Plantillas de juego R36S (F2)

Una plantilla por stack de `docs/guides/native-game-stacks.md`. Las tres comparten contrato (`R36S-Target v1`): 640×480, 60 fps con vsync, guardado atómico `clave=valor` en `$XDG_DATA_HOME`, salida Fn+Start, empaquetado PortMaster aarch64 y presupuestos de temperatura/consumo.

| Stack | Plantilla | Estado |
|---|---|---|
| **S1** LÖVE 11.5 (2D ligero/retro) | `love-game/` | ✅ F1 completo + F3 cerrado (soak 60 min máx 77.3 °C); prueba física OK |
| **S2** Godot 3.6 GLES2 + FRT (UI/contenido/turnos/lógica ligera; 3D low-poly por turnos) | `godot3-game/` | ✅ F1 completo con `frt_3.6` + F3: alcance restringido, UI+assets 60 min máx 81.5 °C |
| **S3** Rust + SDL2 + GLES 3.2 (3D / acción 2D densa / techo alto) | `native-rust/` | ✅ F1 completo + F3: PS1-style 60 min máx 79.2 °C, audio confirmado, 16 tests |

Resultados y evidencias: `docs/scorecards/f1-stack-probe.md`, `docs/scorecards/f3-calibration.md` y `docs/scorecards/*-data/`.

## Verificación local

```bash
python -m unittest discover -s scripts/tests -v   # soak_summary: 11 tests
python scripts/validate_templates.py              # manifiestos, items, LF, shebangs
sh -n scripts/r36s-soak.sh

# S1 (requiere Lua 5.1+)
cd templates/love-game && lua tests/test_util.lua

# S3 (lógica pura, sin SDL2)
cd templates/native-rust && cargo test --lib --no-default-features --locked

# S2 export PCK (requiere Godot 3.6 headless/editor)
godot --path templates/godot3-game/project --export-pack "Linux/X11" \
  templates/godot3-game/r36sgodot3template/gamedata/game.pck
```

Notas F1 (2026-12-21): S1 usa `Joystick:isGamepadDown` (LÖVE 11.5) y lanzador ASCII; S2 genera el tono con `data.set` (sin `encode_s16`); S3 enlaza contra la SDL2 del sistema (el build `bundled` sin sysroot Wayland falla con `wayland not available`). Detalle en `docs/scorecards/f1-stack-probe.md`.

## Crear un juego a partir de una plantilla

1. Copiar la carpeta del stack a `games/<slug>/` (o a un repo propio).
2. Renombrar script `.sh`, carpeta del puerto y campos `name`/`items`/`title` de `port.json`.
3. Ajustar `GAMEDIR` del lanzador al nombre de carpeta elegido.
4. Implementar el juego manteniendo el contrato y los presupuestos.
5. Rellenar `STACK.md` del juego (ver guía) y ejecutar `scripts/r36s-soak.sh` + `scripts/soak_summary.py` en consola.

## Telemetría de soak

```sh
# En la consola (ROCKNIX, busybox sh)
sh r36s-soak.sh -p love.aarch64 -d 3600 -i 5 -o /storage/soak-love.csv

# En el PC
python scripts/soak_summary.py soak-love.csv
```

`-p` acepta el nombre de `/proc/<pid>/comm` (máx. 15 chars) o un PID. El resumen evalúa por defecto (techo térmico revisado en F3): SoC máx ≤82 °C, RSS ≤256 MB, corriente media ≤1.2 A, CPU media ≤2.5 núcleos. Trips del kernel: 70/85 °C pasivos, 115 °C crítico.
