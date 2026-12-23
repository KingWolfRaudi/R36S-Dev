# Launcher nativo R36S (`r36s-launcher`)

Frontend ligero en Rust para R36S (ROCKNIX): sustituye a EmulationStation como
pantalla de arranque, reutiliza su catálogo y scripts, y deja ES disponible como
opción ("Abrir EmulationStation").

- Binario: `r36s-launcher` (aarch64, ~1.5 MB, sin enlaces fuera de libc/SDL2 en runtime).
- Código: `launcher/` (`main.rs`, `catalog.rs`, `sdl.rs`, `font.rs`, `state.rs`, `sysinfo.rs`).
- En imagen: `/usr/bin/r36s-launcher` + `/usr/bin/r36s-frontend.sh` (`essway.service`).

## Arquitectura

| Pieza | Detalle |
|---|---|
| Render | Framebuffer software 640×480 ARGB8888 (`Vec<u32>`), subido a una textura streaming SDL2. SDL2 (`libSDL2-2.0.so.0`) se carga con `libloading`: sin link en build. |
| Texto | `fontdue` con Liberation Sans Regular/Bold embebidas (`launcher/assets/`), glifos cacheados. |
| Input | `r36s-input` (evdev `r36s_Gamepad`). Sin `EVIOCGRAB` por defecto (no bloquea `input_sense`); `--grab` para forzarlo. |
| Catálogo | `roxmltree` lee `/usr/config/emulationstation/es_systems.cfg`, escanea `roms/` (2 niveles) y construye el comando con la misma plantilla que ES (`runemu.sh`, etc.: `%ROM% %SYSTEM% %CORE% %EMULATOR% %CONTROLLERSCONFIG%`). |
| Lanzamiento | `/bin/sh -c <plantilla>` en su propio grupo de procesos; se oculta la ventana del launcher mientras corre y se vuelve a mostrar al terminar. |
| Cierre de juego | `L1+Select+Start` (hotkey global de ROCKNIX) o `Fn+Start`: `SIGTERM` al grupo + `systemctl stop games.slice`; `SIGKILL` + `kill -s SIGKILL games.slice` a los 3 s. |
| Estado | `/storage/.config/r36s-launcher/state.tsv` (TSV `recent`/`fav`): 20 recientes máx. y favoritos. Override por pruebas: `R36S_LAUNCHER_STATE`. |
| Sistema | `sysinfo.rs`: `wpctl` (volumen/mute), `/sys/class/backlight/backlight` (brillo), `nmcli` (red), `/etc/os-release`, batería, temperatura, RAM, uptime, y OTA vía `/usr/bin/rocknix-update` (override de pruebas: `R36S_UPDATE_BIN`). |

### Ciclo de eventos y consumo

- Bucle dirigido por eventos: `mpsc::recv_timeout` (500 ms en reposo, 150 ms con
  juego/toast/OTA/red) y redibujado solo si hay cambio de estado o cambia
  reloj/batería. Oculto durante un juego no renderiza nada.
- Medido en consola (reposo, oculto/no): **0 ticks de CPU en 5 s (~0 %)**,
  RSS ~68–70 MB (incluye mapeos SDL/libmali). Antes: ~19 % CPU redibujando a 8 fps.
- `SDL_HideWindow`/`SDL_ShowWindow`/`SDL_RaiseWindow` al lanzar/terminar juego,
  para que el juego/Moonlight tenga el foco de KWin y la ventana no tape nada.

## Controles

- **Inicio**: Arriba/Abajo (D-pad o stick izq.), `L1/R1` página, `A` abrir, `Start`
  Sistema, `Fn+Start` salir.
- **Lista de juegos**: `A` jugar, `X` favorito (marca `*`), `L1/R1` página, `B`
  volver, `Start` Sistema.
- **Sistema**: `A` abrir, `B` volver.
- **Volumen**: `Izq/Der` (o Arriba/Abajo) ±5 %, `A` silenciar, `B` volver.
- **Brillo**: `Izq/Der` ±5 % (mínimo 5 %), `B` volver.
- **Juego en curso**: `L1+Select+Start` o `Fn+Start` cierran el juego y vuelven
  a la lista del launcher.
- **OTA**: `A` instalar cuando hay versión, `A` reintentar/comprobar, `A`
  reiniciar cuando está instalada. Durante la instalación no se puede salir.
- **Abrir EmulationStation**: `System` → `Abrir EmulationStation`; el launcher
  sale con código 42, el wrapper ejecuta `start_es.sh` y al salir de ES el
  servicio reinicia el wrapper → vuelve el launcher.

## Menú Sistema

1. **Red**: estado de interfaces (`nmcli device status`), IP local (`getifaddrs`
   vía socket UDP), escaneo Wi-Fi si hay adaptador (R36S original no tiene Wi-Fi
   interno; requiere dongle USB).
2. **Actualización OTA**: consulta releases del fork (`KingWolfRaudi/RocknixR36S`)
   con `rocknix-update check`; descarga + SHA-256 con `rocknix-update <versión>`
   en hilo aparte (log `/tmp/r36s-launcher-update.log`); instalada en
   `/storage/.update`, se aplica al reiniciar.
3. **Volumen**: `wpctl get-volume/set-volume/set-mute @DEFAULT_AUDIO_SINK@`.
4. **Brillo**: `/sys/class/backlight/backlight/{brightness,max_brightness}`.
5. **Información**: versión/build, kernel/hostname, IP, batería/estado,
   temperatura SoC, RAM libre, uptime.
6. **Recargar catálogo**: re-escanea `es_systems.cfg` y `roms/` sin reiniciar.
7. **Suspender / Reiniciar / Apagar** (`systemctl`, con confirmación en los dos últimos).
8. **Abrir EmulationStation** (exit 42 → `r36s-frontend.sh`).

## Integración en imagen

En el fork `KingWolfRaudi/RocknixR36S` (capa aplicada por
`distro/rocknix/apply-customizations.sh`):

- `projects/ROCKNIX/devices/RK3326/filesystem/usr/bin/r36s-launcher` (binario prebuilt).
- `projects/ROCKNIX/devices/RK3326/filesystem/usr/bin/r36s-frontend.sh` (wrapper:
  entorno Wayland/PipeWire, `TZ` desde `system.timezone`, log
  `/var/log/r36s-launcher.log`, exit 42 → `start_es.sh`; fallback a
  `/storage/.local/bin/r36s-launcher` si no está en `/usr/bin`).
- `projects/ROCKNIX/packages/ui/emulationstation/system.d/essway.service`:
  `ExecStart=/usr/bin/r36s-frontend.sh`, `Restart=always` (vuelve al launcher
  tras salir de ES o salir con código 0).

Notas:
- `r36s-launcher` se compila fuera de la imagen (WSL) y se actualiza con
  `apply-customizations.sh <fork> <pad-agent> <r36s-launcher>`; commitear el
  binario en el fork (ya se hace con `r36s-pad-agent`).
- El wrapper/unit está en el fork; la imagen debe reconstruirse (`Build → RK3326`)
  para hornear el launcher y el arranque nuevo. Hasta entonces en consola se
  puede probar a mano con `/tmp/run_launcher.sh`.

## Build y pruebas (WSL Ubuntu)

```bash
# tests (catálogo + estado + sysinfo)
cargo test -p r36s-launcher

# binario aarch64
cargo build --release --target aarch64-unknown-linux-gnu --bin r36s-launcher
# salida: target/aarch64-unknown-linux-gnu/release/r36s-launcher

# listar catálogo sin abrir ventana
./r36s-launcher --list [--config es_systems.cfg]
```

Tests actuales: **14** (`catalog`: 3, `state`: 5, `sysinfo`: 6). Cubren
sustitución de plantillas, shell quote, parseo de estado, redondeo de
volumen/brillo, parseo `os-release`/`meminfo`/uptime y split de `nmcli -t`.

## Prueba manual en consola (sin reflashear)

```sh
# con ES parado
systemctl stop essway.service
/tmp/run_launcher.sh &   # script con env Wayland/PipeWire, ver abajo
# volver a ES
killall r36s-launcher; systemctl start essway.service
```

Entorno necesario: `XDG_RUNTIME_DIR=/var/run/0-runtime-dir`,
`WAYLAND_DISPLAY=wayland-1`, `SDL_VIDEODRIVER=wayland`,
`SDL_AUDIODRIVER=pulseaudio`, `HOME=/storage`, `PATH=/usr/bin:/usr/sbin`.

## Validación física (2026-12-23, consola R36S original)

Probado por el usuario y aprobado en consola con el launcher desplegado en
`/storage/.local/bin/r36s-launcher` (ES detenido, wrapper `r36s-frontend.sh`
con bucle que simula `Restart=always` de systemd):

- Barra superior: reloj, `%` y batería sin solapes y con margen.
- Lanzar Ports (Vania Slice) y Moonlight: el juego toma pantalla/foco; cerrando
  con `L1+Select+Start` / `Fn+Start` vuelve a la lista del launcher.
- Recientes y Favoritos (`X`), menú Sistema completo (Red, OTA "Al día",
  Volumen, Brillo, Información, Recargar catálogo), y navegación Home/Games/System
  con mando físico.
- `Abrir EmulationStation`: sale con 42, arranca ES y al terminar vuelve el
  launcher. **ES de ROCKNIX no ofrece "Salir EmulationStation"** (solo
  `RESTART EMULATIONSTATION`, apagar y reiniciar); la vuelta al launcher es con
  el hotkey global `L1+Select+Start` (mata `emulationstation` vía `set_kill`) o
  `killall emulationstation` por SSH.
- Consumo en reposo: 0 ticks de CPU en 5 s, RSS ~68–69 MB.

Pendiente: commit/push (GitHub Desktop) y build `Build → RK3326` para hornear
`r36s-launcher`, `r36s-frontend.sh` y el nuevo `essway.service` en la imagen.

## Pendientes / ideas

- Teclado virtual para conectar Wi-Fi con contraseña desde el launcher.
- Búsqueda y orden alternativo (recientes/favoritos ya existen).
- Carátulas/logos de sistemas (hoy icono con inicial).
- Selector de emulador/core por juego (hoy usa el default de ES).
- Progreso real de descarga OTA (hoy barra animada + log; `rocknix-update`
  podría exponer porcentaje).
- Validación física tras hornear la imagen: arranque directo al launcher,
  `Abrir EmulationStation` y retorno, OTA desde launcher, brillo/volumen.
