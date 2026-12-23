# Plantilla S3 — Nativo Rust + SDL2 + OpenGL ES 3.2

Base para 3D real/low-poly en tiempo real, 2D denso y ports nativos. Binario propio (sin runtime compartido), enlazado contra la **SDL2 del sistema** (ROCKNIX trae SDL2 2.32.10 con Wayland/ALSA/GLES) y contexto **GLES 3.2** explícito (EGL/Wayland en la R36S; no hay OpenGL de escritorio en `libmali`).

Estado: ✅ validado en F1 (2026-12-21) y F3 (2026-12-23) — GLES 3.2 `Mali-G31`, `GameController` `r36s_Gamepad`, ~60 fps con vsync (cap explícito), audio SDL2→PipeWire audible, save atómico, soak 30 s: 0.12 núcleos, 46 MB RSS, 60 °C máx; perfil PS1-style 60 min en descarga: SoC máx 79.2 °C (techo 82 °C).

## Estructura

```
Cargo.toml / Cargo.lock       crate independiente (no pertenece al workspace raíz)
src/lib.rs                    núcleo portable (sin SDL2): input + save
src/input.rs                  acciones, deadzone, clamp de vector, ndc_delta (16 tests)
src/save.rs                   guardado clave=valor atómico fail-closed (tests)
src/main.rs                   ventana SDL2 640x480, GLES 3.2 con glow, GameController
cmake/aarch64-toolchain.cmake toolchain opcional para SDL2 bundled
port.json                     manifiesto PortMaster (arch aarch64)
R36S Native Template.sh       lanzador PortMaster (Sway directo, sin westonpack)
r36snativetemplate/gamedata/  destino del binario aarch64 (no versionado)
```

## Compilar y testear

En WSL/Ubuntu con `gcc-aarch64-linux-gnu`. **Por defecto se enlaza dinámicamente contra la SDL2 del sistema** (`libSDL2-2.0.so.0`, presente en ROCKNIX):

```bash
# 1) Lógica pura, sin SDL2 (rápido, cualquier host)
cargo test --lib --no-default-features --locked

# 2) Copiar la SDL2 de la consola como stub de enlazado (solo build; no se empaqueta)
mkdir -p /tmp/sdl2dev
scp root@192.168.10.15:/usr/lib/libSDL2-2.0.so.0.3200.10 /tmp/sdl2dev/libSDL2.so

# 3) Cabeceras: las que trae el crate sdl2-sys ya descargado por Cargo
SDL2_INC=$(echo "$HOME"/.cargo/registry/src/*/sdl2-sys-*/SDL/include | awk '{print $1}')

# 4) Build aarch64
SDL2_INCLUDE_PATH="$SDL2_INC" \
RUSTFLAGS="-L native=/tmp/sdl2dev -C link-arg=-Wl,--allow-shlib-undefined" \
cargo build --release --locked --target aarch64-unknown-linux-gnu --no-default-features --features window

cp target/aarch64-unknown-linux-gnu/release/r36s-native-template \
   r36snativetemplate/gamedata/r36s-native-template
```

- El linker `aarch64-linux-gnu-gcc` ya está en `.cargo/config.toml` de la raíz del repo. Si copias la plantilla fuera del repo, añade ese `[target.aarch64-unknown-linux-gnu] linker`.
- `-Wl,--allow-shlib-undefined` es necesario porque el linker cruzado no tiene las dependencias transitivas de la SDL2 de la consola (ALSA, Wayland, etc.); se resuelven en runtime en la R36S.
- El binario resultante (~530 KB stripped con la escena de estrés 3D) solo necesita `libSDL2-2.0.so.0`, `libgcc_s`, `libc`, `libm` (y `libasound` transitiva), todas presentes en ROCKNIX.
- Comprobación rápida de tipos: `cargo check --no-default-features --features window` con `SDL2_INCLUDE_PATH` (lo hace CI).
- **Feature opcional `sdl2-bundled`** (`--features sdl2-bundled`): compila SDL2 desde fuente con `cmake/aarch64-toolchain.cmake`. Requiere un sysroot cruzado con cabeceras de Wayland/xkbcommon/ALSA; sin ellas SDL2 queda sin backend Wayland y el binario falla en la consola con `wayland not available`. No es el camino por defecto.

## Comportamiento

- Ventana 640×480, VSync, GLES 3.2 (`GLProfile::GLES`, 3.2); si el driver solo da GL de escritorio (dev), usa shaders GLSL 330 de fallback.
- Render mínimo: triángulo rotatorio con shader GLES 3.00 (`#version 300 es`), un VAO/VBO, sin transparencias ni postproceso.
- Input: teclado (flechas/WASD, `Esc` sale) + `GameController` de SDL2. PortMaster exporta `SDL_GAMECONTROLLERCONFIG` con el mapeo del CFW; stick izquierdo con deadzone 0.04 (64/1800), cruceta lógica y **Fn+Start = Guide+Start** para salir. El input llega con Y hacia abajo (SDL/teclado) y OpenGL NDC usa Y hacia arriba: usa `input::ndc_delta(x, y, speed, dt)` para mover en NDC (si no, el eje vertical sale invertido).
- Audio: cola SDL2 (`AudioQueue<i16>`, 48 kHz mono, `SDL_AUDIODRIVER=pulseaudio` en ROCKNIX) → PipeWire/ALSA. Beep sintetizado de 880 Hz (~83 ms) al arrancar y al pulsar **A**; log `AUDIO=driver:pulseaudio freq=48000 channels=1 samples=4000 queued=true`.
- Frame cap: 60 fps por defecto con espera explícita (no depender solo de vsync); `R36S_STRESS_FPS=30` fija 30 fps para el perfil 3D real/PS1-style.
- Guardado: `$XDG_DATA_HOME/r36s-native-template/save.txt` (en consola `conf/r36s-native-template/save.txt`), formato `clave=valor` idéntico a S1; tmp + rename, tamaño máximo 16 KiB.
- Log a stdout (`GL_VERSION`, `GL_RENDERER`, `GL_VENDOR`, `MANDO=...`, `SAVE=...`); el lanzador lo redirige a `log.txt`.
- Probe automático: con `R36S_PROBE_SECS=<2..300>` imprime `FPS=` cada 5 s y `PROBE_OK ... avg_fps=...` al terminar y sale solo (útil para F1/F3 y soak).
- Escena de calibración F3: `R36S_STRESS=3d` (o `1`) genera un campo de cubos `R36S_STRESS_GRID`×³ (por defecto 12 → **1728 cubos, 20 736 triángulos, 62 208 vértices**) en un único VBO, con `Mat4` de `glam`, depth test 24 bits y rotación 3D.
  - `R36S_STRESS_DRAWS=N` (1..256) reparte los vértices en N draw calls (cada cubo = 36 vértices).
  - `R36S_STRESS_FPS=N` (5..120) fija el cap de frames (por defecto 60; 30 para el perfil 3D real/PS1-style).
  - Medido en ROCKNIX nightly 20261221 (cargador desconectado, 97 %): 12³/1 draw → 59.3 fps (cap 60); 12³/144 draws → 59.3 fps; **14³ (2744 cubos, 32 928 triángulos, 138 draws) a 30 fps → 29.9 fps** ✅ perfil PS1-style.
  - Soak 60 min de 12³/1 draw en ROCKNIX 20261201: CPU 0.13 núcleos, RSS 51 MB, SoC avg 75.7 / máx 79.6 °C ✅ con techo 82 °C (con cargador).
  - **Soak 60 min del perfil PS1-style (14³ = 2744 cubos, 32 928 triángulos, 138 draws, cap 30 fps) en ROCKNIX nightly 20261223, descarga**: 29.9 fps, CPU 0.23 núcleos, RSS 58 MB, corriente avg 0.877 A, SoC avg 76.6 / máx **79.2 °C** ✅ (0 muestras >80 °C). Detalle en `docs/scorecards/f3-calibration.md`.

## Presupuesto S3 (calibrado en F3)

| Perfil | FPS | Resolución | Límites iniciales |
|---|---|---|---|
| 2D denso | 60 | 640×480 | RSS ≤200 MB (objetivo 160), CPU ≤2.0 núcleos, arranque ≤3 s |
| 3D low-poly | 60 | 640×480 o 480×360 interno | ≤~25k triángulos/frame, ≤~150 draw calls, 1 luz direccional por vértices, sin sombras en tiempo real |
| 3D real/PS1-style | 30 bloqueados | 320×240–480×360 interno | ≤~40k triángulos/frame, ≤~200 draw calls, luz horneada/vertex color, sin postproceso |

Común: RSS ≤256 MB duro, CPU ≤2.5 núcleos en 3D, **SoC ≤82 °C en soak de 60 min** (alarma >82 °C), corriente ≤1.2 A. GPU tile-based: evitar overdraw, transparencias apiladas, MSAA y postproceso.

## F1/F3 — resultados

- ✅ Validado: contexto GLES 3.2 real bajo Sway, `Mali-G31`, `r36s_Gamepad` reconocido con mapping del CFW, 59.9 fps medios en probe de 12 s (719 frames), save atómico (`launches`), fullscreen vía `pm_platform_helper`, soak 30 s dentro de presupuesto.
- ✅ Prueba física (usuario): movimiento con cruceta y stick izquierdo correcto en X e Y (tras corregir el eje Y con `ndc_delta` + tests), Fn+Start sale a EmulationStation. Consumo en juego ~0.76–0.78 A.
- ✅ Audio SDL2→PipeWire operativo (`AUDIO=driver:pulseaudio … queued=true`); **audible al pulsar A confirmado físicamente por el usuario (2026-12-23)**.
- ✅ F3: 144 draw calls a 60 fps → 59.3 fps; perfil PS1-style 60 min ✅ (máx 79.2 °C); 16 tests de lib (`cargo test --lib --no-default-features --locked`).
