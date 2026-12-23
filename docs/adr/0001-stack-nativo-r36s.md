# ADR 0001 — Stack fijo de desarrollo de juegos nativos para R36S

- **Fecha**: 2026-12-21
- **Estado**: Aceptado y **F3 cerrado** (2026-12-21). S2 confirmado en F1 con `frt_3.6` (fallback `frt_3.5.2` documentado). Techo térmico revisado a SoC ≤82 °C en soak de 60 min; S1 y S3 cumplen con sus escenas de estrés; **S2 restringido a UI/contenido/turnos/lógica ligera** (acción 2D densa → S3), decisión aceptada tras rechazar `_draw()` inmediato y MultiMesh con lógica GDScript pesada. Ver `docs/scorecards/f3-calibration.md`.
- **Alcance**: R36S original (panel4), ROCKNIX 20261201, aarch64. Clones fuera de alcance.
- **Relacionados**: `HARDWARE.md`, `docs/scorecards/d1-rocknix-r36s.md`, `docs/guides/native-game-stacks.md`, `templates/`, `scripts/r36s-soak.sh`.

## Contexto

La R36S no es "un PC en el bolsillo": 4× Cortex-A35 a 1008/1296 MHz, Mali-G31 MP2 a 560 MHz fijo con GLES 3.2 y Vulkan 1.3 (blob `libmali`), 981 MiB de RAM con ~300–330 MB ocupados por ES+Sway en reposo, pantalla 640×480 @ 59.936 Hz, sin ventilador y ~60 °C en reposo / 66 °C tras 24 s de Moonlight con decode software. El rootfs es squashfs de solo lectura; Sway/Wayland + PipeWire; no hay OpenGL de escritorio ni MPP de Rockchip.

El catálogo objetivo cubre tres estilos: **2D pixel-art/retro**, **3D low-poly** y **3D real/early-3D**, con alcances muy distintos (de un arcade de 2D a un RPG con mucho contenido o un juego 3D en tiempo real). El stack debe maximizar el rendimiento sin cocinar la consola, y el lenguaje/engine puede variar según el estilo y el alcance.

## Decisión

Tres stacks, un contrato común (`R36S-Target v1`) y un árbol de selección por alcance. Un juego = un stack = un runtime.

### S1 — LÖVE 11.5 (2D ligero/retro, por defecto)

- **Stack**: LÖVE 11.5, Lua 5.1/LuaJIT, SDL2 + GLES; runtime compartido `love_11.5` de PortMaster; libs fijadas `bump.lua`, `hump`, `anim8`, STI; Tiled + Aseprite; LuaLS/`luacheck`.
- **Alcance**: 2D pixel-art, HUD/menús simples, hasta ~200 entidades activas y ~500 partículas/proyectiles (presupuesto inicial), 1–3 h de contenido, sin 3D.
- **Presupuesto**: 60 fps; RSS ≤200 MB; CPU ≤2.0 núcleos; arranque ≤5 s; VRAM/atlas ≤64 MB.
- **Riesgos**: LuaJIT ARM64 con zona de código JIT limitada (`jit.off()` si hay thrashing); FFI nativo exige `.so` aarch64; shaders en GLSL ES.
- **Plantilla**: `templates/love-game/`.

### S2 — Godot 3.6 GLES2 + FRT (2D con contenido / 3D low-poly no exigente) — condicional

- **Stack**: Godot 3.6 GLES2, GDScript tipado (sin C#, sin GDExtension salvo `.so` aarch64); runtime `frt_3.6` (fallback validado `frt_3.5.2`/Godot 3.5.3); input por teclado con `r36s.gptk` (gptokeyb); `FRT_NO_EXIT_SHORTCUTS`.
- **Alcance**: 2D con mucho contenido/UI/escenas/mapas con **poca lógica activa por frame**; 3D low-poly por turnos o isométrico sencillo. No acción 3D en tiempo real ni acción 2D con muchas entidades activas por frame (→ S3).
- **Presupuesto**: 60 fps en 2D; 30–60 fps en 3D low-poly; RSS ≤256 MB (objetivo 220); **CPU sostenida ≤0.6 núcleos** (revisado en F3); arranque ≤8 s; 3D ≤~15k triángulos/frame, 1 luz direccional, sin sombras en tiempo real ni postproceso; SoC ≤82 °C en soak de 60 min.
- **Restricción F3 (alcance)**: ni `_draw()` inmediato (60+150 → 85 °C en <5 min; 30+75 → 83.8 °C en 90 s) ni `MultiMeshInstance2D` con lógica GDScript por entidad/frame (60+150 → CPU 0.88 núcleos, SoC 85.4 °C en 30 s; 20+50 → CPU 0.58, SoC 83.5 °C en 70 s con cargador) son sostenibles. El coste es de lógica GDScript, no de dibujo. **S2 queda para UI/contenido/turnos/lógica ligera**; acción 2D con muchas entidades activas por frame → S3. Presupuesto S2: CPU sostenida objetivo ≤0.5–0.6 núcleos; cada juego S2 debe pasar su soak de 60 min ≤82 °C.
- **Condición**: confirmada en F1 (2026-12-21): `frt_3.6` arranca, renderiza GLES2 a 60 fps y sale limpio en la unidad; `frt_3.5.2` queda como fallback documentado. Resultados en `docs/scorecards/f1-stack-probe.md`.
- **Plantilla**: `templates/godot3-game/`.

### S3 — Nativo Rust + SDL2 + OpenGL ES 3.2 (3D y techo alto)

- **Stack**: Rust primario (reutiliza workspace, target `aarch64-unknown-linux-gnu`, CI) + `sdl2` + `glow`/EGL + GLES 3.2; C++17 solo al reutilizar un motor C/C++ existente. Enlazado dinámico contra la SDL2 2.32.10 del sistema (Wayland/ALSA/GLES); `sdl2-bundled` estático queda como feature opcional que exige sysroot cruzado con Wayland (sin él, `wayland not available`). `raylib-sys` solo para prototipos.
- **Alcance**: 3D real/low-poly en tiempo real; 2D denso que excede S1/S2; ports nativos.
- **Presupuesto**:
  - 2D denso: 60 fps, RSS ≤200 MB (objetivo 160), CPU ≤2.0 núcleos, arranque ≤3 s.
  - 3D low-poly: 60 fps a 640×480 o 480×360 interno; ≤~25k triángulos/frame; ≤~150 draw calls; 1 luz direccional por vértices; sin sombras en tiempo real.
  - 3D real/PS1-style: **30 fps bloqueados**; 320×240–480×360 interno; ≤~40k triángulos/frame; ≤~200 draw calls; luz horneada/vertex color; sin postproceso.
  - Común: RSS ≤256 MB duro; CPU ≤2.5 núcleos en 3D; **SoC ≤82 °C en soak de 60 min** (techo F3; trips kernel 70/85/115 °C); corriente ≤1.2 A en descarga; VRAM ≤96 MB.
  - Calibración F3: escena 3D de 1728 cubos / 20 736 triángulos / 1 draw call → 59.9 fps y soak 60 min con CPU 0.13 núcleos, RSS 51 MB, SoC máx 79.6 °C (pasa con margen 0.4 °C).
- **Riesgos**: sin GL de escritorio; GPU tile-based (evitar overdraw/transparencias/MSAA/postproceso); no escribir renderer propio hasta que `glow`/raylib no cumplan; si el slice 3D no sostiene 30 fps con recortes, se recorta diseño o se descarta el concepto (no se sube a OC).
- **Plantilla**: `templates/native-rust/`.

### Contrato común `R36S-Target v1`

| Área | Regla |
|---|---|
| Render | Wayland bajo Sway + SDL2/EGL + GLES 3.2 (`libmali`); sin GL de escritorio; sin dependencia de Vulkan/Panfrost |
| Pantalla | 640×480 @ 59.936 Hz; vsync ON; cap 60 fps (30 bloqueados solo en 3D real); nunca sin cap |
| Input | `r36s_Gamepad`: A=305/EAST, B=304/SOUTH, X=307/NORTH, Y=308/WEST, L2/R2 digitales; deadzone 64/1800; normalizar por eje; Fn+Start sale; atender SIGTERM |
| Audio | SDL2 → PipeWire; 48 kHz; no tocar `Playback Mux` (debe seguir `HP`); altavoz mono; música OGG Vorbis, SFX WAV cortos |
| Guardado | Solo `/storage` (`$XDG_DATA_HOME` en `conf/` del puerto), tmp + rename, formato `clave=valor` común a S1/S3, tamaño máximo 16 KiB |
| Empaquetado | Puerto PortMaster aarch64 (`port.json` v2, `launch.sh` LF); runtime compartido en S1/S2; binario propio en S3 |
| Energía/térmica | Sin OC: CPU 1296 MHz stock, GPU 560 MHz; sin governor `performance` fijo; **SoC máx ≤82 °C en soak de 60 min** (alarma >82 °C; media orientativa ≤76 °C); trips kernel 70/85 pasivos, 115 crítico; corriente ≤1.2 A de media en descarga |
| Red | No obligatoria; sin dongle no hay WiFi/Bluetooth |
| Vídeo | Sin cinemáticas pesadas ni dependencia de MPP/Hantro |
| Alcance | Un juego = un stack = un runtime; cambio solo en gate con medición y ADR |

### Árbol de selección

1. ¿3D en tiempo real o port de motor C/C++? → **S3**.
2. ¿3D low-poly por turnos/isométrico simple? → **S2**.
3. ¿2D con mucho contenido, UI rica, escenas/animación complejas o mapas grandes **y poca lógica activa por frame**? → **S2** (alcance restringido F3; acción 2D densa con decenas de entidades actualizadas por frame → S3).
4. ¿2D con HUD/menús simples y alcance acotado? → **S1**.
5. En todos: vertical slice primero; si no cabe en presupuesto tras recortar → escalar de stack con medición.

## Alternativas descartadas

| Alternativa | Motivo |
|---|---|
| Godot 4.x (Compatibility + Weston) | Necesita weston anidado bajo Sway; RAM y fillrate altos para 1 GB; bug idle/sleep 4.3+; `--main-pack` desactivado por defecto en 4.6 ARM |
| Godot 3 como estándar único | Más peso y complejidad de input (gptokeyb) que LÖVE; se conserva solo para S2 |
| LÖVE como estándar único | Sin 3D real ni techo de rendimiento nativo; S3 cubre ese hueco |
| Unity/Unreal/GameMaker/C#/Mono | Sin export ARM Linux viable o peso excesivo |
| Electron/WebGL, box86/64 | Overhead de traducción o requisitos de RAM/GPU imposibles |
| Vulkan/Panfrost como base | El stack activo es blob `libmali` GLES 3.2; Vulkan/Panfrost quedan como experimentos, no dependencia |
| OC (1512 MHz CPU / GPU 650) | No forma parte de v1; solo tras soak stock y con rollback |

## Consecuencias

- **Positivas**: cada estilo tiene un techo claro y medible; S1 minimiza consumo y tiempo de iteración; S2 cubre productividad con editor donde aporta; S3 da el máximo control sin depender de runtimes pesados; contrato y telemetría comunes permiten comparar juegos entre stacks. F1 medido en la unidad: en reposo ~0.77 A; en juego S1 ~0.84 A, S2 ~0.86 A, S3 ~0.77 A; térmica de las escenas mínimas 60–66 °C.
- **Negativas**: tres toolchains que mantener (Lua, Godot 3 legacy, Rust); S2 depende de un runtime legacy y condicional; S3 tiene coste alto de tooling y solo se justifica por alcance.
- **F1 cerrado (2026-12-21)**: `love_11.5` OK (GLES 3.2, 60 fps, 70 MB RSS, 63.3 °C); `frt_3.6` descargado con `harbourmaster` y OK (GLES2 Mali-G31, 60 fps, 144 MB RSS, 65.8 °C); nativo Rust+SDL2+GLES 3.2 OK (59.9 fps, 46 MB RSS, 60.0 °C). Soak corto de 30–45 s dentro de presupuesto en los tres. Pruebas físicas con el usuario: movimiento, audio y salida OK en S1 (Fn+Start) y S2 (Select), movimiento y salida OK en S3 (Fn+Start); corregido eje Y invertido en S3 (`ndc_delta`, 16 tests). Consumo en descarga: reposo ~0.77 A, S1 ~0.84 A, S2 ~0.85–0.87 A, S3 ~0.76–0.78 A. Detalle en `docs/scorecards/f1-stack-probe.md`.
- **Nota de diseño S3**: el input llega en ejes de pantalla (Y abajo) y OpenGL NDC usa Y arriba; cualquier juego S3 debe invertir Y al mover en NDC (`input::ndc_delta`).
- **F3 (2026-12-21, casi cerrado)**: el objetivo inicial 70/75 °C resultó irreal en carga sostenida; techo revisado SoC ≤82 °C. S1 (200+500): soak 60 min, CPU 0.39 núcleos, RSS 70 MB, SoC avg 74.3 / máx 77.3 °C ✅. S3 (20 736 triángulos): soak 60 min, CPU 0.13 núcleos, RSS 51 MB, SoC avg 75.7 / máx 79.6 °C ✅. S2 con `_draw()` inmediato: 60+150 → 85 °C en <5 min y apagado por baja tensión de batería; 30+75 → 83.8 °C en 90 s; ❌ usar sprites/MultiMesh. `soak_summary.py` actualizado a 82 °C.
- **F3 S2 (2026-12-21)**: `MultiMeshInstance2D` 60+150 → 60 fps pero CPU 0.88 núcleos y SoC 85.4 °C en 30 s; 20+50 → CPU 0.58 y SoC 83.5 °C en 70 s desde 64.6 °C (con cargador). Rechazados; alcance S2 restringido a UI/contenido/turnos con poca lógica por frame y acción 2D densa derivada a S3. El presupuesto de S2 se validó después con la escena UI/turnos con assets importados en descarga 60 min (máx 81.5 °C, p95 78.5; ver sección de opcionales en la scorecard).
- **Versiones congeladas F3**: LÖVE 11.5, Godot 3.6.stable, `frt_3.6.squashfs` (`0907fdda…`), SDL2 2.32.10, sdl2 0.39/glow 0.18/glam 0.34; detalle y SHAs en `docs/scorecards/f3-calibration.md`.
- **Cierre F3 (2026-12-21) y opcionales completados (2026-12-23)**: S2 = UI/contenido/turnos con poca lógica por frame (escena UI con assets importados: 60 min en descarga, CPU 0.38 núcleos, RSS 152 MB, SoC máx 81.5 °C ✅ con techo 82); S3 PS1-style (32 928 triángulos, 138 draws, 30 fps): 60 min en descarga, CPU 0.23 núcleos, RSS 58 MB, SoC máx 79.2 °C ✅; S3 144 draw calls a 60 fps ✅; audio SDL2/PipeWire audible al pulsar A confirmado por el usuario ✅; guardia de baja tensión 3.30 V validada en real (cortó a los 38 min del primer intento S3) ✅. Capacidad real de batería medida (2026-12-23): **≈1.19 Ah / 4.33 Wh de 100 % a 3.30 V en carga** (~1.22–1.25 Ah hasta corte; **~36 % de los 3.4 Ah de diseño**), gauge de % no fiable (cortó al 71 %), autonomía ≈1.4 h a 0.85 A → valorar sustituir celda para sesiones largas.
- **Revisión**: al cerrar F3, y si ROCKNIX cambia de kernel/driver o aparece Godot 4 con soporte ligero real en RK3326.
- **Web y roguelike (decisión 2026-12-23)**: la web queda para otros títulos del catálogo, no es requisito del roguelike de acción Dead Cells-like → se elige **S1 LÖVE 11.5** (ya validado para acción 2D moderada; presupuesto ≤~150 entidades / ≤~300 partículas con margen bajo el estrés 200+500). Spike web S1 con **love.js 11.5** (2dengine): Vania Slice corrió a 60 fps (GLES2/WebGL1) sin cambios de código; límites pendientes: audio/fullscreen tras gesto, gamepad/táctil y carga densa (sin LuaJIT). S2 descartado para acción en tiempo real; S3 solo si el slice roguelike no cabe en S1 tras recortes. Handoff en `docs/guides/roguelike-s1-handoff.md`.

## Presupuestos: naturaleza de los números

Los límites de triángulos, draw calls, partículas, RSS, corriente y arranque son **presupuestos operativos iniciales**, no límites del datasheet ni mediciones de esta unidad. Los únicos datos verificados hoy son los de `HARDWARE.md` (glmark2-es2 640×480 = 396, 66 °C tras 24 s de Moonlight, descarga ~0.76 A, 981 MiB RAM, ~300–330 MB en reposo).
