# Handoff — roguelike de acción S1 LÖVE 11.5 (Dead Cells-like)

Guía para arrancar/continuar el roguelike de acción **en una sesión nueva** sin depender de la conversación anterior. Resume la decisión tomada el 2026-12-23, los presupuestos medidos en la R36S y el estado real del repo.

## 1. Decisión y alcance

- **Stack: S1 — LÖVE 11.5 (LuaJIT, runtime compartido `love_11.5`)**.
- **Web: no es requisito de este título** (la web queda para otros títulos del catálogo). No condicionar la arquitectura ni elegir motor por web.
- **S2 Godot 3.6 descartado** para este juego: acción en tiempo real con decenas de entidades actualizadas por frame en GDScript superó el techo térmico (83.5–85.4 °C); S2 queda para UI/contenido/turnos/lógica ligera.
- **S3 Rust nativo es el plan de escalado**, no el punto de partida: solo si el vertical slice no cabe en S1 tras recortar (frame >16.6 ms, CPU >2 núcleos, RSS >200 MB o fallo del soak ≤82 °C). Medición y ADR antes de cambiar.
- **Web opcional (stretch, no bloquea)**: el spike `love.js 11.5` (2dengine) ya movió Vania Slice a 60 fps (GLES2/WebGL1) sin tocar código; límites conocidos: audio/fullscreen tras gesto, gamepad real, táctil/móvil y carga densa sin validar, y sin LuaJIT. Ver `docs/guides/web-lovejs-spike.md`.

## 2. Presupuesto objetivo del roguelike en R36S

| Área | Objetivo | Base medida |
|---|---|---|
| Render | 640×480 (lienzo interno 320×240 ×2), vsync, **cap explícito 60 fps** (inicio-a-inicio; vsync solo dejaba ~73 fps en nightly) | S1 estrés 200+500 a 60 fps |
| Entidades | **≤~150 activas** y **≤~300 partículas/proyectiles** (objetivo de partida con margen) | Estrés S1 validado: 200 entidades + 500 partículas, soak 60 min |
| CPU / RSS | CPU ≤0.4–0.5 núcleos; RSS ≤200 MB (objetivo ≤160); arranque ≤5 s | Estrés S1: CPU 0.39 núcleos, RSS 70 MB |
| Térmica | **SoC máx ≤82 °C en soak propio de 60 min en descarga**; sin OC; sin postproceso/MSAA; minimizar transparencias/overdraw | Estrés S1: SoC máx 77.3 °C; techo aceptado 82 °C (trips kernel 70/85 pasivos, 115 crítico) |
| Consumo | ≤1.2 A de media en descarga | S1 ~0.84 A; S1 estrés ~0.87 A |
| Guardado | `clave=valor` atómico en `$XDG_DATA_HOME` (`conf/`), máx 16 KiB; si la meta-progresión crece, migrar a JSON versionado | Plantilla y Vania Slice |
| Input/audio | `r36s_Gamepad` (SDL GameController) + teclado; audio SDL2→PipeWire (OGG música, WAV cortos); Fn+Start sale; atender SIGTERM | F1 físico OK en S1 |
| Web | No requerida para este título | — |

**Batería (importante para planificación)**: capacidad real medida **≈1.19 Ah / 4.33 Wh de 100 % a 3.30 V** (~36 % de 3.4 Ah de diseño; ≈5 % más hasta el corte de protección). Autonomía real **≈1.4 h a 0.85 A** desde 100 %. El gauge de % **no es fiable** (vacío real al 71–53 % mostrado): usar tensión bajo carga ≈3.3 V o la guardia de `r36s-soak.sh`. Recomendado sustituir la celda (1S Li-Ion 3.4 Ah) para sesiones largas. Detalle en `docs/scorecards/f3-calibration.md`.

## 3. Qué ya está validado y se puede reutilizar

- **Plantilla base S1**: `templates/love-game/` (input SDL con fallback calibrado, save atómico, salida Fn+Start, demo sin assets, escena de estrés `R36S_STRESS=1`, tests puros).
- **Referencia jugable S1**: `games/castlevania-slice/` (Vania Slice): 2 salas enlazadas, física AABB/one-way/pinchos, input portable, audio sintetizado, guardado, probe/autoplay por flags CLI (`--probe`, `--probe-secs N`, `--autoplay`), 28 tests Lua puros. Funciona en PC y en R36S a 60 fps.
- **Escalado/visual**: `games/castlevania-slice/vaniaslice/gamedata/src/scale.lua` (entero 4:3 centrado, 640×480 → ×2).
- **Datos de presupuesto**: `docs/scorecards/f1-stack-probe.md`, `docs/scorecards/f3-calibration.md`, `docs/adr/0001-stack-nativo-r36s.md`, `docs/guides/native-game-stacks.md`.
- **Web spike**: `docs/guides/web-lovejs-spike.md`.
- **Telemetría**: `scripts/r36s-soak.sh` (en consola; guardia de tensión 3.30 V, fila `lowbat`, exit 4), `scripts/soak_summary.py` (techo 82 °C, integra Ah/Wh), `scripts/validate_templates.py`, `scripts/tests/` (11 tests).

## 4. Cómo arrancar el juego en la sesión nueva

1. **Crear `games/<slug>/`** copiando `templates/love-game/` como base (o partiendo de `games/castlevania-slice/` si conviene reutilizar su estructura de `src/` y tests). Mantener el lanzador `.sh` con nombre ASCII y finales de línea LF; renombrar carpeta, `port.json` (`name`, `items`, `title`) y `GAMEDIR`.
2. **Crear `STACK.md`** en la raíz del juego según `docs/guides/native-game-stacks.md` §6 (ejemplo real: `games/castlevania-slice/STACK.md`): stack S1 y motivo, runtime `love_11.5`, presupuesto objetivo, fecha/resultado del soak del slice, cambios de stack y pendientes.
3. **Reglas de código S1**:
   - `conf.lua`: identidad, 640×480, vsync, sin módulos no usados (physics/video).
   - Cap explícito de 60 fps en `love.update` (medida inicio-a-inicio, `1/60 s`).
   - Escena 2D con lienzo interno 320×240 y escalado entero (ver `scale.lua`).
   - Lógica procedural determinista con semilla por run (p. ej. `love.math.setRandomSeed` o RNG propio) y módulos Lua puros testeables sin LÖVE.
   - Objetos/pooling: limitar entidades activas y partículas; evitar `love.graphics.new*`/tablas temporales por frame; `jit.off()` solo si hay thrashing de la zona JIT (medir).
   - Guardado `clave=valor` atómico (tmp + rename) en `$XDG_DATA_HOME`; Fn+Start sale; sin código específico de R36S fuera de `conf.lua`/lanzador/input.
4. **Vertical slice primero** (Dead Cells-like acotado):
   - 1 bioma, 2–3 salas procedurales con semilla, transiciones, jugador con correr/saltar/ataque (y dash si aporta), 2–3 enemigos, proyectiles, meta de sala, HUD y reinicio rápido al morir.
   - Meta-progresión mínima en save al final de la run; no ampliar contenido hasta validar rendimiento/térmica.
   - Tests puros: generación de salas con semilla, colisiones, presupuesto de entidades, save, scoring/estado de run.
5. **Validar en PC**:
   ```bash
   # Windows local (si existe la instalación de F1)
   "D:\tools\love-11.5-win64\lovec.exe" games/<slug>/<carpeta>/gamedata --probe --probe-secs 15 --autoplay
   lua games/<slug>/tests/run.lua
   python scripts/validate_templates.py
   ```
6. **Validar en R36S**:
   - Copiar el puerto a `/storage/roms/ports/` (por SSH/SCP) y lanzarlo con el runtime compartido `love_11.5`.
   - Nota de imagen nightly `20261223`: PortMaster venía sin extraer (`/usr/config/PortMaster/release/PortMaster.zip` → `/storage/roms/ports/PortMaster`) y sin `control.txt`/`mapper.txt` copiados desde `/usr/config/PortMaster/`; `love_11.5` necesita el `LD_LIBRARY_PATH` de `control.txt` (`/usr/lib/compat` para `libtheoradec.so.1`). La host key SSH cambia con cada refresco de nightly.
   - Probar probe/autoplay: `fps=60`, renderer GLES 3.2 Mali-G31, mando `r36s_Gamepad`, autoplay alcanza la meta.
7. **Soak propio de 60 min (obligatorio antes de cerrar el slice)**:
   - **No lanzar pruebas de descarga sin que el usuario confirme que el cargador está desconectado.** Cargar al 100 %, desconectar, confirmar `status=Discharging` y `current_avg` negativa; no recargar durante la prueba.
   - En la consola: `sh r36s-soak.sh -p <comm> -d 3600 -i 5 -o /storage/soak-<slug>.csv` (el proceso debe durar el soak; opcional `R36S_STRESS=1` para medir el peor caso).
   - En el PC: `python scripts/soak_summary.py soak-<slug>.csv` (por defecto techo 82 °C, RSS ≤256 MB, corriente ≤1.2 A, CPU ≤2.5 núcleos; `Energia: X Ah / Y Wh`).
   - Criterio: 0 `dead`, 0 `lowbat`, SoC máx ≤82 °C, CPU/RSS dentro de presupuesto, 60 fps sostenidos. Guardar el CSV/resultado en el repo (p. ej. `docs/scorecards/<slug>-data/` o junto al `STACK.md`) y commit local.
   - La guardia corta a `voltage_avg < 3.30 V` (`lowbat`, exit 4): investigar antes de repetir, no ignorar.

## 5. Estado del repo y pendientes conocidos

- Commits **solo locales**; push bloqueado por credenciales (el usuario lo hará desde GitHub Desktop). No hace falta permiso para commits locales, pero no forzar push.
- Ya cerrado: F1 (3 runtimes en consola), F2 (plantillas/CI/validador), F3 (calibración térmica + opcionales + capacidad real de batería), Vania Slice S1 (PC + R36S probe) y spike web love.js.
- **No hecho / no bloqueante**:
  - Assets reales (pixel-art Aseprite, música OGG) y prueba física jugable de Vania Slice con mando real.
  - **Counter Souls** (`games/counter-souls/`, bioma 1 Nueva Tarsia): MVP implementado (arbol fijo de 9 salas, 18 salas grandes con puertos en 4 lados, ensamblador 2D con atajos, mundo continuo con camara 2D/escaleras/backtracking, 4 enemigos por combate + fantasma elite, 2 forjas, economia y save, tests puros). Protagonista con hoja de sprites propia (48 frames, 13 animaciones) y VFX de zarpazos `claw_vfx.png` (ligero/pesado desde el pack `art/vfx/claw_rips/`, pipeline `tools/art/` + LibreSprite en `D:\tools\LibreSprite`), puertas de 2 tiles e hitbox 12x18; carrera con doble toque + mantener, rodada en bolita con getup, doble salto en bolita y combo de 3 garrazos (izq -> der -> pesado, con buffer y gracia). Pendiente: arte de salas/tilesets (nanobanana + pixel-art), sprites de enemigos, validacion en R36S con mando real, soak propio de 60 min en descarga, audio real, balance de dificultad y lore entre runs.
  - F4 (Godot 4 en R36S): spike opcional no bloqueante, sin validar; no adoptar sin medición.
  - Latencia de input extremo a extremo sin medir.
  - Sustituir la batería (o asumir ~1.4 h de autonomía) para sesiones largas.
- **Escalado**: si el slice S1 no cumple tras recortar partículas/entidades/overdraw/resolución interna, documentar la medición en un gate y pasar a S3 (`templates/native-rust/`, 30 fps PS1-style validado con 32 928 tris/138 draws y 79.2 °C máx).
