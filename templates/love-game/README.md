# Plantilla S1 — LÖVE 11.5 (2D ligero/retro)

Base para juegos 2D de la R36S con LÖVE 11.5 y el runtime compartido `love_11.5` de PortMaster. Sin assets externos: dibuja y genera audio en runtime.

**Estado: ✅ validada en F1 (2026-12-21) y F3 (2026-12-23)** — GLES 3.2 `Mali-G31`, 640×480 vsync, 60 fps, `r36s_Gamepad` reconocido como GameController SDL, audio audible, save persistente, soak 45 s: 0.24 núcleos, 70 MB RSS, 63.3 °C máx; soak de 60 min con escena de estrés: SoC máx 77.3 °C (techo 82 °C). Prueba física completa (mover, recoger, oír el tono, Fn+Start) OK.

## Estructura

```
port.json                     manifiesto PortMaster (items, attr, arch aarch64)
R36S Love Template.sh         lanzador PortMaster (LF, sin CRLF; nombre ASCII)
r36slovetemplate/
  gamedata/
    conf.lua                  identidad, 640x480, vsync, módulos no usados fuera
    main.lua                  juego demo: mover, recoger, puntos, mejor marca
    src/input.lua             SDL2 GameController + fallback crudo con calibración
    src/save.lua              guardado clave=valor atómico (tmp + rename)
    src/util.lua              deadzone/vector puro (testeable sin LÖVE)
tests/test_util.lua           tests de lógica pura
```

## Probar en PC

```bash
love r36slovetemplate/gamedata
```

Controles de teclado: flechas/WASD, `Z`/Espacio = A, `Esc` = salir. `--calibrate` fuerza la calibración de mando crudo.

Modo probe automático (para F1/CI): `love r36slovetemplate/gamedata --probe` o `R36S_PROBE=1`. Registra renderer, ventana/vsync, joystick (nombre, GUID, si SDL lo reconoce como GameController, mapeo), audio y FPS; guarda `probe.txt` y `probe.png` en el directorio de guardado y sale solo. Duración por defecto 4 s; ajustable con `R36S_PROBE_SECS` (2–300). También imprime el resultado por stdout (va a `log.txt`).

Notas F1: en LÖVE 11.5 el botón lógico del mando se consulta con `Joystick:isGamepadDown` (no `getGamepadButton`). El nombre del lanzador debe ser ASCII (`R36S Love Template.sh`); un `Ö` en el nombre se corrompe al copiar desde Windows y PortMaster lo marca como puerto desconocido.

Escena de calibración F3: `R36S_STRESS=1` activa `src/stress.lua` (200 entidades móviles + 500 partículas). Combinado con `R36S_PROBE=1 R36S_PROBE_SECS=15` mide FPS sostenidos. Medido en R36S: **60 fps**; soak de 60 min: CPU 0.39 núcleos, RSS 70 MB, SoC avg 74.3 / máx **77.3 °C** → ✅ con el techo F3 de 82 °C (❌ con el objetivo inicial 70/75). El calor viene de GPU/fill (partículas a pantalla completa), no de CPU.

Tests de lógica pura (Lua 5.1+):

```bash
lua tests/test_util.lua
```

## Instalar en la R36S

1. Empaquetar: zip con `R36S Love Template.sh` + carpeta `r36slovetemplate/` en la raíz (el `.sh` debe conservar LF).
2. Copiar el zip a `/storage/roms/ports/` (o instalar vía PortMaster).
3. PortMaster descarga/usa el runtime `love_11.5`. El lanzador fija `XDG_DATA_HOME=$GAMEDIR/conf/` y exporta `SDL_GAMECONTROLLERCONFIG`.

## Comportamiento

- Ventana 640×480, vsync 1, sin MSAA. Frame cap efectivo = refresco del panel (59.936 Hz).
- Mando: si SDL lo reconoce como GameController (gracias al mapeo del CFW) usa botones lógicos; si no, pide calibrar A/B/X/Y/START/SELECT/FN una vez y guarda los índices en `controls.*`.
- Stick izquierdo con deadzone 64/1800; cruceta por hat/botones lógicos.
- Salida: Fn+Start; en PC `Esc`. `love.quit` persiste el save.
- Guardado: `$XDG_DATA_HOME/love/r36s_love_template/save.txt` (en consola `conf/love/r36s_love_template/save.txt`), escritura tmp + rename, formato `clave=valor` idéntico a S3.

## F1/F3 — resultados

- ✅ Arranque real con runtime `love_11.5` en ROCKNIX 20261201 bajo Sway (fullscreen vía `pm_platform_helper`).
- ✅ Mapeo SDL real del `r36s_Gamepad`: reconocido como GameController (`guid=19003982010000008811000088010000`), `a:b1,b:b0,x:b2,y:b3,start:b9,back:b8,guide:b10`, dpad `b13..b16`, stick `a0/a1`.
- ✅ Audio: fuente de 880 Hz reproducida (`audio_beep_playing=true`); audible confirmado en la prueba física.
- ✅ Save en `conf/love/r36s_love_template/` y soak corto (0.24 núcleos, 70 MB RSS, 63.3 °C máx).
- ✅ Prueba física (usuario): movimiento con cruceta y stick, tono audible al recoger, puntos y save (`best=29`), Fn+Start vuelve a ES. Consumo en juego ~0.84 A. Calibración cruda no necesaria (SDL reconoce el mando como GameController).
- ✅ F3: probe 15 s 60 fps con 200+500; soak de 60 min SoC máx 77.3 °C (máx GPU 75.4 °C), 0.39 núcleos, 70 MB RSS ✅ con techo 82 °C.
