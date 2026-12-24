# STACK — Counter Souls (`games/counter-souls`, bioma 1: Nueva Tarsia)

- **Stack**: S1 — LÖVE 11.5 (roguelike de acción 2D Dead Cells-like, pixel-art, HUD/menús simples, alcance acotado). Motivo: decisión del 2026-12-23 en `docs/guides/roguelike-s1-handoff.md`; S2 descartado para acción en tiempo real; S3 solo si el slice no cabe en S1 tras recortar y con medición en gate. Web no es requisito de este título.
- **Runtime/versión**: `love_11.5` (LÖVE 11.5, LuaJIT; runtime compartido de PortMaster; SDL2/GLES del sistema).
- **Presupuesto objetivo**: 60 fps con vsync + cap explícito inicio-a-inicio (1/60 s), lienzo 320×240 ×2 (640×480), ≤~150 entidades activas y ≤~300 partículas/proyectiles con pooling, CPU ≤0.4–0.5 núcleos, RSS ≤200 MB (objetivo ≤160), arranque ≤5 s, VRAM/atlas ≤64 MB, SoC máx ≤82 °C en soak de 60 min en descarga, corriente ≤1.2 A.
- **Slice (MVP)**: 9 nodos, 18 piezas hechas a mano con puertas de 2 tiles (32×32 px), ensamblador determinista con backtracking, aldeano/mastín/fantasma, hombre lobo con garra/rodada/parry/aullido/amuleto, fragmentos de alma con pérdida del 50 % al morir, dos Forjas de Alma, guardado `clave=valor` atómico, probe/autoplay. Tests puros en `tests/run.lua` (4706 comprobaciones).
- **Arte del protagonista (2026-12-24)**: hoja propia `assets/werewolf.png` (384×160, 34 frames, 10 animaciones, celdas 48×32, pivote 24,32, paleta de 16 colores) generada desde el concept con `tools/art/` y proyecto `art/werewolf/werewolf.aseprite` (LibreSprite v1.3 instalado en `D:\tools\LibreSprite`). Hitbox del jugador 12×18; ataque 0,16 s. Enemigos, tiles y fondos siguen siendo geométricos/placeholder.
- **Validación PC (2026-12-24, LOVE 11.5 Windows `lovec.exe`, GT 730, save limpio `identity=countersouls`)**:
  - Probe/autoplay 55 s (`--probe --probe-secs 55 --autoplay --seed 7`): 59 fps con cap explícito, `runs=3`, `muertes=0`, `victorias=2`, mejor tiempo 25.12 s, `probe.txt`/`probe.png` OK; `save.txt` persiste `frag_banco=10`, `upg_vida=1`, victorias.
  - Nota: el autoplay elige la rama del espectro (puerta de suelo); la rama del tesoro (puertas altas y retorno) está cubierta por tests puros, no por autoplay.
- **Validación R36S**: pendiente (copiar puerto, runtime `love_11.5`, mando `r36s_Gamepad`, fps, guardado, audio si aplica).
- **Soak propio (60 min)**: pendiente; requiere confirmación del usuario de que el cargador está desconectado y `status=Discharging` con corriente negativa.
- **Cambios de stack**: ninguno. Referencia de presupuesto S1: estrés 200 entidades + 500 partículas, soak 60 min en descarga, SoC máx 77.3 °C (`docs/scorecards/f3-calibration.md`).
- **Pendientes que afectan al juego**: sprites de enemigos/entorno/fondos y audio real, prueba física jugable con mando real, balance de dificultad/ritmo, lore entre runs, mejora futura para reducir el 50 % de pérdida de fragmentos.
- **Web**: no requerida para este título.
