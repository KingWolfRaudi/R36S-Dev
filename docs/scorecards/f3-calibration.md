# F3 — Calibración de presupuestos y soak de 60 min por stack

- **Fecha**: 2026-12-21. Inicio de soaks 11:30 (hora consola).
- **Estado**: ⏳ **En curso**. S1 completado (no cumple objetivo térmico), S2 interrumpido por apagado de la consola (escena demasiado caliente), S3 en ejecución con cargador conectado.
- **Escenas**: modos `R36S_STRESS` incluidos en las tres plantillas (S1 `src/stress.lua`, S2 `main.gd`, S3 `main.rs`). Datos en `docs/scorecards/f3-data/`.

## Probes cortos de calibración (15 s, `R36S_PROBE_SECS`)

| Stack | Escena de estrés | Resultado | Notas |
|---|---|---|---|
| **S1 LÖVE** | 200 entidades móviles (círculos) + 500 partículas | **60 fps** | Rendimiento OK; térmica sostenida NO (ver abajo) |
| **S2 Godot 3.6 + FRT** | Dibujo inmediato en `_draw()`: `draw_circle` + `draw_rect` | 200 + 500 → **32 fps**; 100 + 250 → **49 fps**; **60 + 150 → 60 fps**; 40 + 100 → 60 fps | El dibujo inmediato de primitivas es caro en GLES2/GDScript; 60 fps no implica térmicamente sostenible (ver S2) |
| **S3 Rust nativo** | Campo 3D de 1728 cubos: **20 736 triángulos**, 62 208 vértices, **1 draw call**, depth 24 bits, `Mat4` (glam) | **59.9 fps** medios (899 frames en 15 s) | Binario 529 KB stripped; pendiente soak 60 min (en curso) |

## Soak de 60 min — resultados

### S1 LÖVE · `R36S_STRESS=1` (200 entidades + 500 partículas) — completado, ❌ térmica

`docs/scorecards/f3-data/soak-f3-s1.csv` — 360 muestras, 3598 s (11:30 → 12:30), batería 75 % → 48 %.

| Métrica | min | avg | p95 | max | Presupuesto |
|---|---|---|---|---|---|
| CPU | 0.35 | **0.39** | 0.40 | 0.41 núcleos | ≤2.0 ✅ |
| RSS | 67.2 | **70.1** | 70.1 | 70.4 MB | ≤200 MB ✅ |
| SoC | 67.3 | **74.3** | 76.5 | **77.3 °C** | ≤70 objetivo / 75 alarma ❌ |
| GPU | 65.4 | 72.7 | 74.6 | **75.4 °C** | — ❌ |
| Corriente | 0.82 | **0.87** | 0.92 | 1.07 A | ≤1.2 A ✅ |

- Cruza 70 °C a los **140 s**; supera 75 °C a los **19 min** y se queda en ~75–77 °C el resto de la hora (trips pasivos del kernel: 70 y 85 °C; crítico 115 °C).
- **Veredicto**: 200+500 da 60 fps pero **no es un presupuesto sostenible** en esta unidad pasiva. El presupuesto S1 debe bajar carga GPU/CPU sostenida (o usar escena más ligera); pendiente validar escena reducida 60 min.

### S2 Godot 3.6 + FRT · `R36S_STRESS=1` (60 entidades + 150 partículas, `_draw()` inmediato) — ❌ térmica + apagado

`docs/scorecards/f3-data/soak-f3-s2-partial.csv` — 30 muestras, 283 s (12:30:28 → 12:35:11). La consola se apagó a los ~5 min de empezar S2 (batería marcando 45–48 % y tensión cayendo a 3.06 V con 1.06 A; el gauge sobreestimaba carga restante). Arrancó de nuevo a las 12:37 y se puso a cargar.

| Métrica | min | avg | max | Presupuesto |
|---|---|---|---|---|
| CPU | 0.94 | **1.02** | 1.10 núcleos | ≤2.0 ✅ |
| RSS | 174.1 | **174.4** | 178.1 MB | ≤256 MB ✅ |
| SoC | 77.7 | **82.4** | **85.0 °C** | ≤70 / 75 ❌ |
| GPU | 77.7 | 80.8 | **83.5 °C** | — ❌ |
| Corriente | 0.96 | **1.07** | 1.23 A | ≤1.2 (pico >1.2) ⚠️ |

- **Veredicto**: la escena inicial de S2 (60+150 primitivas inmediatas) **no es viable** en sostenido: 1 núcleo de CPU + GPU al 85 °C en <5 min. `_draw()` con `draw_circle`/`draw_rect` por entidad debe reservarse a HUD/efectos pequeños; el juego real debe usar `Sprite`/`AnimatedSprite`/`MultiMeshInstance2D`. Presupuesto S2 revisado: carga sostenida objetivo ≈ escena mínima medida (0.41 núcleos, RSS 144 MB, 65.8 °C en 30 s), con techo práctico de CPU ~0.6–0.7 núcleos y térmica ≤70 °C; pendiente validar escena reducida 60 min.

### S3 Rust nativo · `R36S_STRESS=3d` (1728 cubos, 20 736 triángulos, 1 draw call) — ▶️ en ejecución

- Lanzado 12:45:30 con cargador conectado (batería 45 %, cargando ~0.5 A; `status=Not charging` pero `current_avg` positivo y tensión subiendo: es carga real). Fin previsto ~13:45:30. CSV: `/storage/soak-f3-s3.csv` (log `/storage/f3-s3.log`).
- Primeras muestras: CPU **0.12 núcleos**, RSS **51.5 MB**, SoC **68.1–68.8 °C**, GPU 68.1 °C, MemAvailable 684 MB. Con cargador, `current_avg` es positivo y no sirve para consumo de juego (medido en F1: ~0.77 A en S3 mínimo).

## Lecciones térmicas (R36S pasiva, sin ventilador)

1. **60 fps no basta como presupuesto**: hay que añadir un presupuesto térmico de carga sostenida. La consola parte de ~57–65 °C en reposo/reciente arranque; cualquier carga que añada >1 núcleo o llene la GPU con primitivas cada frame la lleva a 80–85 °C en minutos.
2. **Límites del kernel**: `soc-thermal`/`gpu-thermal` tienen trips pasivos a 70 °C y 85 °C (mitigación) y crítico a 115 °C. Nuestro objetivo operativo (≤70 °C sostenido, alarma 75 °C) es más conservador que el hardware; las escenas S1/S2 lo superan.
3. **Coste de `_draw()` inmediato en Godot 3 GLES2** y de partículas a pantalla completa en LÖVE: mucho fill-rate/overdraw en Mali-G31. Escenas mínimas (S1 0.24 núcleos / 63.3 °C; S2 0.41 núcleos / 65.8 °C; S3 0.12 núcleos / 60 °C) son el punto de partida seguro.
4. **Batería**: el gauge de capacidad se desvía bajo carga fuerte (marcaba 45 % con la celda a 3.06 V y la consola se apagó). Añadir al soak una salvaguarda por **tensión** (`voltage_avg` < 3.3 V en descarga) además de la de capacidad; y cargar antes de tandas largas.

## Criterios de cierre de F3

- [x] Probes cortos de rendimiento (S1, S2, S3).
- [x] Soak 60 min S1 → ❌ térmica; presupuesto inicial rechazado.
- [ ] Escena S1 reducida + soak 60 min que cumpla ≤70 °C.
- [ ] Soak 60 min S2 con escena reducida (o sprites) que cumpla ≤70 °C.
- [ ] Soak 60 min S3 (en curso) y veredicto.
- [ ] Resúmenes `soak_summary.py` y presupuestos definitivos congelados en ADR y guía (sustituir provisionales).
- [ ] Versiones/SHAs congelados (LÖVE 11.5, frt_3.6, SDL2 2.32.10, sdl2 0.39/glow 0.18/glam 0.34).
