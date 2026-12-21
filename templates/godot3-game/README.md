# Plantilla S2 — Godot 3.6 GLES2 + FRT (2D con mucho contenido / 3D low-poly)

**Estado: confirmada en F1 (2026-12-21) con `frt_3.6`.** `frt_3.5.2` (Godot 3.5.3) queda como fallback documentado. No usar Godot 4 en R36S.

Validado en consola: `Godot Engine v3.6.stable.frt`, `OpenGL ES 2.0 Renderer: Mali-G31`, 640×480, 60 fps, save en `conf/`, soak 30 s: 0.41 núcleos, 144 MB RSS, 65.8 °C máx. Pendiente: pulsación física del mando/teclado mapeado y assets importados.

## Estructura

```
port.json                        manifiesto PortMaster (runtime frt_3.6, arch aarch64)
R36S Godot3 Template.sh          lanzador PortMaster: monta frt_3.6, gptokeyb, XDG_DATA_HOME
r36sgodot3template/
  r36s.gptk                      mapeo R36S -> teclas (gptokeyb)
  gamedata/game.pck              export desde Godot 3.6 (no versionado)
project/                         proyecto Godot 3.6 (GLES2, 640x480, GDScript tipado)
  project.godot
  export_presets.cfg             preset "Linux/X11" para exportar PCK
  scenes/Main.tscn
  scripts/main.gd
```

## Exportar el `.pck`

Con el editor Godot **3.6** (no 4.x): abrir `project/` → Proyecto → Exportar → preset `Linux/X11` → **Export PCK/ZIP** → guardar como `r36sgodot3template/gamedata/game.pck`.

También por CLI con Godot 3.6 headless (probado en F1, PCK de 8.7 KB):

```bash
Godot_v3.6-stable_linux_headless.64 --path project \
  --export-pack "Linux/X11" r36sgodot3template/gamedata/game.pck
```

Sin `game.pck` el lanzador muestra mensaje y sale sin tocar nada.

## Reglas de la plantilla

- Render **GLES2** (`rendering/quality/driver/driver_name="GLES2"`), viewport 640×480, stretch `2d`/`keep`, `Engine.target_fps = 60`.
- **GDScript tipado**, sin C#, sin GDExtension salvo `.so` aarch64 propio.
- Input por teclado mapeado con `r36s.gptk` (FRT no usa el joystick para el juego): flechas/WASD, `Z` = A, `X` = B, `Esc` (Select) = salir. `FRT_NO_EXIT_SHORTCUTS` y `GODOT_SILENCE_ROOT_WARNING=1` activos.
- Guardado atómico: `ConfigFile.save("user://save.tmp")` + `Directory.rename()` a `user://save.cfg`; `XDG_DATA_HOME` apunta a `conf/` del puerto.
- Audio de demo generado con `AudioStreamSample` (tono 880 Hz, bytes PCM escritos a mano; `PoolByteArray.encode_s16` no existe en 3.6); sin assets externos.
- Probe automático: con `R36S_PROBE=1` (y opcional `R36S_PROBE_SECS=<2..300>`) escribe `user://probe.txt` con engine, adapter, ventana, FPS y sale solo.
- Escena de calibración F3: `R36S_STRESS=1` dibuja entidades y partículas con `draw_circle`/`draw_rect` en `_draw()` (ajustables con `R36S_STRESS_ENTITIES` y `R36S_STRESS_PARTICLES`, por defecto 60 y 150). Rendimiento: 200+500 → 32 fps, 100+250 → 49 fps, 60+150 → 60 fps. **Térmica (soak)**: 60+150 → SoC 85 °C en <5 min y apagón por baja tensión de batería; 30+75 → 83.8 °C en 90 s. **No usar `_draw()` inmediato para gameplay numeroso**: entidades y partículas con `Sprite`/`AnimatedSprite`/`MultiMeshInstance2D`; `_draw()` solo HUD/efectos contados. Presupuesto S2 revisado: CPU sostenida ≤0.6 núcleos, escena de sprites, pendiente soak de 60 min que confirme ≤80 °C.

## Presupuesto S2 (provisional, calibrar en F3)

- 2D: 60 fps, RSS ≤256 MB (objetivo 220), CPU ≤2.0 núcleos, arranque ≤8 s.
- 3D low-poly (solo turnos/isométrico sencillo): 30–60 fps, ≤~15k triángulos/frame, 1 luz direccional, sin sombras en tiempo real ni postproceso.
- Si el juego es 3D en tiempo real o no cabe tras recortar → S3 (nativo).

## F1 — resultados y pendientes

- ✅ `frt_3.6.squashfs` descargado con `harbourmaster runtime_check` (11.75 MB) y funcionando bajo Sway con fullscreen vía `pm_platform_helper`.
- ✅ Medido en soak: CPU media 0.41 núcleos, RSS 144 MB, SoC máx 65.8 °C, MemAvailable 559 MB. Dentro de presupuesto.
- ✅ Prueba física (usuario): `r36s.gptk` mueve con cruceta y stick, tono audible al recoger, save (`best=23`) y Select (→ Esc) sale a ES desmontando el runtime. Consumo en juego ~0.85–0.87 A.
- ⚠️ Pendiente: probar assets importados (texturas/audio) en el PCK; soak 60 min (F3).
