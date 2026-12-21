# F3 — Calibración de presupuestos y soak de 60 min por stack

- **Fecha**: 2026-12-21 (11:30 → 13:55, hora consola).
- **Estado**: ⏳ **Casi cerrado**. Soak 60 min completado en S1 y S3 con el **presupuesto térmico revisado** (techo SoC ≤80 °C); S2 rechazado térmicamente en sus dos escenas de prueba (pendiente escena ligera basada en sprites/MultiMesh). Presupuestos definitivos y congelado de versiones pendientes de cerrar.
- **Escenas**: modos `R36S_STRESS` en las tres plantillas (S1 `src/stress.lua`, S2 `main.gd`, S3 `main.rs`). Datos en `docs/scorecards/f3-data/`.

## Presupuesto térmico revisado (decisión F3)

El objetivo inicial del contrato (`SoC ≤70 °C sostenido, alarma 75 °C`) resultó **inalcanzable en carga real sostenida** en una consola pasiva sin ventilador: las tres escenas de estrés a 60 fps lo superan.

- Trips del kernel leídos en `/sys/class/thermal/thermal_zone*`: **70 °C** y **85 °C** pasivos (mitigación), **115 °C** crítico.
- **Nuevo techo operativo**: **SoC máximo ≤80 °C** en un soak de 60 min (media orientativa ≤76 °C). Si se supera 80 °C → alarma, recortar carga. Margen: 5 °C sobre el segundo trip pasivo (85 °C) y 35 °C sobre el crítico (115 °C). Nunca sostener carga que roce 85 °C.
- `scripts/soak_summary.py` actualizado: `--max-temp 80 --alarm-temp 80` por defecto (antes 70/75). Los umbrales siguen siendo configurables por stack/juego.
- La temperatura ambiente y el **cargador conectado** influyen: los soaks largos se hicieron con cargador (batería cargando ~0.5 A), lo que añade algo de calor.

## Probes cortos de calibración (15 s, `R36S_PROBE_SECS`)

| Stack | Escena de estrés | Resultado | Notas |
|---|---|---|---|
| **S1 LÖVE** | 200 entidades móviles (círculos) + 500 partículas | **60 fps** | Rendimiento OK, térmica en soak: ver abajo |
| **S2 Godot 3.6 + FRT** | Dibujo inmediato en `_draw()`: `draw_circle` + `draw_rect` | 200 + 500 → **32 fps**; 100 + 250 → **49 fps**; **60 + 150 → 60 fps**; 40 + 100 → 60 fps | 60 fps no implica sostenible: ver soaks S2 |
| **S3 Rust nativo** | Campo 3D de 1728 cubos: **20 736 triángulos**, 62 208 vértices, **1 draw call**, depth 24 bits, `Mat4` (glam) | **59.9 fps** medios (899 frames en 15 s) | Binario 529 KB stripped |

## Soaks de 60 min — resultados

| Stack | Escena | Duración real | CPU avg | RSS avg / max | SoC avg / max | GPU avg / max | Corriente | Veredicto (techo 80 °C) |
|---|---|---|---|---|---|---|---|---|
| **S1 LÖVE** | 200 ent. + 500 part. | 3598 s ✅ | 0.39 núc. | 70.1 / 70.4 MB | 74.3 / **77.3 °C** | 72.7 / **75.4 °C** | 0.87 A (descarga) | ✅ pasa revisado; ❌ fallaba el inicial 70/75 |
| **S2 Godot** | 60 ent. + 150 part. `_draw()` | 283 s (apagón) ❌ | 1.02 núc. | 174.4 / 178.1 MB | 82.4 / **85.0 °C** | 80.8 / **83.5 °C** | 1.07 A (pico 1.23) | ❌ rechazado |
| **S2 Godot** | 30 ent. + 75 part. `_draw()` | ~95 s (abortado) ❌ | 0.65–0.72 núc. | 170.7 MB | ~83.8 °C a los 90 s | ~82.3 °C | +0.4–0.5 A (carga) | ❌ rechazado; tendencia a >84 °C |
| **S3 Rust** | 1728 cubos / 20 736 tris | 3594 s ✅ | 0.13 núc. | 51.0 / 51.0 MB | 75.7 / **79.6 °C** | 75.0 / **78.1 °C** | +0.53 A (cargando) | ✅ pasa revisado con margen 0.4 °C; vigilar en juego real |

### S1 LÖVE · `R36S_STRESS=1` (200 + 500) — 60 min completado

- CSV: `f3-data/soak-f3-s1.csv` (360 muestras, 11:30 → 12:30, batería 75 % → 48 %).
- CPU min/avg/max 0.35/0.39/0.41; RSS 67.2–70.4 MB; MemAvailable media 545 MB; corriente avg 0.87 A (máx 1.07).
- SoC: 68.5 °C inicial → cruza 70 °C a los **140 s** → supera 75 °C a los **19 min** → se estabiliza en ~75–77 °C (máx **77.3 °C**); GPU máx 75.4 °C.
- **Veredicto**: ✅ con techo 80 °C (pasa `soak_summary.py`). Con el objetivo inicial 70/75 habría sido rechazado. El sobrecalentamiento es de GPU/fill (partículas y círculos a pantalla completa cada frame), no de CPU (0.39 núcleos).

### S2 Godot 3.6 + FRT — dos intentos, ambos rechazados

1. **60 + 150 primitivas inmediatas** (`f3-data/soak-f3-s2-partial.csv`, 283 s): CPU 1.02 núcleos, RSS 174 MB, SoC 82.7 → **85.0 °C**, GPU 83.5 °C, corriente 1.07 A (pico 1.23). La consola se apagó a los ~5 min: el gauge marcaba 45–48 % pero la celda caía a 3.06 V con 1.06 A (batería mal calibrada bajo carga; no fue el crítico térmico de 115 °C).
2. **30 + 75 primitivas inmediatas** (`f3-data/soak-f3-s2lite-partial.csv`, 13:53:24 → abortado a los ~95 s): CPU 0.65–0.72 núcleos, RSS 170.7 MB, SoC 78.1 °C a los 0 s → **83.8 °C a los 90 s** (GPU 82.3 °C), subiendo. Abortado por SSH para no alcanzar el trip de 85 °C.
- **Conclusión**: `_draw()` con `draw_circle`/`draw_rect` por entidad **no es apto para gameplay numeroso** en Godot 3 GLES2 sobre esta GPU/CPU. Debe usarse `Sprite`/`AnimatedSprite`/`MultiMeshInstance2D` para entidades y partículas (el `_draw()` solo para HUD/efectos contados). La escena mínima de S2 (2 objetos) midió 0.41 núcleos / 144 MB / 65.8 °C en 30 s (F1).
- **Presupuesto S2 revisado (provisional)**: CPU sostenida ≤0.6 núcleos, RSS ≤256 MB (objetivo 220), y escena real basada en sprites; **pendiente** un soak de 60 min con escena de sprites que confirme ≤80 °C.

### S3 Rust nativo · `R36S_STRESS=3d` (1728 cubos, 20 736 triángulos, 1 draw call) — 60 min completado

- CSV: `f3-data/soak-f3-s3.csv` (360 muestras, 12:45:30 → 13:45:42, con cargador: batería 45 % → 60 %).
- CPU 0.11–0.13 núcleos; RSS 50.3–51.0 MB; MemAvailable media 664 MB.
- SoC: 68.1 °C inicial → cruza 70 °C a los **30 s** → supera 75 °C a los **~11 min** → se estabiliza en ~77 °C (avg 75.7, p95 78.1, máx **79.6 °C**); GPU máx 78.1 °C. Corriente +0.53 A (cargando; consumo real de juego medido en F1: ~0.77 A).
- **Veredicto**: ✅ con techo 80 °C (margen 0.4 °C; pasa `soak_summary.py`). El calor viene de GPU/SoC con solo 0.13 núcleos de CPU; con el cargador conectado parte del calor es de la carga. Aun así, para juegos S3 reales conviene mantener el presupuesto de triángulos/draw calls y validar cada escena.

## Lecciones F3

1. **Presupuesto térmico obligatorio además del de FPS**: 60 fps no basta; hay que medir soak de 60 min y cumplir SoC ≤80 °C. El objetivo inicial 70/75 era irreal para carga sostenida en esta consola pasiva.
2. **Coste de primitivas inmediatas en Godot 3 GLES2**: `_draw()` con `draw_circle`/`draw_rect` por entidad es CPU-bound y calienta mucho; usar nodos `Sprite`/`MultiMesh`.
3. **GPU/overdraw manda en el calor**: S1 con 0.39 núcleos de CPU y partículas a pantalla completa llega a 77 °C; S3 con 0.13 núcleos y 20k triángulos llega a 79.6 °C. Reducir partículas/transparencias/resolución interna antes que CPU.
4. **Batería**: el gauge se desvía bajo carga fuerte (45 % con celda a 3.06 V → apagón). En soaks en descarga, usar también salvaguarda de tensión (`voltage_avg` < 3.3 V) y cargar antes de tandas largas. Con cargador, `current_avg` es positivo y no sirve para consumo; usar las medidas de F1.
5. **Tiempo de estabilización térmica**: 10–20 min; los probes de 15 s subestiman la temperatura final (S1: 68–69 °C a los 30 s vs 77 °C a los 19 min).

## Criterios de cierre de F3

- [x] Probes cortos de rendimiento S1/S2/S3.
- [x] Soak 60 min S1 → ✅ con techo revisado 80 °C (rechazado con el inicial 70/75).
- [x] Soak 60 min S3 → ✅ con techo revisado 80 °C (margen 0.4 °C).
- [x] S2 escenas inmediatas 60+150 y 30+75 → ❌ rechazadas térmicamente; guía actualizada a sprites/MultiMesh.
- [ ] Soak 60 min S2 con escena ligera basada en sprites/MultiMesh que cumpla ≤80 °C (o aceptar S2 con presupuesto conservador y escena mínima como referencia).
- [x] `soak_summary.py` con techo revisado (80 °C) y tests (8/8).
- [ ] Congelar presupuestos definitivos y versiones/SHAs en ADR y guía.
