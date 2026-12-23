# Vania Slice — vertical slice 2D de acción tipo Castlevania (S1 LÖVE 11.5)

Primer juego del stack **S1** para R36S (objetivo primario) y secundarios PC/Steam Deck, Android/iOS; web evaluada con love.js (el roguelike de acción no la requiere, ver `docs/guides/roguelike-s1-handoff.md`). Lienzo interno **320×240** (4:3, pixel-perfect ×2 en R36S) escalado de forma entera y centrado en cualquier ventana. Ficha de stack y presupuesto: [`STACK.md`](STACK.md).

## Estado

- Esqueleto jugable: 2 salas enlazadas (`Entrada` → `Capilla`), jugador con correr/saltar variable/latigazo, 2 tipos de enemigo (caminante y murciélago), pinchos, meta final, HUD (vida, enemigos, mejor tiempo), pausa y guardado atómico.
- Datos de salas en `src/rooms.lua` con formato metroidvania-ready (id, spawns, salidas entre salas, meta): el modo lineal es un caso particular.
- SFX sintetizados en runtime (`src/audio.lua`, placeholder); sin assets externos todavía.
- Tests puros (28): física AABB/one-way/pinchos, escalado, deadzone, validez de salas.
- **Probado en PC con LÖVE 11.5** (Windows, `lovec.exe`, NVIDIA GT 730): probe+autoplay a ~60 fps, ventana 640×480 con canvas 320×240 ×2, transición Entrada→Capilla, meta alcanzada en 10.44 s y guardado `best_time`/`runs` persistido.
- **Probado en R36S (ROCKNIX nightly 20261223, runtime `love_11.5`)**: `OpenGL ES 3.2 Mali-G31`, 640×480 `scale=2 offset=0,0`, `r36s_Gamepad` como GameController, autoplay cruzó a Capilla y llegó a meta; `fps=60` con el cap explícito (solo vsync dejaba ~73 fps en nightly), screenshot verificado, save `best_time=10.10 runs=3`. Requirió extraer `PortMaster.zip` de fábrica a `/storage/roms/ports/` y copiar `/usr/config/PortMaster/control.txt`+`mapper.txt` (la imagen nightly viene sin PortMaster instalado).
- **Spike web con love.js 11.5 (Chrome headless + SwiftShader)**: `vaniaslice.love` (13.7 KB) corre a **60 fps**, renderer `OpenGL ES 2.0 (WebGL 1.0)`, autoplay completó las 2 salas y la meta en 10.44 s, screenshot verificado (`docs/guides/web-lovejs-spike.md`). Pendiente en web: audio tras gesto de usuario, gamepad real, táctil y rendimiento con carga densa.
- Cap de frame explícito en `love.update` (inicio-a-inicio, 1/60 s) para no depender solo de vsync.
- Pendiente: assets pixel-art y música reales, remapeo de controles, táctil móvil, prueba física jugable en consola con el mando (el probe/autoplay por SSH ya pasó), decisión Castlevania lineal vs metroidvania.

## Estructura

```
port.json / Vania Slice.sh        empaquetado PortMaster (runtime compartido love_11.5)
vaniaslice/gamedata/
  conf.lua                        identity, 640x480 inicial, ventana redimensionable, sin physics/video
  main.lua                        estados, jugador, enemigos, ataque, salas, HUD, probe/autoplay
  src/input.lua                   acciones lógicas teclado + GameController SDL (+ fallback crudo)
  src/physics.lua                 AABB sobre tiles + one-way + pinchos (puro)
  src/rooms.lua                   datos de salas + validación (puro)
  src/scale.lua                   escalado entero 4:3 → cualquier ventana (puro)
  src/save.lua                    guardado clave=valor atómico (mismo formato que plantillas)
  src/audio.lua                   SFX sintetizados (mono 22.05 kHz)
  src/util.lua                    clamp + deadzone (puro)
tests/run.lua                     tests Lua 5.1+ sin LÖVE
```

## Controles

| Acción | Teclado | Mando (SDL GameController) |
|---|---|---|
| Mover | Flechas / A-D | Cruceta o stick izquierdo |
| Saltar (variable) | Z / Espacio / C | **A** (botón derecho en R36S, logical `a`) |
| Atacar (latigazo) | X / J / V | **X** (botón arriba en R36S, logical `x`) |
| Pausa | P / Enter | Start |
| Atrás / salir desde pausa | Esc | Select (Back) |
| Salir directo | Ctrl+Q | Fn+Start (Guide+Start) |

La UI no muestra glifos de botón todavía (para portabilidad); en PC/Steam Deck los botones Xbox estándar coinciden con SDL.

## Probar en PC

```bash
love vaniaslice/gamedata
love vaniaslice/gamedata --probe          # sale solo y escribe probe.txt/probe.png
love vaniaslice/gamedata --probe --probe-secs 15 --autoplay   # bot: avanza, salta y ataca solo (recorre salas/meta)
lua tests/run.lua                          # 28 tests puros (Lua 5.1+/5.4)
```

Probe: flags `--probe`, `--probe-secs N` (2–300, def. 5), `--autoplay`; equivalentes por entorno `R36S_PROBE=1`, `R36S_PROBE_SECS`, `R36S_AUTOPLAY=1` (los flags hacen falta en web/love.js, donde no se pueden definir variables de entorno). Escribe `probe.txt` (renderer, ventana, canvas/scale, mando, FPS, kills) y `probe.png` en el directorio de guardado y termina con 0.

## Presupuesto R36S (S1)

- 60 fps con vsync; techo térmico **SoC ≤82 °C en soak de 60 min** en descarga.
- CPU ≤0.5 núcleos, RSS ≤200 MB (objetivo ≤160), arranque ≤5 s.
- Lienzo 320×240 ×2 = 640×480; sin postproceso/MSAA; transparencias mínimas (GPU tile-based).
- Referencia F3: S1 LÖVE aguantó 200 entidades + 500 partículas a 60 fps (RSS 70 MB, SoC máx 77.3 °C en 60 min); la slice va muy por debajo (≤8 entidades activas + efectos).

## Portabilidad (secundario: PC/Steam Deck, Android/iOS, web)

- El juego usa solo APIs LÖVE + `love.filesystem` (guardado portable) y ventana redimensionable con escalado entero y pillarbox; en R36S 640×480 da ×2 exacto.
- Input centralizado en acciones (`src/input.lua`): añadir bindings/teclado/táctil no toca la lógica.
- PC/Steam Deck: LÖVE 11.5 x86_64 nativo (`love vaniaslice/gamedata`), sin cambios de código.
- Android/iOS: runtime oficial LÖVE 11.5; falta empaquetado y controles táctiles.
- Web: spike `love.js 11.5` (2dengine) ✅ — el mismo `.love` corre a 60 fps con renderer GLES2/WebGL1, autoplay completó las 2 salas y la meta en 10.44 s (`docs/guides/web-lovejs-spike.md`). Sin cambios de código; pendientes antes de prometer web: audio/fullscreen tras gesto, gamepad real, táctil/móvil y carga densa (sin LuaJIT). Godot 4 (F4) sigue como alternativa no bloqueante si web/metroidvania pesa mucho.
- No hay código específico de R36S en la lógica; `Vania Slice.sh` y `conf.lua` (640×480, identity) son la capa de plataforma.

## Próximos pasos

1. Pipeline de assets real (Aseprite → PNG/atlas, Tiled/LDtk o `rooms.lua` ampliado, música OGG).
2. Prueba física jugable en consola con mando real y soak de 60 min del juego final (presupuesto S1 ≤82 °C).
3. Decidir alcance: Castlevania lineal (fases) vs metroidvania (mapa, habilidades, puertas con requisito, mapa UI) — `rooms.lua` ya soporta salas enlazadas.
4. Remapeo de controles y glifos por plataforma; táctil en móvil si se apunta a Android/iOS.
5. Web opcional: validar audio tras gesto, gamepad real, táctil/móvil y carga densa con love.js si se quiere este título en navegador.

Referencia para el roguelike de acción S1: `docs/guides/native-game-stacks.md` y `docs/guides/roguelike-s1-handoff.md`.
