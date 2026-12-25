# F1 — Probe de runtimes nativos en R36S (S1 LÖVE / S2 FRT / S3 nativo)

- **Fecha de ejecución**: 2026-12-21, por SSH (`root@192.168.10.15`, autenticación por contraseña vía `plink`) sin pulsar botones en la consola.
- **Estado**: ✅ **Ejecutado**. S1, S2 y S3 arrancan y renderizan en la unidad. **S2 confirmado con `frt_3.6`** (fallback `frt_3.5.2` no necesario).
- **Ampliación 2026-12-25**: mando USB HID nativo en Linux (`r36s-pad-hid` + `r36s-usb-hid`, kernel fork con `CONFIG_USB_CONFIGFS_F_HID=y`) y backend `uinput` Linux en `r36s-pad-recv`; implementado y compilado, pendiente build/flash/validación física — ver `docs/guides/gamepad-usb-hid.md`.
- **Método de lanzamiento**: ejecución directa del lanzador PortMaster desde SSH con `. /etc/profile` (`WAYLAND_DISPLAY=wayland-1`, `XDG_RUNTIME_DIR=/var/run/0-runtime-dir`, `SDL_VIDEODRIVER=wayland`, `SDL_AUDIODRIVER=pulseaudio`). `pm_platform_helper` (parche ROCKNIX en `mod_ROCKNIX.txt` → `portmaster_sway_fullscreen.sh`) pone la ventana en fullscreen sobre EmulationStation; ES sigue vivo debajo. No se pulsó A en ES.
- **Datos adjuntos**: `docs/scorecards/f1-data/` (CSV de soak y screenshot S1).

## Probe 0 — Base

| Dato | Valor |
|---|---|
| Dispositivo | R36S original, `r36s`, ROCKNIX 20261201, kernel Linux 7.1.2 aarch64 |
| PortMaster | `/storage/roms/ports/PortMaster`, versión `2026.06.23-0015`; `control.txt` + `funcs.txt` (define `pm_platform_helper`, `pm_finish`, `get_controls`); `directory="roms"` |
| Runtime LÖVE | `love_11.5` ya presente en `runtimes/love_11.5/` (`love.txt`, `love.aarch64`, `libs.aarch64`) |
| Runtime FRT | No estaba; descargado con `harbourmaster runtime_check "frt_3.6.squashfs"` → `libs/frt_3.6.squashfs` (11.75 MB, release PortMaster `2025-01-22_1104`, validación OK). Disponibles también `frt_3.5.2/3.5.3/3.7` |
| Red consola | `ping 1.1.1.1` y `github.com` OK |
| Memoria | 981 MB totales, ~367 MB usados, ~613 MB disponibles; zram 511 MB activo |
| Térmica en reposo | `soc-thermal` 57.7 °C, `gpu-thermal` 54.6 °C (ES+Sway) |
| SDL2 del sistema | `/usr/lib/libSDL2-2.0.so.0.3200.10` (SDL 2.32.10, build ROCKNIX `SDL2_glesonly`, Wayland + ALSA + PipeWire) |
| Fuente de energía | `/sys/class/power_supply/battery` expone `current_avg`/`voltage_avg` (no `current_now`); con batería al 93 % y `status=Not charging` la corriente es ~0.00–0.07 A, **no fiable para medir consumo de juego** en este estado |

## Resultados por stack

| Probe | Resultado | Evidencia |
|---|---|---|
| 1 — S1 LÖVE `love_11.5` | ✅ PASS | `renderer=OpenGL ES 3.2 v1.g29p1-12eac0… \| ARM \| Mali-G31`; `window=640x480 vsync=1`; probe 15 s `fps=60`; screenshot 640×480 correcto (`f1-data/s1-probe.png`); guarda `probe.txt`/`probe.png` en `conf/love/r36s_love_template/`; `best` persiste |
| 2 — S2 Godot 3.6 + `frt_3.6` | ✅ PASS (confirma S2) | `engine=3.6-stable (frt)`, `OpenGL ES 2.0 Renderer: Mali-G31`, `adapter=Mali-G31 \| ARM`; `window=640x480`; probe 12 s `fps=60`; `user_dir=…/conf/r36s_godot3_template`; sin errores de script en `log.txt` |
| 2b — FRT `frt_3.5.2` | ⏭️ no necesario | S2 confirmado con `frt_3.6`; queda como fallback documentado |
| 3 — S3 Nativo Rust + SDL2 + GLES 3.2 | ✅ PASS | `GL_VERSION=OpenGL ES 3.2 v1.g29p1-12eac0…`, `GL_RENDERER=Mali-G31`, `GL_VENDOR=ARM`; `MANDO=r36s_Gamepad`; probe 12 s: `FPS=59.8`, `FPS=59.9`, `PROBE_OK avg_fps=59.9 frames=719`; save `launches=2` |
| 4 — Soak corto (30–45 s) | ✅ PASS en los 3 | Ver tabla de métricas |

## S1 — LÖVE 11.5

- **Mando**: `joystick_count=1`, `input_mode=gamepad`, `joystick_name=r36s_Gamepad`, `guid=19003982010000008811000088010000`, `is_gamepad=true`, `buttons=17 axes=4 hats=0`.
- **Mapeo SDL del CFW** (`SDL_GAMECONTROLLERCONFIG` generado por `get_controls`): `a:b1,b:b0,x:b2,y:b3,leftshoulder:b4,rightshoulder:b5,lefttrigger:b6,righttrigger:b7,back:b8,start:b9,guide:b10,leftstick:b11,rightstick:b12,dpup:b13,dpdown:b14,dpleft:b15,dpright:b16,leftx:a0,lefty:a1,rightx:a2,righty:a3`.
- **Audio**: `audio_beep_playing=true` (fuente de 880 Hz creada y reproducida por SDL2/PipeWire; audibilidad física no comprobada).
- **Bugs corregidos en F1**:
  - `Joystick:getGamepadButton` no existe en LÖVE 11.5 → se usa `Joystick:isGamepadDown`.
  - El lanzador con `Ö` en el nombre (`R36S LÖVE Template.sh`) se corrompía al copiar desde Windows (`pscp`) y PortMaster lo marcaba como puerto desconocido → renombrado a `R36S Love Template.sh` (ASCII).
  - `r36s-soak.sh`: faltaba leer `current_avg`/`voltage_avg` (la batería no expone `current_now`); cadencia corregida restando el tiempo de lecturas sysfs (~1 s en A35).
- **Soak 45 s** (juego real fullscreen, ES+Sway residentes, `soak-s1.csv`): CPU media **0.24 núcleos**, RSS **70.0 MB** estable, MemAvailable media 583 MB, SoC máx **63.3 °C**, GPU máx **63.3 °C**. Sin violaciones de presupuesto.

## S2 — Godot 3.6 GLES2 + FRT 3.6

- Runtime descargado por `harbourmaster` (ver Probe 0). `runtimes/` tenía solo `love_11.5`; ahora `libs/frt_3.6.squashfs` está instalado.
- PCK exportado con Godot **3.6.stable** headless (`Godot_v3.6-stable_linux_headless.64`, `--export-pack "Linux/X11"`), preset `Linux/X11` añadido en `project/export_presets.cfg`; `game.pck` = 8.7 KB.
- **Bug corregido en F1**: `PoolByteArray.encode_s16` no existe en Godot 3.6 → el tono se genera escribiendo los bytes PCM little-endian con `data.set()`.
- **Input**: `joypads=1` (FRT ve el mando por SDL), pero el juego solo consulta teclado y el mapeo llega por `gptokeyb -c ./r36s.gptk`; no se probó pulsación física de teclas mapeadas.
- **Soak 30 s** (`soak-s2.csv`): CPU media **0.41 núcleos** (máx 0.44), RSS **144.2 MB** estable, MemAvailable media 559 MB, SoC máx **65.8 °C**, GPU máx **65.8 °C**. Sin violaciones. Más pesado que S1 (≈2× RSS, ≈1.7× CPU, +2.5 °C) pero dentro de presupuesto S2 (RSS ≤256 MB, CPU ≤2, temp ≤70 °C).

## S3 — Nativo Rust + SDL2 + GLES 3.2

- Binario aarch64 **464 KB stripped**; `ldd`: `libSDL2-2.0.so.0` (sistema, 2.32.10), `libgcc_s.so.1`, `libc.so.6`, `libm.so.6`, `libasound.so.2`. Sin libs empaquetadas.
- **Lección de build**: SDL2 `bundled` compilado en WSL sin sysroot Wayland produce `error fatal: wayland not available`. Se cambió el default del crate a **SDL2 dinámico del sistema** (feature `window`); `sdl2-bundled` queda opcional y exige sysroot con Wayland/xkbcommon.
- Build local usado: `SDL2_INCLUDE_PATH=<sdl2-sys>/SDL/include`, `RUSTFLAGS="-L native=/tmp/sdl2dev -C link-arg=-Wl,--allow-shlib-undefined"` con `libSDL2-2.0.so.0.3200.10` de la consola copiado como `/tmp/sdl2dev/libSDL2.so`; `cargo build --release --locked --target aarch64-unknown-linux-gnu --no-default-features --features window`.
- **Mando**: `MANDO=r36s_Gamepad` con el mismo mapping SDL del CFW; `Button::Guide` = Fn (b10), `Button::Start` = Start (b9).
- **Soak 30 s** (`soak-s3.csv`): CPU media **0.12 núcleos**, RSS **46.1 MB** estable, MemAvailable media 593 MB, SoC máx **60.0 °C**, GPU máx **59.5 °C**. Sin violaciones. Es el más ligero de los tres (escena mínima: 1 triángulo).

## Prueba física en consola (2026-12-21, usuario presente)

Los tres puertos se lanzaron por SSH (fullscreen sobre ES) y el usuario los manejó con el mando real:

| Stack | Movimiento | Audio | Puntos / save | Salida | Notas |
|---|---|---|---|---|---|
| **S1 LÖVE** | ✅ cruceta + stick izquierdo | ✅ tono audible | `best=29` persistido | ✅ Fn+Start → ES | sin incidencias |
| **S2 Godot 3.6 + FRT** | ✅ cruceta + stick (vía `r36s.gptk`/gptokeyb) | ✅ tono audible | `best=23` persistido | ✅ Select (→ Esc) → ES; runtime desmontado | sin incidencias |
| **S3 Rust nativo** | ✅ cruceta + stick izquierdo | n/a (sin audio aún) | `launches` incrementa | ✅ Fn+Start (Guide+Start) → ES | **bug corregido**: eje Y invertido |

- **Bug S3 eje Y**: el movimiento vertical (stick, D-pad y teclado) salía invertido en pantalla. Causa: SDL/teclado entregan Y positivo hacia abajo e OpenGL NDC lo tiene hacia arriba. Corregido con `input::ndc_delta()` (invierte Y al pasar a NDC) + 2 tests de regresión (`ndc_invierte_y_respeta_x`, `ndc_no_finito_es_cero`); **16/16 tests**. Recompilado, subido y re-probado físicamente por el usuario: arriba/abajo correctos con stick y cruceta, Fn+Start sale a ES. S1/S2 no lo sufrían porque usan coordenadas de pantalla (Y abajo).
- Tras cada prueba el proceso del juego termina, ES vuelve a estar visible y (en S2) el squashfs FRT queda desmontado.

## Consumo real de batería en descarga (2026-12-21)

Medido con `current_avg` de `/sys/class/power_supply/battery` con `status=Discharging`, `charger online=0`:

| Estado | Corriente | Notas |
|---|---|---|
| Reposo / ES (80 %) | **~0.77 A** | `current_avg=-770904 µA`, 3.80 V |
| S1 LÖVE en juego | **~0.84 A** | `-841768 µA`, 3.78 V, 80 % |
| S2 Godot 3.6 + FRT en juego | **~0.85–0.87 A** | `-853464…-864988 µA`, 3.77 V, 79 % |
| S3 Rust nativo en juego | **~0.76–0.78 A** | `-760584…-783288 µA`, 3.78 V, 79 % |

- Estimación orientativa con 3.38 Ah: ~4.4 h en reposo, ~4.0 h en S1, ~3.9 h en S2, ~4.4 h en S3 (escena mínima). Holgadamente por debajo del presupuesto de 1.2 A.
- **Cuidado con el gauge**: justo tras cargar/completa (`status=Not charging`, 93–94 %, 4.19 V) `current_avg` marcaba +5–40 mA y no era fiable; en descarga real (`Discharging`) reporta bien (negativo). Las pruebas de consumo deben hacerse en descarga.
- Salud de batería leída: `charge_full=3380 mAh` / `charge_full_design=3400 mAh` → **99.4 % nominal** (el gauge no refleja la degradación; medición real 2026-12-23: **≈1.19 Ah útiles, ~36 % de diseño**, ver `f3-calibration.md`).

## Pendiente (extras no bloqueantes)

- [x] Soak de 60 min por stack y escenas de calibración 3D/2D densa (F3, ver `f3-calibration.md`).
- [x] S2 con assets importados (texturas/audio): `tile.png` + `click.wav` en PCK y soak UI 60 min ✅.
- [x] S3: audio SDL2/PipeWire (beep confirmado audible por el usuario ✅).
- [ ] Mando USB HID nativo en Linux: build del fork con `CONFIG_USB_CONFIGFS_F_HID=y`, actualizar consola y validar en Ubuntu (ver `docs/guides/gamepad-usb-hid.md`).
- [ ] Ethernet real directo con adaptadores + `r36s-pad-recv` Linux `uinput`: validar en Ubuntu.
- [ ] Latencia de input extremo a extremo (no medida; no bloquea stacks ni juegos).
- [ ] Push de commits locales (bloqueado por credenciales; el usuario lo hará desde GitHub Desktop).

## Criterios de aceptación — veredicto

- **S1**: runtime, GLES 3.2, 640×480, GameController SDL, audio audible, save y Fn+Start verificados físicamente; soak dentro de presupuesto → ✅ **confirmado**.
- **S2**: `frt_3.6` arranca, renderiza GLES2 a 60 fps, mando por gptokeyb, audio, save y salida con Select verificados físicamente; soak dentro de presupuesto → ✅ **confirmado** (se mantiene `frt_3.5.2` como fallback documentado).
- **S3**: GLES 3.2 real bajo Sway, GameController reconocido, ~60 fps con vsync, movimiento stick/cruceta (Y corregido y re-probado), Fn+Start, save, soak más ligero → ✅ **confirmado**.
- **F1**: ✅ cerrado (runtime + pruebas físicas + consumo en descarga).
- **F3**: ✅ **cerrado** — ver `docs/scorecards/f3-calibration.md` (techo 82 °C, opcionales, capacidad real de batería).
