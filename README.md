# R36S-Dev

Biblioteca de desarrollo, herramientas y documentación para la consola **R36S** (Rockchip RK3326, base **ROCKNIX** mainline).

## Estado

- **Fase A — MVP gamepad CERRADO**: workspace Rust con agente (`r36s-pad-agent`), protocolo UDP v1 (`r36s-transport`), input/evdev (`r36s-input`) y receiver Windows ViGEm (`r36s-pad-recv`); verificado físicamente (125 Hz, 0 pérdidas, ~2 % CPU, 6.3 MB RSS, todos los controles).
- **D1 completado** sobre ROCKNIX 20261201: panel, SSH, GPU, audio, mando, zram, Moonlight+Sunshine, PortMaster, PS1/PSP, carga.
- **Launcher nativo Rust** (`launcher/`, `r36s-launcher`): frontend ligero sobre SDL2 Wayland + framebuffer software, input evdev, catálogo de `es_systems.cfg`; recientes/favoritos, menú Sistema (red, OTA propio, volumen, brillo, info, recarga, suspender/reiniciar/apagar, abrir EmulationStation); oculta su ventana mientras corre un juego y lo cierra con `L1+Select+Start`/`Fn+Start`. En reposo ~0 % CPU y ~69 MB RSS. Integrado en la capa de imagen (`r36s-frontend.sh` + `essway.service`) a la espera de build/flash; guía en `docs/guides/launcher.md`.
- **Fase B**: fork ROCKNIX (`KingWolfRaudi/RocknixR36S`) compilando en GitHub Actions; pendiente capa de personalización (panel4, zram, binarios propios).
- **Stack nativo v1 (F2 + F1 completo)**: 3 stacks por estilo/alcance — S1 LÖVE 11.5, S2 Godot 3.6+FRT, S3 Rust+SDL2+GLES 3.2 — con contrato común `R36S-Target v1`, plantillas en `templates/`, telemetría de soak en `scripts/`. **F1 cerrado** en consola (2026-12-21): S1/S2/S3 arrancan, renderizan a 60 fps, pasan soak corto, pruebas físicas de movimiento/audio/puntos/salida OK y consumo medido en descarga (~0.84 A S1, ~0.86 A S2, ~0.77 A S3; reposo ~0.77 A). S2 confirmado con `frt_3.6`; corregido eje Y invertido en S3. Detalle en `docs/scorecards/f1-stack-probe.md`.
- **F3 (calibración) cerrado (2026-12-21, techo 82 °C aceptado el 2026-12-23)**: techo térmico revisado a SoC ≤82 °C en soak de 60 min (trips kernel 70/85 pasivos, 115 crítico); S1 (200+500) y S3 (20 736 triángulos) cumplen con 60 min (máx 77.3 y 79.6 °C); S2 rechazado con `_draw()` inmediato y con MultiMesh pesado (hasta 85.4 °C) → **S2 restringido a UI/contenido/turnos/lógica ligera** y acción 2D densa derivada a S3; versiones/SHAs congelados. Opcionales completados (2026-12-23): S2 UI con assets importados 60 min ✅ (máx 81.5 °C), S3 perfil PS1-style 30 fps 60 min ✅ (32 928 tris, 138 draws, máx 79.2 °C), S3 144 draws a 60 fps ✅, audio S3 confirmado ✅, guardia de tensión 3.30 V validada ✅. Detalle en `docs/scorecards/f3-calibration.md`.
- [Batería (medido 2026-12-23)](docs/scorecards/f3-calibration.md): **≈1.19 Ah / 4.33 Wh útiles de 100 % a 3.30 V (~36 % de 3.4 Ah de diseño)**; ~1.4 h a 0.85 A; el gauge de % no es fiable (cortó al 71 %), usar tensión bajo carga ≈3.3 V o la guardia de `r36s-soak.sh`; sustituir celda para sesiones largas.
- **S1 Vania Slice + web**: vertical slice Castlevania-like probado en PC y R36S (60 fps con cap explícito, 2 salas + meta, 28 tests). Spike web con **love.js 11.5** ejecutó el mismo `.love` sin cambios a 60 fps (GLES2/WebGL1, `docs/guides/web-lovejs-spike.md`); audio/fullscreen tras gesto, gamepad real, táctil y carga densa pendientes de validar para web.
- **Decisión roguelike de acción (Dead Cells-like, 2026-12-23)**: **S1 LÖVE 11.5**, porque la web es para otros títulos y S1 ya cubre acción 2D con 200 entidades + 500 partículas (máx 77.3 °C). S2 descartado para acción en tiempo real; S3 solo si el slice supera presupuesto. Guía de arranque en `docs/guides/roguelike-s1-handoff.md`.
- **Counter Souls — MVP roguelike S1 (2026-12-23/24, bioma 1: Nueva Tarsia)**: `games/counter-souls/` — aldea en ruinas, **mapa 2D continuo** de 9 salas (árbol fijo: forja inicial, 4 combates, encuentro especial con cofre, élite fantasma, forja media y salida) ensamblado con búsqueda y backtracking a partir de 18 salas grandes (38–52 × 20–24 tiles) con puertos en los 4 lados (puertas E/W y escaleras N/S), rejilla global de tiles, atajos/bucles automáticos, cámara 2D con parallax, escaleras y backtracking por salas limpiadas; hombre lobo (caminar/correr con doble toque, salto y doble salto en bolita, **combo de 3 garrazos** con VFX de zarpazos, rodada en bolita, parry, aullido, amuleto) con **hoja de sprites propia de 48 frames** (48×32, 13 animaciones, paleta de 16 colores; pipeline `tools/art/` + LibreSprite v1.3), hitbox 12×18, 4 enemigos por combate + fantasma élite, fragmentos de alma (pierdes 50 % de lo no gastado al morir), dos Forjas de Alma, guardado atómico, probe/autoplay y 7348 tests puros. Probe/autoplay OK en PC (60 fps, 5 semillas, 0 muertes, victoria completa en 92–115 s y segunda run en curso). Pendiente: arte de salas/tilesets con nanobanana + pixel-art, sprites de enemigos, prueba física en R36S, soak de 60 min.
- ArcherOS descartada.

## Estructura

```
crates/r36s-input/        # evdev -> PadState (keymap R36S->Xbox, calibración, Fn+Start)
crates/r36s-transport/    # protocolo UDP binario v1 (32 B, CRC16)
tools/pad-agent/          # daemon R36S (aarch64): evdev + EVIOCGRAB + UDP 125 Hz
host/pad-recv/            # receiver: Windows ViGEmBus (Xbox 360 virtual) o --print
launcher/                 # r36s-launcher: frontend nativo (SDL2+Wayland, catálogo ES, OTA, sistema)
packaging/systemd/        # unidad systemd del agente (modo dedicado)
docs/hardware/            # hallazgos de bring-up (panel, ...)
docs/guides/              # Sunshine+Moonlight, gamepad agent, stacks de juego nativo
docs/adr/                 # decisiones de arquitectura (stack nativo v1)
docs/scorecards/          # resultados D1/F0, F1, F3 (calibración, térmica y batería)
assets/overlays/          # DTBO verificados (panel r36s-panel4)
templates/                # plantillas de juego: love-game (S1), godot3-game (S2), native-rust (S3)
games/                    # juegos: castlevania-slice (vertical slice 2D acción, S1 LÖVE 11.5), counter-souls (roguelike Counter Souls, bioma 1 Nueva Tarsia)
art/                      # arte fuente: concept (art/concept) y hoja/proyecto del hombre lobo (art/werewolf)
tools/art/                # pipeline de arte (clean_concept.py, werewolf_base.py, build_werewolf.py)
scripts/                  # r36s-soak.sh (telemetría en consola), soak_summary.py, validate_templates.py
```

## Documentación

- [HARDWARE.md](HARDWARE.md): ficha técnica de la consola (SoC, GPU, RAM, pantalla, audio, energía, mandos, puertos, software y métricas medidas).
- [D2 — Primera imagen propia y validación post-flash](docs/scorecards/d2-image-propia-v1.md): build `b573023`, KWin, zram/panel/agente horneados, bug DTB R33S y corrección.
- [Panel de la R36S con ROCKNIX](docs/hardware/panel-r36s-rocknix.md): overlay `r36s-panel4` (`mipi-panel.dtbo`).
- [D1/F0 — Scorecard ROCKNIX en R36S original](docs/scorecards/d1-rocknix-r36s.md): recon on-device y pruebas (zram, audio ruta HP, mando, streaming).
- [Guía del launcher nativo](docs/guides/launcher.md): arquitectura, controles, menú Sistema, OTA, integración en imagen y pruebas.
- [Guía Sunshine + Moonlight](docs/guides/sunshine-moonlight.md): host Windows, emparejamiento, scripts ES, ViGEmBus.
- [Agente gamepad por red (UDP)](docs/guides/gamepad-agent.md): protocolo, keymap, build, uso y resultados de pruebas.
- [R36S como mando USB HID en Linux](docs/guides/gamepad-usb-hid.md): HID gadget nativo (kernel fork con F_HID, `r36s-pad-hid`/`r36s-usb-hid`), checks en Ubuntu y Ethernet real directo con `uinput`.
- [ADR 0001 — Stack nativo R36S](docs/adr/0001-stack-nativo-r36s.md): decisión, contrato `R36S-Target v1`, presupuestos y alternativas descartadas.
- [Guía de stacks de juego nativo](docs/guides/native-game-stacks.md): selector por estilo/alcance, reglas por stack, soak y arranque de un juego.
- [Handoff roguelike de acción S1 (Dead Cells-like)](docs/guides/roguelike-s1-handoff.md): decisión, presupuesto, checklist de vertical slice y cómo continuar en una sesión nueva.
- [Plantillas de juego](templates/README.md): S1 LÖVE, S2 Godot 3.6/FRT, S3 Rust nativo + telemetría.
- [Vania Slice — vertical slice Castlevania-like (S1)](games/castlevania-slice/README.md): jugador (correr/saltar/latigazo), 2 salas enlazadas, enemigos, pinchos, meta, guardado, input portable, probe y 28 tests puros.
- [Counter Souls — MVP roguelike Dead Cells-like (S1)](games/counter-souls/README.md): mapa 2D continuo de 9 salas ensamblado de forma determinista a partir de 18 salas grandes con puertos en los 4 lados (puertas y escaleras), atajos/bucles automáticos, cámara 2D con parallax, backtracking por salas limpiadas, hombre lobo con sprites propios (48 frames, 13 animaciones) y VFX de zarpazos (`claw_vfx.png`), correr con doble toque, salto y doble salto en bolita, combo de 3 garrazos (izq → der → pesado), rodada en bolita, parry, aullido, amuleto, aldeano/mastín/fantasma, fragmentos de alma con pérdida del 50 % al morir, dos Forjas de Alma, guardado, probe/autoplay y 7348 tests puros; [`STACK.md`](games/counter-souls/STACK.md). Arte en `art/werewolf/` y `tools/art/`.
- [Spike web S1 con love.js 11.5](docs/guides/web-lovejs-spike.md): Vania Slice en Chrome headless a 60 fps (GLES2/WebGL1), 2 salas y meta en 10.44 s; límites y pendientes web.
- [F1 — Probe de runtimes](docs/scorecards/f1-stack-probe.md): resultados en consola de S1/S2/S3 + datos en `docs/scorecards/f1-data/`.
- [F3 — Calibración térmica y capacidad real de batería](docs/scorecards/f3-calibration.md): soaks de 60 min por stack, techo 82 °C, opcionales y medición de ~1.19 Ah útiles; datos en `docs/scorecards/f3-data/`.

## Build rápido (WSL Ubuntu)

```bash
cargo test --workspace
cargo build --release --target aarch64-unknown-linux-gnu --bin r36s-pad-agent
cargo build --release --target aarch64-unknown-linux-gnu --bin r36s-pad-recv   # print mode
cargo build --release --target x86_64-pc-windows-gnu   --bin r36s-pad-recv    # Windows + ViGEm
cargo test -p r36s-launcher
cargo build --release --target aarch64-unknown-linux-gnu --bin r36s-launcher  # launcher aarch64
```
Toolchains en WSL: `rustup target add aarch64-unknown-linux-gnu x86_64-pc-windows-gnu`,
`apt install gcc-aarch64-linux-gnu gcc-mingw-w64-x86-64` (linkers en `.cargo/config.toml`).
