# F3 — Calibración de presupuestos y soak de 60 min por stack

- **Fecha de inicio**: 2026-12-21 (11:30 UTC en la consola).
- **Estado**: ⏳ **En curso**. Probes cortos de calibración completados; cadena de soak de 60 min por stack lanzada en la consola y ejecutándose en segundo plano.
- **Escenas**: modos `R36S_STRESS` incluidos en las tres plantillas (S1 `src/stress.lua`, S2 `main.gd`, S3 `main.rs`).

## Probes cortos de calibración (15 s, `R36S_PROBE_SECS`)

| Stack | Escena de estrés | Resultado | Notas |
|---|---|---|---|
| **S1 LÖVE** | 200 entidades móviles (círculos) + 500 partículas | **60 fps** | Dentro del presupuesto inicial de S1 (`~200 entidades / ~500 partículas`) |
| **S2 Godot 3.6 + FRT** | Dibujo inmediato en `_draw()`: `draw_circle` + `draw_rect` | 200 + 500 → **32 fps**; 100 + 250 → **49 fps**; **60 + 150 → 60 fps**; 40 + 100 → 60 fps | Calibración: el dibujo inmediato de primitivas es caro en GLES2/GDScript. Límite medido ~60 círculos + 150 partículas; para más carga usar `Sprite`/`AnimatedSprite`/`MultiMeshInstance2D`, no `_draw()` por entidad |
| **S3 Rust nativo** | Campo 3D de 1728 cubos: **20 736 triángulos**, 62 208 vértices, **1 draw call**, depth test 24 bits, `Mat4` (glam) | **59.9 fps** medios (899 frames en 15 s) | Dentro del presupuesto 3D low-poly (≤25k triángulos). Binario 529 KB stripped. Pendiente medir con más draw calls (la escena usa 1) |

## Soak de 60 min por stack (en ejecución)

Orquestador en la consola: `/storage/f3-soak.sh` (log `/storage/f3-orchestrator.log`). Lanza en cadena S1 → S2 → S3, 3600 s por stack, muestreo cada 10 s (`r36s-soak.sh`) y **parada de seguridad si la batería baja del 15 % en descarga**.

| Stack | Proceso | Escena | CSV en consola | Estado |
|---|---|---|---|---|
| S1 | `love.aarch64` | `R36S_STRESS=1` (200+500) | `/storage/soak-f3-s1.csv` | ▶️ iniciado 11:30 |
| S2 | `frt_3.6` | `R36S_STRESS=1` con 60 entidades + 150 partículas | `/storage/soak-f3-s2.csv` | ⏸️ en cola |
| S3 | `r36s-native-tem` | `R36S_STRESS=3d` (20 736 triángulos) | `/storage/soak-f3-s3.csv` | ⏸️ en cola |

Primeras muestras de S1 (11:30): CPU ~0.37–0.41 núcleos, RSS ~72 MB, SoC **68.1–69.6 °C**, GPU 66.2–67.3 °C, corriente **~0.83–0.84 A**, 74 % batería. La temperatura queda cerca del objetivo de 70 °C: revisar si el soak sostenido lo supera (alarma 75 °C).

**Nota de batería**: a 75 % y ~0.84 A, tres soaks de 60 min consumen ~2.5 Ah (≈75 % de 3.38 Ah), demasiado justo para la cadena completa. Conviene conectar el cargador USB-C (puerto de carga) durante la cadena; si se agota la batería el orquestador se detiene antes del siguiente stack. Si se mide con cargador, `current_avg` será positivo (carga) y no sirve como consumo; la temperatura y CPU/RSS siguen siendo válidas.

## Criterios de cierre de F3

- [ ] Soak de 60 min por stack sin violaciones (SoC ≤70 °C objetivo / alarma 75 °C, RSS ≤256 MB, CPU ≤2.5 núcleos).
- [ ] Resúmenes con `scripts/soak_summary.py` adjuntos en `docs/scorecards/f3-data/`.
- [ ] Presupuestos definitivos congelados en ADR y guía (sustituir los provisionales).
- [ ] Versiones/SHAs congelados (LÖVE 11.5, frt_3.6, SDL2 2.32.10, crate sdl2 0.39/glow 0.18/glam 0.34).
