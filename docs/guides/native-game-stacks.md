# Guía de stacks de desarrollo de juegos nativos — R36S

Guía operativa del ADR [`docs/adr/0001-stack-nativo-r36s.md`](../adr/0001-stack-nativo-r36s.md). Objetivo: elegir stack según estilo y alcance, y trabajar dentro de un contrato y unos presupuestos comunes.

## 1. Selector rápido

| Estilo / alcance | Stack | Runtime | Plantilla |
|---|---|---|---|
| 2D pixel-art/retro: arcade, acción, plataformas, puzzle, roguelike, shmup; HUD/menús simples | **S1 — LÖVE 11.5** | `love_11.5` (compartido) | `templates/love-game/` |
| 2D con mucho contenido/UI/escenas: RPG, aventura, gestión, táctica, narrativo; 3D low-poly por turnos/isométrico; **poca lógica activa por frame** | **S2 — Godot 3.6 GLES2 + FRT** (confirmado F1; alcance restringido F3) | `frt_3.6` (fallback `frt_3.5.2`) | `templates/godot3-game/` |
| 3D real/low-poly en tiempo real (PS1/early-3D); **acción 2D con muchas entidades activas por frame**; port de motor C/C++ | **S3 — Rust + SDL2 + GLES 3.2** | binario propio | `templates/native-rust/` |

**Árbol de decisión**

1. ¿3D en tiempo real, acción 2D con muchas entidades activas por frame, o port de motor C/C++? → S3.
2. ¿3D low-poly por turnos/isométrico simple? → S2.
3. ¿2D con mucho contenido, UI rica, escenas/animación complejas, mapas grandes y poca lógica activa por frame? → S2.
4. ¿2D con HUD/menús simples, alcance acotado y entidades activas moderadas (~200 + ~500 partículas validadas en S1)? → S1.
5. Siempre: vertical slice primero; si no cabe en presupuesto (incluido el térmico de 60 min ≤82 °C) tras recortar → escalar con medición.

**Vetos**: Godot 4.x, Godot C#/Mono, LÖVE 12 (no liberado), Unity/Unreal/GameMaker, Electron/WebGL, box86/64, Vulkan-only, OpenGL de escritorio, overclock por defecto. Si el juego encaja en un motor de contenido ya presente (OpenBOR, Solarus, GZDoom, ScummVM), usar ese motor.

## 2. Contrato `R36S-Target v1`

| Área | Regla |
|---|---|
| Dispositivo | R36S original, panel4, ROCKNIX 20261201, aarch64, glibc 2.44. Clones fuera de alcance |
| Ventana/render | Wayland bajo Sway + SDL2/EGL + GLES 3.2 (blob `libmali`); sin GL de escritorio; sin depender de Vulkan/Panfrost |
| Pantalla | 640×480 @ 59.936 Hz; vsync ON; cap 60 fps (30 bloqueados solo en 3D real); nunca sin cap |
| Input | `r36s_Gamepad`: A=305/EAST, B=304/SOUTH, X=307/NORTH, Y=308/WEST, L2/R2 digitales; deadzone 64/1800; normalizar por eje; Fn+Start sale; atender SIGTERM |
| Audio | SDL2 → PipeWire; 48 kHz; no tocar `Playback Mux` (debe seguir `HP`); altavoz mono; música OGG Vorbis, SFX WAV cortos |
| Guardado | Solo `/storage` (`XDG_DATA_HOME` = `conf/` del puerto), tmp + rename, formato `clave=valor` común, máx. 16 KiB |
| Empaquetado | PortMaster aarch64 (`port.json` v2, lanzador `.sh` LF); runtime compartido en S1/S2; binario propio en S3 |
| Energía/térmica | Sin OC: CPU 1296 MHz stock, GPU 560 MHz; sin governor `performance` fijo; **SoC máx ≤82 °C en soak de 60 min** (alarma >82 °C; media orientativa ≤76 °C). Trips del kernel: 70/85 °C pasivos, 115 °C crítico; nunca sostener carga que roce 85 °C. Corriente ≤1.2 A de media en descarga |
| Red | No obligatoria; sin dongle no hay WiFi/Bluetooth |
| Vídeo | Sin cinemáticas pesadas ni dependencia de MPP/Hantro |
| Alcance | Un juego = un stack = un runtime; cambio solo en gate con medición y ADR |

## 3. Stacks en detalle

### S1 — LÖVE 11.5

- **Stack**: LÖVE 11.5 (Lua 5.1/LuaJIT) + SDL2 + GLES; runtime compartido `love_11.5`; libs fijadas `bump.lua`, `hump`, `anim8`, STI; Tiled + Aseprite; LuaLS + `luacheck`; `.love` + `port.json`.
- **Alcance**: 2D pixel-art, HUD/menús simples, hasta ~200 entidades activas y ~500 partículas/proyectiles (inicial), 1–3 h de contenido, sin 3D.
- **Presupuesto**: 60 fps (media ≥58); RSS ≤200 MB; CPU ≤2.0 núcleos; arranque ≤5 s; VRAM/atlas ≤64 MB.
- **Cuidados**: LuaJIT ARM64 con zona JIT limitada (`jit.off()` si hay recompilación constante); evitar allocations por frame; FFI nativo solo con `.so` aarch64; shaders GLSL ES.
- **Plantilla**: `templates/love-game/` — incluye mando SDL con fallback calibrado, save atómico, salida Fn+Start, demo sin assets y test de lógica pura (`tests/test_util.lua`).
- **Web (spike 2026-12-23)**: `love.js 11.5` (2dengine) ejecutó Vania Slice sin cambios de código: 60 fps, GLES2 sobre WebGL1, 2 salas + meta en 10.44 s (`docs/guides/web-lovejs-spike.md`). Viable para 2D ligero/medio; pendiente audio tras gesto, gamepad real, táctil/móvil y carga densa (sin LuaJIT).

### S2 — Godot 3.6 GLES2 + FRT (condicional)

- **Stack**: Godot 3.6 GLES2 + GDScript tipado (sin C#; sin GDExtension salvo `.so` aarch64); runtime `frt_3.6` (fallback `frt_3.5.2`/Godot 3.5.3); input por teclado con `r36s.gptk` + gptokeyb; `FRT_NO_EXIT_SHORTCUTS`; export `.pck`.
- **Alcance**: 2D con muchos sistemas/escenas/mapas/diálogos y **poca lógica activa por frame**; 3D low-poly por turnos/isométrico sencillo; no acción 3D en tiempo real ni acción 2D con muchas entidades activas por frame (→ S3).
- **Presupuesto**: 60 fps en 2D; 30–60 fps en 3D low-poly; RSS ≤256 MB (objetivo 220); CPU ≤2.0 núcleos; arranque ≤8 s; VRAM ≤96 MB; 3D ≤~15k triángulos/frame, 1 luz direccional, sin sombras en tiempo real ni postproceso.
- **Condición**: F1 debe validar `frt_3.6` en la unidad. Si falla: fijar `frt_3.5.2` o descartar S2.
- **Plantilla**: `templates/godot3-game/` — proyecto GLES2 640×480, `Main.tscn`, `main.gd` con save atómico, `r36s.gptk`, lanzador FRT.

### S3 — Nativo Rust + SDL2 + GLES 3.2

- **Stack**: Rust primario + `sdl2` (enlazado dinámico contra la SDL2 2.32.10 del sistema, con Wayland/ALSA; `sdl2-bundled` estático queda como feature opcional que exige sysroot Wayland) + `glow`/EGL + GLES 3.2; C++17 solo al reutilizar motor C/C++ existente; `raylib-sys` solo para prototipos; build WSL/Ubuntu con `gcc-aarch64-linux-gnu`; binario propio en `gamedata/`.
- **Alcance**: 3D real/low-poly en tiempo real; 2D denso que excede S1/S2; ports.
- **Presupuesto**:

| Perfil | FPS | Resolución | Límites iniciales |
|---|---|---|---|
| 2D denso | 60 | 640×480 | RSS ≤200 MB (objetivo 160), CPU ≤2.0 núcleos, arranque ≤3 s |
| 3D low-poly | 60 | 640×480 o 480×360 interno | ≤~25k triángulos/frame, ≤~150 draw calls, 1 luz direccional por vértices, sin sombras en tiempo real |
| 3D real/PS1-style | 30 bloqueados | 320×240–480×360 interno | ≤~40k triángulos/frame, ≤~200 draw calls, luz horneada/vertex color, sin postproceso |

  Común: RSS ≤256 MB duro, CPU ≤2.5 núcleos en 3D, SoC ≤70 °C, corriente ≤1.2 A, VRAM ≤96 MB (ETC2/ASTC).
- **Cuidados**: sin GL de escritorio (EGL/GLES únicamente); bajo Sway usar backend SDL Wayland (no `PLATFORM_DRM` de raylib: bug de `fbCache` con blob Mali); input en ejes de pantalla (Y abajo) → invertir Y al pasar a NDC (`input::ndc_delta`, regresión detectada en F1); GPU tile-based → evitar overdraw, transparencias apiladas, MSAA y postproceso; si el slice 3D no sostiene 30 fps con recortes, recortar diseño o descartar concepto (no subir OC).
- **Plantilla**: `templates/native-rust/` — crate independiente; `lib` testeable sin SDL2 (`cargo test --lib --no-default-features`, 14 tests), `main.rs` con ventana GLES 3.2, shaders GLES 3.00, GameController, save atómico, CI de build cruzado.

## 4. Presupuestos y telemetría

Límites operativos. Los presupuestos por stack se están calibrando en F3 (`docs/scorecards/f3-calibration.md`); los datos de hardware verificados están en `HARDWARE.md`.

**Calibración F3 (probes de 15 s + soaks de 60 min; detalle en `docs/scorecards/f3-calibration.md`)**:
- **S1 LÖVE**: 200 entidades + 500 partículas → 60 fps. Soak 60 min: CPU 0.39 núcleos, RSS 70 MB, **SoC máx 77.3 °C** → ✅ con techo 82 °C (❌ con el objetivo inicial 70/75, ya descartado).
- **S2 Godot 3.6 + FRT**: `_draw()` inmediato (200+500 = 32 fps; 60+150 = 60 fps pero SoC 85 °C en <5 min y apagón por baja tensión) y `MultiMeshInstance2D` (60+150 → CPU 0.88 núcleos, SoC 85.4 °C en 30 s; 20+50 → CPU 0.58, SoC 83.5 °C en 70 s con cargador) → **rechazado para gameplay con decenas de entidades actualizadas por frame en GDScript**. El coste es de lógica GDScript, no de dibujo. **Alcance S2 revisado**: UI/contenido/turnos/lógica ligera; acción 2D densa → S3. Presupuesto S2: CPU sostenida objetivo ≤0.5–0.6 núcleos; cada juego debe pasar su soak de 60 min ≤82 °C.
- **S3 Rust nativo**: 1728 cubos / 20 736 triángulos / 1 draw call → 59.9 fps; soak 60 min: CPU 0.13 núcleos, RSS 51 MB, **SoC máx 79.6 °C** (margen 0.4 °C) → ✅ con techo 82 °C. Binario ~530 KB stripped. Pendiente probar más draw calls (presupuesto de ≤150 draw calls sin medir aún).
- **Techo térmico revisado**: SoC máx ≤82 °C en soak de 60 min (`soak_summary.py` por defecto `--max-temp 80 --alarm-temp 80`). Trips kernel: 70/85 pasivos, 115 crítico. El calor lo manda GPU/overdraw (partículas, transparencias, resolución) más que la CPU; 10–20 min para estabilizar.

| Métrica | Objetivo | Límite duro |
|---|---|---|
| FPS | 60 (3D real: 30 bloqueados) | media <58 o hitches >50 ms |
| Tiempo de frame | ≤16.6 ms (3D real: ≤33.3 ms) | 33 ms (3D real: 40 ms) |
| CPU juego | ≤2.0 núcleos (3D: ≤2.5) | >2.5 núcleos sostenido |
| RSS juego | S1 ≤200 MB, S2 ≤220 MB, S3 ≤160–200 MB | 256 MB |
| Memoria libre total | ≥250 MB disponibles | <150 MB |
| Temperatura SoC | ≤82 °C máx en soak de 60 min (media orientativa ≤76 °C) | >82 °C → alarma y recortar carga; 85 °C trip pasivo kernel |
| Consumo batería | ≤1.2 A de media; **capacidad real medida ≈1.19 Ah útiles (~36 % de 3.4 Ah)** → ≈1.4 h a 0.85 A | >1.2 A; gauge de % no fiable (vacío ≈71–53 % mostrado; usar tensión bajo carga ≈3.3 V) |
| Arranque | S1 ≤5 s, S2 ≤8 s, S3 ≤3 s | 10 s |

**Soak en consola**

```sh
# En la R36S (busybox sh). -p = nombre en /proc/<pid>/comm (máx. 15 chars) o PID.
sh r36s-soak.sh -p love.aarch64 -d 3600 -i 5 -o /storage/soak-love.csv

# En el PC: resumen + evaluación de presupuesto (rc 0 ok, 1 violaciones, 2 CSV inválido)
python scripts/soak_summary.py soak-love.csv
python scripts/soak_summary.py soak-love.csv --max-temp 70 --alarm-temp 75 --max-rss-mb 256 --max-current 1.2 --max-cpu-cores 2.5
```

Columnas del CSV: `timestamp,elapsed_s,pid,cpu_pct,rss_kb,mem_available_kb,soc_c,gpu_c,current_a,voltage_v`. Si el proceso desaparece se escribe una fila `dead` y el resumen falla.

**Regla de oro**: si el juego no cabe en presupuesto, se recorta diseño (resolución interna, partículas, transparencias, frecuencia de actualización). Solo si aun así no cabe se justifica escalar de stack.

## 5. Escalado entre stacks

| Desde → hacia | Disparador |
|---|---|
| S1 → S2 | UI/escenas/contenido narrativo o animación compleja; mapas grandes; el equipo pierde tiempo construyendo tooling que el editor de Godot ya da |
| S1 → S3 | Presupuesto incumplido tras recortes (frame >16.6 ms, CPU >2 núcleos, RSS >200 MB); necesidad de 3D en tiempo real |
| S2 → S3 | 3D en tiempo real; fillrate/CPU de Godot no llega; hacen falta shaders/postproceso que GLES2/FRT no sostiene |
| S3 → S1/S2 | Raro: solo si el slice demuestra que el alcance cabe y no hay coste hundido en el motor nativo |

- El cambio se decide en un gate (vertical slice o hito), se documenta en el `STACK.md` del juego con la medición que lo motiva.
- Nunca dos engines en el mismo juego ni migraciones a mitad de producción sin gate.

## 6. Arranque de un juego nuevo

1. **Clasificar** estilo/alcance con el selector → stack inicial.
2. **Copiar plantilla** a `games/<slug>/` (o repo propio) y renombrar script `.sh`, carpeta, `port.json` (`name`, `items`, `title`) y `GAMEDIR` del lanzador.
3. **Crear `STACK.md`** del juego con este contenido mínimo:

```markdown
# STACK — <slug>
- Stack: S1 | S2 | S3 (motivo)
- Runtime/versión: love_11.5 | frt_3.6 | binario propio (versión)
- Presupuesto objetivo: FPS / resolución interna / RSS / CPU / temp / corriente
- Slice F3: fecha, resultado soak (CSV + resumen), violaciones y recortes aplicados
- Cambios de stack: fecha, desde→hacia, medición que lo justifica
- Pendientes F1 que afectan al juego: (p.ej. mapeo Fn+Start, audio)
```

4. **Implementar** manteniendo contrato (640×480, vsync/cap, input, audio, save atómico, salida Fn+Start, sin OC).
5. **Validar en consola**: F1 (runtime, mando, audio, save, salida) y soak de 60 min con `scripts/r36s-soak.sh` + `scripts/soak_summary.py`.
6. **Empaquetar** como puerto PortMaster (`port.json` v2 + lanzador + carpeta) y probar arranque desde ES.

## 7. Estado de validación

- **F1 (consola)**: ✅ ejecutado el 2026-12-21 por SSH (lanzando los puertos directamente con fullscreen vía `pm_platform_helper`, sin pulsar A en ES). Resultados en `docs/scorecards/f1-stack-probe.md`:
  - S1 LÖVE: GLES 3.2 Mali-G31, 60 fps, GameController `r36s_Gamepad`, audio source, save; soak 45 s → 0.24 núcleos, 70 MB RSS, 63.3 °C máx.
  - S2 FRT: `frt_3.6` descargado con `harbourmaster` y confirmado (`3.6-stable (frt)`, GLES2 Mali-G31, 60 fps); soak 30 s → 0.41 núcleos, 144 MB RSS, 65.8 °C máx.
  - S3 nativo: GLES 3.2 real bajo Sway, 59.9 fps medios, GameController, save; soak 30 s → 0.12 núcleos, 46 MB RSS, 60.0 °C máx.
  - Pruebas físicas (usuario): S1 movimiento (cruceta+stick), audio, puntos (`best=29`) y Fn+Start OK; S2 movimiento (gptokeyb), audio, puntos (`best=23`) y Select OK; S3 movimiento cruceta+stick y Fn+Start OK tras corregir el eje Y (NDC usa Y arriba; `input::ndc_delta`).
  - Consumo en descarga: reposo ~0.73–0.77 A; S1 ~0.84 A; S2 ~0.85–0.87 A; S3 ~0.76–0.88 A (presupuesto ≤1.2 A). Capacidad real medida 2026-12-23: **≈1.19 Ah / 4.33 Wh de 100 % a 3.30 V** (~36 % de diseño; ≈1.4 h a 0.85 A); el gauge de % no es fiable (cortó al 71 %). Sustituir celda para sesiones largas.
- **F2 (offline)**: hecho — ADR, guía, tres plantillas, kit de telemetría, validador y CI (`templates.yml`).
- **F3 (calibración)**: ✅ **cerrado** — S1 y S3 con soak de 60 min ✅ bajo el techo revisado de 82 °C; S2 rechazado también con MultiMesh (60+150 → 85.4 °C; 20+50 → 83.5 °C con cargador) → alcance S2 restringido a UI/contenido/turnos/lógica ligera (presupuesto de referencia: escena mínima 0.41 núcleos / 144 MB / 65.8 °C, validar cada juego con soak ≤82 °C) y acción 2D densa derivada a S3. Decisión aceptada; versiones/SHAs congelados en `docs/scorecards/f3-calibration.md`.
