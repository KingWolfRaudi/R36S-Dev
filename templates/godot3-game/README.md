# Plantilla S2 — Godot 3.6 GLES2 + FRT (2D con mucho contenido / 3D low-poly)

**Estado: confirmada en F1 (2026-12-21) con `frt_3.6`; alcance restringido en F3.** `frt_3.5.2` (Godot 3.5.3) queda como fallback documentado. No usar Godot 4 en R36S. **Solo UI/contenido/turnos/lógica ligera**: la acción 2D con muchas entidades activas por frame en GDScript supera el techo térmico de 82 °C (ver F3); para eso usar S3.

Validado en consola: `Godot Engine v3.6.stable.frt`, `OpenGL ES 2.0 Renderer: Mali-G31`, 640×480, 60 fps, save en `conf/`, soak 30 s: 0.41 núcleos, 144 MB RSS, 65.8 °C máx. Prueba física F1 OK (gptokeyb + cruceta/stick, audio, puntos, Select sale). F3: assets importados (`tile.png`, `click.wav`) en PCK y escena UI+turnos validada 60 min en descarga (0.38 núcleos, 152 MB RSS, SoC máx 81.5 °C).

## Estructura

```
port.json                        manifiesto PortMaster (runtime frt_3.6, arch aarch64)
R36S Godot3 Template.sh          lanzador PortMaster: monta frt_3.6, gptokeyb, XDG_DATA_HOME
build-pck.sh                     importa assets y exporta game.pck (GODOT_BIN=Godot 3.6)
r36sgodot3template/
  r36s.gptk                      mapeo R36S -> teclas (gptokeyb)
  gamedata/game.pck              export desde Godot 3.6 (no versionado)
project/                         proyecto Godot 3.6 (GLES2, 640x480, GDScript tipado)
  project.godot
  export_presets.cfg             preset "Linux/X11" para exportar PCK
  scenes/Main.tscn
  scripts/main.gd
  assets/tile.png (+ .import)    sprite 16x16 importado (escena UI de calibración)
  assets/click.wav (+ .import)   beep 880 Hz importado (escena UI)
```

## Exportar el `.pck`

Con el editor Godot **3.6** (no 4.x): abrir `project/` → Proyecto → Exportar → preset `Linux/X11` → **Export PCK/ZIP** → guardar como `r36sgodot3template/gamedata/game.pck`.

También por CLI con Godot 3.6 headless (importa assets y exporta; PCK con assets ~26 KB):

```bash
GODOT_BIN=/ruta/Godot_v3.6-stable_linux_headless.64 ./build-pck.sh
```

`build-pck.sh` ejecuta primero `--editor --quit` para importar `assets/` (genera `assets/*.import` y `.import/`); sin ese paso el PCK no incluye texturas/audios importados. Sin `game.pck` el lanzador muestra mensaje y sale sin tocar nada.

## Reglas de la plantilla

- Render **GLES2** (`rendering/quality/driver/driver_name="GLES2"`), viewport 640×480, stretch `2d`/`keep`, `Engine.target_fps = 60`.
- **GDScript tipado**, sin C#, sin GDExtension salvo `.so` aarch64 propio.
- Input por teclado mapeado con `r36s.gptk` (FRT no usa el joystick para el juego): flechas/WASD, `Z` = A, `X` = B, `Esc` (Select) = salir. `FRT_NO_EXIT_SHORTCUTS` y `GODOT_SILENCE_ROOT_WARNING=1` activos.
- Guardado atómico: `ConfigFile.save("user://save.tmp")` + `Directory.rename()` a `user://save.cfg`; `XDG_DATA_HOME` apunta a `conf/` del puerto.
- Audio de demo generado con `AudioStreamSample` (tono 880 Hz, bytes PCM escritos a mano; `PoolByteArray.encode_s16` no existe en 3.6); sin assets externos.
- Probe automático: con `R36S_PROBE=1` (y opcional `R36S_PROBE_SECS=<2..300>`) escribe `user://probe.txt` con engine, adapter, ventana, FPS y sale solo.
- Escena de calibración F3 (modos, ajustables con `R36S_STRESS_ENTITIES` y `R36S_STRESS_PARTICLES`):
  - **`R36S_STRESS=1` (MultiMeshInstance2D, por defecto 60+150)**: barrido 200+500 → 39 fps, 120+300 → 49, 100+250 → 59, 80+200 → 59, 60+150 → 60 fps. El coste es de lógica GDScript por entidad/frame, no de dibujo. **Soak**: 60+150 → CPU 0.88 núcleos, SoC **85.4 °C** en 30 s; 20+50 → CPU 0.58 núcleos, SoC **83.5 °C** en 70 s desde 64.6 °C en reposo (con cargador). Ambos >82 °C, abortados.
  - **`R36S_STRESS_MODE=draw` (`_draw()` inmediato, 60+150)**: 200+500 → 32 fps; 60+150 → 60 fps pero SoC **85 °C** en <5 min y apagón por baja tensión; 30+75 → 83.8 °C en 90 s.
  - **Conclusión**: en S2 (Godot 3 GLES2) las decenas de entidades actualizadas por frame en GDScript cuestan 0.6–1.0 núcleos de CPU y superan el techo de 82 °C; reservar S2 a **UI/contenido/turnos/lógica ligera** y escalar acción 2D densa a **S3 nativo**. Evitar `_draw()` por entidad; usar nodos `Sprite`/`MultiMesh` no basta si la lógica por frame es pesada. Cualquier juego S2 debe pasar su propio soak de 60 min ≤82 °C.
  - **`R36S_STRESS_MODE=ui` (alcance S2 real + assets importados)**: `tile.png` (24 `Sprite` con textura importada), 6 `Label` y `click.wav` (audio importado); lógica de "turno" cada 0.2 s (no cada frame) y beep cada 0.6 s. Probe 15 s: **60 fps**, sin errores. Pensado para soak de 60 min ≤82 °C con el cargador desconectado.

## Presupuesto S2 (calibrado en F3)

- 2D: 60 fps, RSS ≤256 MB (objetivo 220), arranque ≤8 s; **CPU sostenida objetivo ≤0.5–0.6 núcleos** (F3: con ~0.6 núcleos sostenidos la consola pasa de 82 °C con cargador; la escena mínima midió 0.41 núcleos / 65.8 °C en 30 s en descarga). Escenas con muchas entidades activas por frame en GDScript → no aptas; reducir lógica por frame o pasar a S3.
- 3D low-poly (solo turnos/isométrico sencillo): 30–60 fps, ≤~15k triángulos/frame, 1 luz direccional, sin sombras en tiempo real ni postproceso; validar soak propio.
- Si el juego es 3D en tiempo real, acción 2D con muchas entidades o no cabe tras recortar → S3 (nativo).

## F1/F3 — resultados

- ✅ `frt_3.6.squashfs` descargado con `harbourmaster runtime_check` (11.75 MB) y funcionando bajo Sway con fullscreen vía `pm_platform_helper`.
- ✅ Medido en soak: CPU media 0.41 núcleos, RSS 144 MB, SoC máx 65.8 °C, MemAvailable 559 MB. Dentro de presupuesto.
- ✅ Prueba física (usuario): `r36s.gptk` mueve con cruceta y stick, tono audible al recoger, save (`best=23`) y Select (→ Esc) sale a ES desmontando el runtime. Consumo en juego ~0.85–0.87 A.
- ✅ F3 opcional: assets importados en PCK (26.5 KB) con `build-pck.sh`; escena `R36S_STRESS_MODE=ui` 60 fps, soak 60 min en descarga: 0.38 núcleos, 152 MB RSS, SoC máx 81.5 °C (p95 78.5 °C) ✅.
- ✅ F3 rechazos documentados arriba (`_draw()` y MultiMesh con lógica densa → 83.5–85.4 °C); no usar S2 para acción 2D densa.
