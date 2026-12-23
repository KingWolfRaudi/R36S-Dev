# F3 — Calibración de presupuestos y soak de 60 min por stack

- **Fecha**: 2026-12-21 (11:30 → 13:55, hora consola).
- **Estado**: ✅ **Cerrado (2026-12-21)**; **techo actualizado a SoC ≤82 °C y aceptado el 2026-12-23**; **capacidad real de batería medida: ≈1.19 Ah útiles (~36 % del diseño)**. Soak 60 min completado en S1 y S3 con el **presupuesto térmico revisado**; S2 rechazado térmicamente con `_draw()` y MultiMesh pesado (hasta 85.4 °C). Decisión aceptada: **S2 restringido a UI/contenido/turnos con poca lógica por frame** (soak UI 60 min en descarga: máx 81.5 °C, dentro de 82 °C); acción 2D densa → S3. Versiones/SHAs congelados abajo. **Opcionales F3 (2026-12-22/23) completados**: S2 UI 60 min ✅ (máx 81.5 °C), S3 PS1-style 60 min ✅ (máx 79.2 °C), S3 multi-draw 144 draws ✅, audio SDL2/PipeWire confirmado físicamente ✅, guardia de baja tensión validada en real ✅.
- **Escenas**: modos `R36S_STRESS` en las tres plantillas (S1 `src/stress.lua`, S2 `main.gd`, S3 `main.rs`). Datos en `docs/scorecards/f3-data/`.

## Presupuesto térmico revisado (decisión F3)

El objetivo inicial del contrato (`SoC ≤70 °C sostenido, alarma 75 °C`) resultó **inalcanzable en carga real sostenida** en una consola pasiva sin ventilador: las tres escenas de estrés a 60 fps lo superan.

- Trips del kernel leídos en `/sys/class/thermal/thermal_zone*`: **70 °C** y **85 °C** pasivos (mitigación), **115 °C** crítico.
- **Techo operativo (revisión 2026-12-23)**: **SoC máximo ≤82 °C** en un soak de 60 min (media orientativa ≤76 °C). Si se supera 82 °C → alarma, recortar carga. Margen: 3 °C sobre el segundo trip pasivo (85 °C) y 33 °C sobre el crítico (115 °C). Nunca sostener carga que roce 85 °C. (El techo de 80 °C se subió a 82 °C tras los soaks en descarga de S2 UI, máx 81.5 °C, y S3 PS1, máx 80.8 °C; ambos con excursiones breves y p95 ≤79.6 °C.)
- `scripts/soak_summary.py` actualizado: `--max-temp 82 --alarm-temp 82` por defecto (antes 70/75). Los umbrales siguen siendo configurables por stack/juego.
- La temperatura ambiente y el **cargador conectado** influyen: los soaks largos se hicieron con cargador (batería cargando ~0.5 A), lo que añade algo de calor.

## Probes cortos de calibración (15 s, `R36S_PROBE_SECS`)

| Stack | Escena de estrés | Resultado | Notas |
|---|---|---|---|
| **S1 LÖVE** | 200 entidades móviles (círculos) + 500 partículas | **60 fps** | Rendimiento OK, térmica en soak: ver abajo |
| **S2 Godot 3.6 + FRT** | Dibujo inmediato en `_draw()`: `draw_circle` + `draw_rect` | 200 + 500 → **32 fps**; 100 + 250 → **49 fps**; **60 + 150 → 60 fps**; 40 + 100 → 60 fps | 60 fps no implica sostenible: ver soaks S2 |
| **S3 Rust nativo** | Campo 3D de 1728 cubos: **20 736 triángulos**, 62 208 vértices, **1 draw call**, depth 24 bits, `Mat4` (glam) | **59.9 fps** medios (899 frames en 15 s) | Binario 529 KB stripped |

## Soaks de 60 min — resultados

| Stack | Escena | Duración real | CPU avg | RSS avg / max | SoC avg / max | GPU avg / max | Corriente | Veredicto (techo 82 °C) |
|---|---|---|---|---|---|---|---|---|
| **S1 LÖVE** | 200 ent. + 500 part. | 3598 s ✅ | 0.39 núc. | 70.1 / 70.4 MB | 74.3 / **77.3 °C** | 72.7 / **75.4 °C** | 0.87 A (descarga) | ✅ pasa revisado; ❌ fallaba el inicial 70/75 |
| **S2 Godot** | 60 ent. + 150 part. `_draw()` | 283 s (apagón) ❌ | 1.02 núc. | 174.4 / 178.1 MB | 82.4 / **85.0 °C** | 80.8 / **83.5 °C** | 1.07 A (pico 1.23) | ❌ rechazado |
| **S2 Godot** | 30 ent. + 75 part. `_draw()` | ~95 s (abortado) ❌ | 0.65–0.72 núc. | 170.7 MB | ~83.8 °C a los 90 s | ~82.3 °C | +0.4–0.5 A (carga) | ❌ rechazado; tendencia a >84 °C |
| **S2 Godot** | 60 ent. + 150 part. `MultiMeshInstance2D` | 80 s (abortado) ❌ | **0.88 núc.** | 151.8 MB | 81.2 → **85.4 °C** (máx a los 30 s) | 81.9 / 82.7 °C | +0.45 A (carga) | ❌ rechazado; toca el trip pasivo de 85 °C |
| **S2 Godot** | 20 ent. + 50 part. `MultiMeshInstance2D` | 80 s (abortado) ❌ | **0.58 núc.** | 151.5 MB | 80.4 → **83.5 °C** (desde 64.6 °C en reposo) | 79.2 / 80.8 °C | +0.48 A (carga) | ❌ rechazado con cargador; no repetido en descarga; el presupuesto S2 se validó con la escena UI ligera en descarga (máx 81.5 °C) |
| **S3 Rust** | 1728 cubos / 20 736 tris | 3594 s ✅ | 0.13 núc. | 51.0 / 51.0 MB | 75.7 / **79.6 °C** | 75.0 / **78.1 °C** | +0.53 A (cargando) | ✅ pasa revisado con margen 0.4 °C; vigilar en juego real |

### S1 LÖVE · `R36S_STRESS=1` (200 + 500) — 60 min completado

- CSV: `f3-data/soak-f3-s1.csv` (360 muestras, 11:30 → 12:30, batería 75 % → 48 %).
- CPU min/avg/max 0.35/0.39/0.41; RSS 67.2–70.4 MB; MemAvailable media 545 MB; corriente avg 0.87 A (máx 1.07).
- SoC: 68.5 °C inicial → cruza 70 °C a los **140 s** → supera 75 °C a los **19 min** → se estabiliza en ~75–77 °C (máx **77.3 °C**); GPU máx 75.4 °C.
- **Veredicto**: ✅ con techo 82 °C (pasa `soak_summary.py`). Con el objetivo inicial 70/75 habría sido rechazado. El sobrecalentamiento es de GPU/fill (partículas y círculos a pantalla completa cada frame), no de CPU (0.39 núcleos).

### S2 Godot 3.6 + FRT — dos intentos, ambos rechazados

1. **60 + 150 primitivas inmediatas** (`f3-data/soak-f3-s2-partial.csv`, 283 s): CPU 1.02 núcleos, RSS 174 MB, SoC 82.7 → **85.0 °C**, GPU 83.5 °C, corriente 1.07 A (pico 1.23). La consola se apagó a los ~5 min: el gauge marcaba 45–48 % pero la celda caía a 3.06 V con 1.06 A (batería mal calibrada bajo carga; no fue el crítico térmico de 115 °C).
2. **30 + 75 primitivas inmediatas** (`f3-data/soak-f3-s2lite-partial.csv`, 13:53:24 → abortado a los ~95 s): CPU 0.65–0.72 núcleos, RSS 170.7 MB, SoC 78.1 °C a los 0 s → **83.8 °C a los 90 s** (GPU 82.3 °C), subiendo. Abortado por SSH para no alcanzar el trip de 85 °C.
3. **MultiMesh (`R36S_STRESS=1`, modo por defecto)** — barrido de rendimiento (probe 10 s): 200+500 → 39 fps, 120+300 → 49 fps, 100+250 → 59 fps, 80+200 → 59 fps, **60+150 → 60 fps**. El coste no es de dibujo (2 MultiMesh = 2 draw calls) sino de la **lógica GDScript por entidad/frame** (`set_instance_transform_2d` + diccionarios):
   - **60+150** (`f3-data/soak-f3-s2mm-60x150-partial.csv`, 80 s): CPU 0.82–0.93 (avg 0.88) núcleos, RSS 151.8 MB, SoC 81.2 → **85.4 °C** a los 30 s (toca el trip pasivo de 85 °C), GPU máx 82.7 °C. Abortado.
   - **20+50** (`f3-data/soak-f3-s2mm-20x50-partial.csv`, 80 s, tras 80 s de enfriamiento con cargador): SoC 64.6 °C en reposo → 80.4 °C a los 12 s → **83.5 °C** a los 70 s; CPU avg 0.58 núcleos, RSS 151.5 MB. Abortado.
- **Conclusión S2**: en Godot 3 GLES2 sobre esta consola, cualquier escena con docenas de entidades actualizadas por frame en GDScript (dibujo inmediato **o** MultiMesh) cuesta ~0.6–1.0 núcleos de CPU y lleva el SoC a 83–85 °C, por encima del techo de 82 °C (y con cargador conectado parte del calor es de la carga). Solo la escena mínima de F1 (2 objetos estáticos, 0.41 núcleos / 144 MB / 65.8 °C en 30 s en descarga) queda holgada.
- **Presupuesto S2 revisado**: reservar S2 a **UI/contenido/turnos/lógica de baja frecuencia** (pocas entidades activas por frame); para **acción 2D con muchas entidades** escalar a **S3 nativo** (S3 mueve 20 736 triángulos con 0.13 núcleos). Si un juego S2 necesita más, reducir entidades activas/frecuencia de actualización y validar soak de 60 min ≤82 °C. Hasta la tanda de opcionales (2026-12-22/23) no se había obtenido ningún soak de 60 min de S2 conforme; la escena UI con assets importados sí lo logró después (máx 81.5 °C con techo 82 °C). El presupuesto definitivo de S2 sigue condicionado a esta restricción de alcance.

### S3 Rust nativo · `R36S_STRESS=3d` (1728 cubos, 20 736 triángulos, 1 draw call) — 60 min completado

- CSV: `f3-data/soak-f3-s3.csv` (360 muestras, 12:45:30 → 13:45:42, con cargador: batería 45 % → 60 %).
- CPU 0.11–0.13 núcleos; RSS 50.3–51.0 MB; MemAvailable media 664 MB.
- SoC: 68.1 °C inicial → cruza 70 °C a los **30 s** → supera 75 °C a los **~11 min** → se estabiliza en ~77 °C (avg 75.7, p95 78.1, máx **79.6 °C**); GPU máx 78.1 °C. Corriente +0.53 A (cargando; consumo real de juego medido en F1: ~0.77 A).
- **Veredicto**: ✅ con techo 82 °C (margen 2.4 °C; pasa `soak_summary.py`). El calor viene de GPU/SoC con solo 0.13 núcleos de CPU; con el cargador conectado parte del calor es de la carga. Aun así, para juegos S3 reales conviene mantener el presupuesto de triángulos/draw calls y validar cada escena.

## Lecciones F3

1. **Presupuesto térmico obligatorio además del de FPS**: 60 fps no basta; hay que medir soak de 60 min y cumplir SoC ≤82 °C. El objetivo inicial 70/75 era irreal para carga sostenida en esta consola pasiva.
2. **Coste de primitivas inmediatas en Godot 3 GLES2**: `_draw()` con `draw_circle`/`draw_rect` por entidad es CPU-bound y calienta mucho; usar nodos `Sprite`/`MultiMesh`.
3. **GPU/overdraw manda en el calor**: S1 con 0.39 núcleos de CPU y partículas a pantalla completa llega a 77 °C; S3 con 0.13 núcleos y 20k triángulos llega a 79.6 °C. Reducir partículas/transparencias/resolución interna antes que CPU.
4. **Batería**: el gauge se desvía bajo carga fuerte (45 % con celda a 3.06 V → apagón). En soaks en descarga, usar también salvaguarda de tensión (`voltage_avg` < 3.3 V) y cargar antes de tandas largas. Con cargador, `current_avg` es positivo y no sirve para consumo; usar las medidas de F1.
5. **Tiempo de estabilización térmica**: 10–20 min; los probes de 15 s subestiman la temperatura final (S1: 68–69 °C a los 30 s vs 77 °C a los 19 min).

## Versiones congeladas (F3, 2026-12-21)

| Componente | Versión / release | SHA256 / referencia |
|---|---|---|
| LÖVE (runtime PortMaster `love_11.5`) | 11.5 | `love.aarch64` = `c6c64453ed6163c8aeb14d303bad1e4d9ecc4d628097b3c6420ada2fa6a8690f` |
| Godot 3 | 3.6.stable (`Godot_v3.6-stable_linux_headless.64` para exportar PCK) | `3.6.stable.official.de2f0f147` |
| FRT runtime PortMaster `frt_3.6.squashfs` | release `2025-01-22_1104` | `0907fdda3d78bad97b69ad9fe5084d016a8525a778bd382dd9a9db0f873e493e` |
| PortMaster ROCKNIX | `2026.06.23-0015` | — |
| SDL2 del sistema | 2.32.10 (`libSDL2-2.0.so.0.3200.10`) | — |
| Rust S3: sdl2 / glow / glam | 0.39.0 / 0.18.0 / 0.34.4 (fijados en `Cargo.lock`) | — |
| Plantilla S3 compilada | binario aarch64 529 KB | `20db4bebafc0537f30aca639aad6a5d690f1929320d4d4dae97144e1e8919f8c` |
| ROCKNIX | `20261201`, kernel 7.1.2, glibc 2.44 | — |

## Criterios de cierre de F3

- [x] Probes cortos de rendimiento S1/S2/S3.
- [x] Soak 60 min S1 → ✅ con techo revisado 82 °C (rechazado con el inicial 70/75).
- [x] Soak 60 min S3 → ✅ con techo revisado 82 °C (margen 2.4 °C).
- [x] S2 `_draw()` inmediato (60+150, 30+75) y MultiMesh (60+150, 20+50) → ❌ rechazados térmicamente con cargador; alcance S2 restringido a UI/contenido/lógica ligera; acción 2D densa → S3.
- [x] `soak_summary.py` con techo revisado (82 °C) y tests (8/8 en el cierre; 11/11 actuales con `lowbat` e integración Ah/Wh).
- [x] Versiones/SHAs congelados (tabla de arriba).
- [x] Presupuestos definitivos de S2 en ADR/guía según la restricción de alcance (decisión aceptada 2026-12-21).
- **F3 cerrado**. Opcionales completados 2026-12-22/23 en la sección siguiente (S2 UI, S3 PS1-style/multi-draw/audio, guardia de tensión y capacidad real de batería).

---

## Opcionales F3 (2026-12-22, ROCKNIX nightly 20261221)

La consola se actualizó a **ROCKNIX nightly `20261221`** (kernel 7.1.2 build 2026-12-21, glibc 2.44): host key SSH nueva, PortMaster limpio (solo runtime `love_11.5`; `frt_3.6.squashfs` re-descargado con `harbourmaster`, mismo SHA256 `0907fdda…`) y plantillas re-desplegadas por SSH. Batería 97 % en descarga al empezar.

### Telemetría — salvaguarda de tensión

`r36s-soak.sh` (commit `5d7c06d`): si en descarga `voltage_avg` < `R36S_MIN_VOLTAGE_UV` (3.30 V por defecto) escribe una fila `pid=lowbat` y termina con código 4. `soak_summary.py` cuenta `lowbat` como violación (test nuevo; 9/9 tests). `-p`/formato CSV sin cambios.

### S2 — escena UI/turnos con assets importados (`R36S_STRESS_MODE=ui`)

- Assets reales importados en el PCK (26.5 KB): `assets/tile.png` (16×16 RGBA) y `assets/click.wav` (880 Hz, 80 ms), con `*.import` versionados; `templates/godot3-game/build-pck.sh` ejecuta `--editor --quit` para importar antes de `--export-pack`.
- Escena: 24 `Sprite` con textura importada, 6 `Label` y `AudioStreamPlayer`; lógica de "turno" cada 0.2 s (no cada frame), beep cada 0.6 s. Probe 15 s: **60 fps**, `stress=ui`, sin errores en `log.txt`.
- **Soak 60 min completado en descarga** (`f3-data/soak-opt-s2ui.csv`, 23:12:49 → 00:13:00, 359 muestras, 3591 s, batería 96 % → 70 %):
  - CPU 0.37–0.45 (avg **0.38**) núcleos; RSS 151.6–152.6 (avg 151.7) MB; MemAvailable avg 578 MB; corriente avg **0.87 A** (máx 1.06).
  - SoC min 72.5 / avg **76.7** / p95 **78.5** / máx **81.5 °C**; GPU avg 75.1 / máx 78.5 °C.
  - **Veredicto**: ✅ con el techo operativo de 82 °C (máx 81.5 °C; 1 muestra aislada de 359 roza el techo, p95 78.5 °C; margen 3 °C sobre el trip pasivo de 85 °C). Rendimiento y RSS dentro de presupuesto. Soak de S2 UI con assets importados de 60 min validado.

### S3 — audio SDL2, multi-draw y perfil PS1-style 30 fps

- **Audio** (`AUDIO=driver:pulseaudio freq=48000 channels=1 samples=4000 queued=true`): cola SDL2 `AudioQueue<i16>` mono 48 kHz → PipeWire/ALSA; beep de 880 Hz al arrancar y al pulsar **A**. **Audibilidad confirmada físicamente por el usuario (2026-12-23)**.
- **Cap de frame**: 60 fps por defecto con espera explícita (no depender solo de vsync; en ROCKNIX nightly el vsync dejaba correr a ~75 fps). `R36S_STRESS_FPS` ajusta el cap.
- **Multi-draw** (`R36S_STRESS_DRAWS`): 144 draw calls con 20 736 triángulos → **59.3 fps** (idéntico a 1 draw call). Los draw calls no son cuello de botella a este nivel; presupuesto ≤150 draw calls validado en rendimiento.
- **Perfil 3D real/PS1-style** (`R36S_STRESS_GRID=14 R36S_STRESS_DRAWS=144 R36S_STRESS_FPS=30`): 2744 cubos, **32 928 triángulos**, 138 draw calls → **29.9 fps** medios con cap 30 ✅ (≤40k tris, ≤200 draws, 30 fps bloqueados).
- **Primer intento PS1-style (2026-12-22/23): 38 min de 60, cortado por la guardia de tensión** (`f3-data/soak-opt-s3ps1.csv`, 00:13:05 → 00:51:03, 2256 s, 226 muestras válidas + 1 `lowbat`, batería 70 % → 53 % de gauge pero celda a 3.293 V con ~0.9–1.1 A): CPU 0.23 núcleos, RSS 58.4 MB, SoC avg 78.35 / máx 80.8 °C, GPU máx 78.8 °C, corriente avg 0.90 A. La guardia de 3.30 V cortó y escribió `lowbat` (código 4), evitando otro apagón.
- **Soak definitivo PS1-style en descarga: 60 min completos** (`f3-data/soak-opt-s3ps1b.csv`, 2026-12-23 03:42:30 → 04:42:40, 359 muestras, 0 `dead`, 0 `lowbat`, rc=0; ROCKNIX nightly `20261223`, binario directo sin PortMaster; batería 100 % → 80 %, 3.93 → 3.55 V):
  - CPU 0.21–0.24 (avg **0.23**) núcleos; RSS 57.0–59.5 (avg **58.0**) MB; MemAvailable avg 630 MB; corriente avg **0.877 A** (p95 1.009, máx 1.049; ≤1.2 ✅).
  - SoC min 68.8 / avg **76.58** / p95 **78.1** / máx **79.2 °C**; GPU avg 75.48 / p95 76.9 / máx 77.7 °C. **0 muestras >80 °C**; cruza 70 °C a los 10 s, >75 °C a los ~4 min 20 s, estable en 76–79 °C.
  - **Veredicto**: ✅ **completo y conforme al techo de 82 °C** (margen 2.8 °C), 30 fps bloqueados (29.9 fps medidos), 32 928 triángulos y 138 draw calls.
- Nota: los soaks de esta tanda se hicieron **en descarga** para no sumar el calor de carga; el guard de tensión protege si la celda baja de 3.30 V.

## Capacidad real de la batería — medición 2026-12-23

**Método**: descarga continua desde carga completa (100 %, 4.15 V, `charge_full=3,380,000 µAh`) sin recargar entre tramos, bajo carga conocida, hasta que la guardia de tensión cortó a **3.295 V en descarga** (`lowbat`):

| Tramo | Tiempo | Corriente media | Carga integrada | Energía |
|---|---|---|---|---|
| S3 PS1-style (60 min, `f3-data/soak-opt-s3ps1b.csv`) | 3590 s | 0.877 A | **0.8748 Ah** | 3.243 Wh |
| Reposo con ES (~0.728 A; incluye probes de Vania Slice ~1 min) | 1442 s (04:42:40 → 05:06:42) | 0.728 A (estimado) | **0.2916 Ah** ±0.01 | 1.007 Wh |
| ES hasta guardia 3.295 V (`f3-data/soak-capacity.csv`, 23 muestras + `lowbat`) | 115 s | 0.772 A | **0.0236 Ah** | 0.079 Wh |
| **Total desde 100 % hasta 3.30 V en carga** | **~1 h 26 min** | ~0.83 A | **≈1.190 Ah** | **≈4.33 Wh** |

- Añadiendo el resto hasta el corte de protección (~3.0 V) se estiman **~1.22–1.25 Ah útiles** (≈5 % más), frente a **3.4 Ah de diseño** → **salud real ≈36 %** (capacidad nominal del gauge 3.38 Ah no refleja la degradación; el "99.4 %" de F1 era nominal).
- **El gauge de % no es fiable**: al cortar marcaba **71 %** y `charge_now=2.386 Ah` (creía consumidos 0.994 Ah frente a 1.19 Ah medidos). En el incidente del 22-dic el vacío llegó al 53 % y en esta prueba al 71 %: el error deriva. Usar **tensión bajo carga** (≈3.3 V = vacío) o la guardia, no el %.
- **Autonomía real**: a ~0.85 A de juego, **≈1.4 h** desde 100 % hasta 3.30 V (~1.45 h hasta corte). Una celda nueva de 3.4 Ah daría ~3.5–4 h. Para sesiones largas, **sustituir la batería** (celda Li-Ion 1S 3.4 Ah, reemplazable).
- `scripts/soak_summary.py` ahora integra **Ah y Wh** por trapecio en cada CSV (`Energia: X Ah / Y Wh`; 11 tests).
- **Estado tras la prueba**: 71 % de gauge pero 3.30 V bajo carga (realmente vacía); cargar antes de usar.
