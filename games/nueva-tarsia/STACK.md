# STACK — Nueva Tarsia (`games/nueva-tarsia`)

- **Stack**: S1 — LÖVE 11.5 (roguelike de acción 2D Dead Cells-like, pixel-art, HUD/menús simples, alcance acotado). Motivo: decisión del 2026-12-23 en `docs/guides/roguelike-s1-handoff.md`; S2 descartado para acción en tiempo real; S3 solo si el slice no cabe en S1 tras recortar y con medición en gate. Web no es requisito de este título.
- **Runtime/versión**: `love_11.5` (LÖVE 11.5, LuaJIT; runtime compartido de PortMaster; SDL2/GLES del sistema).
- **Presupuesto objetivo**: 60 fps con vsync + cap explícito inicio-a-inicio (1/60 s), lienzo 320×240 ×2 (640×480), ≤~150 entidades activas y ≤~300 partículas/proyectiles con pooling, CPU ≤0.4–0.5 núcleos, RSS ≤200 MB (objetivo ≤160), arranque ≤5 s, VRAM/atlas ≤64 MB, SoC máx ≤82 °C en soak de 60 min en descarga, corriente ≤1.2 A.
- **Slice (MVP)**: 9 nodos, 18 piezas hechas a mano, ensamblador determinista con backtracking, aldeano/mastín/fantasma, hombre lobo con garra/rodada/parry/aullido/amuleto, fragmentos de alma con pérdida del 50 % al morir, dos Forjas de Alma, guardado `clave=valor` atómico, probe/autoplay. Tests puros en `tests/run.lua`.
- **Validación PC (2026-12-23, LOVE 11.5 Windows `lovec.exe`, GT 730)**:
  - Probe/autoplay 110 s (`--probe --probe-secs 110 --autoplay --seed 7`, save con mejoras previas): 60 fps, `runs=10`, `muertes=0`, `victorias=3`, mejor tiempo 26.43 s, `hp=14/14`; `probe.txt`/`probe.png` OK.
  - Probe/autoplay 75 s desde **save limpio** (`--probe --probe-secs 75 --autoplay --seed 7`): 59 fps, `runs=3`, `muertes=0`, `victorias=2`, mejor tiempo 27.34 s, 0 muertes sin mejoras iniciales; tras 75 s `upg_vida=1`, `victorias=2`, `runs=3` persistidos en `conf/save.txt`.
  - Nota: `runs`/`victorias` se acumulan en el save entre lanzamientos; el bot elige la rama del espectro (puerta de suelo). El ramal del tesoro (puertas altas) y las puertas de retorno del callejón están cubiertos por tests puros de piezas/ensamblado, no por autoplay.
- **Validación R36S**: pendiente (copiar puerto, runtime `love_11.5`, mando `r36s_Gamepad`, fps, guardado, audio si aplica).
- **Soak propio (60 min)**: pendiente; requiere confirmación del usuario de que el cargador está desconectado y `status=Discharging` con corriente negativa.
- **Cambios de stack**: ninguno. Referencia de presupuesto S1: estrés 200 entidades + 500 partículas, soak 60 min en descarga, SoC máx 77.3 °C (`docs/scorecards/f3-calibration.md`).
- **Pendientes que afectan al juego**: assets reales de pixel-art y audio (placeholder geométrico y SFX sintetizados), prueba física jugable con mando real, balance de dificultad/ritmo, lore entre runs, mejora futura para reducir el 50 % de pérdida de fragmentos.
- **Web**: no requerida para este título.
