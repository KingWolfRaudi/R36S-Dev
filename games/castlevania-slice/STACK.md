# STACK — Vania Slice (`games/castlevania-slice`)

- **Stack**: S1 — LÖVE 11.5 (2D pixel-art de acción moderada, HUD/menús simples, alcance acotado). Motivo: encaja en el presupuesto validado de S1 y no requiere 3D ni lógica GDScript por frame; web no es requisito de este slice.
- **Runtime/versión**: `love_11.5` (LÖVE 11.5, LuaJIT; runtime compartido de PortMaster; libs estándar SDL2/GLES).
- **Presupuesto objetivo**: 60 fps con cap explícito inicio-a-inicio (1/60 s), lienzo 320×240 ×2 (640×480), CPU ≤0.4–0.5 núcleos, RSS ≤200 MB (objetivo ≤160), arranque ≤5 s, VRAM ≤64 MB, SoC ≤82 °C en soak de 60 min en descarga, corriente ≤1.2 A.
- **Slice**: fecha 2026-12-23. Jugador (correr/saltar variable/latigazo), 2 salas enlazadas (`Entrada` → `Capilla`), 2 enemigos, pinchos, meta, pausa, save atómico, input teclado/GameController, SFX sintetizados, probe y autoplay; 28 tests Lua puros.
  - PC (LÖVE 11.5 Windows): probe+autoplay ~60 fps, meta en 10.44 s, save persistido.
  - R36S (ROCKNIX nightly 20261223, runtime `love_11.5`): GLES 3.2 Mali-G31, 640×480 ×2, `r36s_Gamepad`, `fps=60` con cap explícito, autoplay cruzó a Capilla y llegó a meta (10.10 s), save `best_time`/`runs`; screenshot verificado.
  - Referencia térmica de plataforma: escena de estrés S1 200 entidades + 500 partículas, soak 60 min en descarga, SoC máx 77.3 °C (ver `docs/scorecards/f3-calibration.md`).
- **Cambios de stack**: ninguno. El juego es la referencia práctica de S1; si en el futuro crece hacia acción muy densa fuera de presupuesto, documentar medición en un gate antes de evaluar S3.
- **Pendientes que afectan al juego**: assets reales (pixel-art Aseprite + música OGG), prueba física jugable con mando real, soak propio de 60 min del juego final, decisión Castlevania lineal vs metroidvania, remapeo/glifos de controles y táctil móvil si aplica.
- **Web**: spike `love.js 11.5` ✅ sobre este mismo `.love` (60 fps, GLES2/WebGL1, meta en 10.44 s); pendientes antes de prometer web: audio/fullscreen tras gesto, gamepad real, táctil/móvil y carga densa (`docs/guides/web-lovejs-spike.md`).
