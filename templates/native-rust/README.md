# Plantilla S3 — Nativo Rust + SDL2 + OpenGL ES 3.2

Base para 3D real/low-poly en tiempo real, 2D denso y ports nativos. Binario propio (sin runtime compartido), enlazado contra la **SDL2 del sistema** (ROCKNIX trae SDL2 2.32.10 con Wayland/ALSA/GLES) y contexto **GLES 3.2** explícito (EGL/Wayland en la R36S; no hay OpenGL de escritorio en `libmali`).

Estado F1 (2026-12-21): ✅ validado en consola — GLES 3.2 `Mali-G31`, `GameController` `r36s_Gamepad`, ~60 fps con vsync, save atómico, soak 30 s: 0.12 núcleos, 46 MB RSS, 60 °C máx.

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
- Guardado: `$XDG_DATA_HOME/r36s-native-template/save.txt` (en consola `conf/r36s-native-template/save.txt`), formato `clave=valor` idéntico a S1; tmp + rename, tamaño máximo 16 KiB.
- Log a stdout (`GL_VERSION`, `GL_RENDERER`, `GL_VENDOR`, `MANDO=...`, `SAVE=...`); el lanzador lo redirige a `log.txt`.
- Probe automático: con `R36S_PROBE_SECS=<2..300>` imprime `FPS=` cada 5 s y `PROBE_OK ... avg_fps=...` al terminar y sale solo (útil para F1/F3 y soak).
- Escena de calibración F3: `R36S_STRESS=3d` (o `1`) genera un campo de cubos 12×12×12 en un único VBO: **1728 cubos, 20 736 triángulos, 62 208 vértices, 1 draw call**, con `Mat4` de `glam`, depth test 24 bits y rotación 3D. Medido en R36S con `R36S_PROBE_SECS=15`: **59.9 fps medios** (899 frames). Soak de 60 min: CPU 0.13 núcleos, RSS 51 MB, SoC avg 75.7 / p95 78.1 / máx **79.6 °C** → ✅ con el techo F3 de 80 °C (margen 0.4 °C; se hizo con cargador conectado).

## Presupuesto S3 (provisional, calibrar en F3)

| Perfil | FPS | Resolución | Límites iniciales |
|---|---|---|---|
| 2D denso | 60 | 640×480 | RSS ≤200 MB (objetivo 160), CPU ≤2.0 núcleos, arranque ≤3 s |
| 3D low-poly | 60 | 640×480 o 480×360 interno | ≤~25k triángulos/frame, ≤~150 draw calls, 1 luz direccional por vértices, sin sombras en tiempo real |
| 3D real/PS1-style | 30 bloqueados | 320×240–480×360 interno | ≤~40k triángulos/frame, ≤~200 draw calls, luz horneada/vertex color, sin postproceso |

Común: RSS ≤256 MB duro, CPU ≤2.5 núcleos en 3D, SoC ≤70 °C (alarma 75 °C), corriente ≤1.2 A. GPU tile-based: evitar overdraw, transparencias apiladas, MSAA y postproceso.

## F1 — resultados y pendientes

- ✅ Validado: contexto GLES 3.2 real bajo Sway, `Mali-G31`, `r36s_Gamepad` reconocido con mapping del CFW, 59.9 fps medios en probe de 12 s (719 frames), save atómico (`launches`), fullscreen vía `pm_platform_helper`, soak 30 s dentro de presupuesto.
- ✅ Prueba física (usuario): movimiento con cruceta y stick izquierdo correcto en X e Y (tras corregir el eje Y con `ndc_delta` + tests), Fn+Start sale a EmulationStation. Consumo en juego ~0.76–0.78 A.
- ⚠️ Pendiente: audio SDL2/PipeWire (la plantilla aún no reproduce audio); escenas 3D de calibración y soak de 60 min (F3).
