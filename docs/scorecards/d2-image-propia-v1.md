# D2 — Primera imagen propia (ROCKNIX fork + capa R36S) y validación post-flash

Fecha: 2026-12-21/22
Origen: `KingWolfRaudi/RocknixR36S` rama `next`, commit **`b573023`** (base upstream `e5004732`, 20-dic-2026)
Build: GitHub Actions run **`50868627058`** (Build #4) — **SUCCESS** en **3 h 17 min** (ccache).
Artefactos: `ROCKNIX-image-RK3326-20261221` (2.65 GB), `ROCKNIX-update-...`, `ROCKNIX-base-image-...`.

## Capa aplicada (en la imagen)
- `projects/ROCKNIX/devices/RK3326/options`: `ZRAM_SWAP_SIZE="512"` (lz4 ya estaba).
- `.../filesystem/usr/share/bootloader/overlays/mipi-panel.dtbo` = `r36s-panel4` (sha256 `846ee139…77f3`).
- `.../filesystem/usr/bin/r36s-pad-agent` (aarch64, 660 480 B, modo 755, sha256 `9aba68c8…60a7`).

## Resultado tras flashear `ROCKNIX-RK3326.aarch64-20261221-a.img.gz` (SD 32 GB)
- `OS_VERSION="20261221"`, `OS_BUILD="nightly"`, `BUILD_ID="b5730232…"`, `BUILD_BRANCH="next"`,
  `BUILD_DATE="Mon Dec 21 21:20:26 UTC 2026"`; kernel `7.1.2 #1 SMP PREEMPT Mon Dec 21 19:31:39 UTC 2026 aarch64`.
- **Panel**: `/flash/overlays/mipi-panel.dtbo` presente y activo; encendió directo sin copiar nada;
  640×480, 3 modos, backlight 127.
- **zram por defecto**: `/etc/swap.conf` → `ZRAM_SIZE="512"`, `ZRAM_ALGO="lz4"`;
  `/dev/zram0 lz4 512M [SWAP]` activo al arranque (sin configurar a mano).
- **Agente horneado**: `/usr/bin/r36s-pad-agent --version` → `0.1.0`; test real →
  `sent=612 ... errors=0 battery=92%`; receiver PC `total=728 bad=0 lost=0 link=up`.
- **Sesión gráfica**: ya **no hay Sway**; corre **`kwin_wayland --drm --xwayland --socket wayland-1`**
  (~113 MB RSS) + **EmulationStation 16.0.0** (~143 MB RSS). Entorno ES: `WAYLAND_DISPLAY=wayland-1`,
  `XDG_RUNTIME_DIR=/var/run/0-runtime-dir`, `SDL_VIDEODRIVER=wayland`, `SDL_AUDIODRIVER=pulseaudio`,
  `DISPLAY=:0.0`. Los sistemas de ES se lanzan ahora vía **`/usr/bin/es-run`** (hace `es_freeze`/`es_thaw`
  de ES mientras corre el juego/app; `config/emulators/moonlight.conf` usa `es-run /bin/sh %ROM%`).
- **Memoria en reposo**: 289 MB usados / 691 MB disponibles (981 MB), swap 511 MB; top RSS:
  ES 143 MB, kwin_wayland 113 MB, systemd 18 MB, wireplumber 15 MB, pipewire-pulse 13 MB, pipewire 11 MB.
  No aparecen tailscaled/smbd en top (no residentes por defecto en esta imagen).
- **Audio**: PipeWire/WirePlumber/pipewire-pulse activos; `Playback Mux = HP` (default correcto);
  `/proc/asound/cards` → `rk817int`.
- **GPU/CPU**: `mali_kbase` + `hantro_vpu` cargados; GPU 560 MHz; CPU 1008/1296 MHz; 61.25 °C en reposo.
- **Red**: mismo hub USB-Ethernet → `192.168.10.15`; se re-añadió clave SSH en `/storage/.ssh/authorized_keys`.
- `/storage` nuevo (124.6 MB usados); `/storage/roms/moonlight/` recreado con `Desktop.sh` y
  `Steam Big Picture.sh`. `moonlight.conf` regenerado por ROCKNIX con los mismos defaults
  (640×480@60, 15000 kbps, h264, `platform=sdl`). Segunda SD (ROMs) no estaba insertada durante la validación.

## Problema encontrado y corregido: DTB incorrecto (R33S) al primer arranque
- Al flashear, el primer arranque levantó **`Game Console R33S`** (`rk3326-gameconsole-r33s.dtb`):
  `r33s_joypad`, `adc key cnt = 0`, `gpio key cnt = 14`, sin inversiones → sin `r36s_Gamepad`, sticks mal.
- Causa: la plantilla `extlinux.conf` de RK3326 en `next` ya no fija `FDT`; el script de U-Boot
  (`a_boot.ini`) elige DTB por ADC y el valor de esta R36S cae en el rango R33S (139–191); no hay rama R36S.
  El `hwid_adc` de cmdline (`a,r33s`) viene de esa detección por `hwrev`.
- **Corrección aplicada en la SD**: `/usr/bin/device-switch r36s` (remonta /flash rw, fija
  `FDT /rk3326-gameconsole-r36s.dtb` en `/flash/extlinux/extlinux.conf` y escribe `/flash/device.name` = `r36s`)
  + reboot → `Game Console R36S`, `r36s_Gamepad` en `event3`/`js0`, 17 GPIO + 4 ADC, `invert-absx/absy = 1`.
  `device-switch` deja backup `/flash/extlinux/extlinux.conf.orig`.
- **Corrección para próximas imágenes** (commit pendiente de push en el fork): `apply-customizations.sh`
  inserta `FDT /rk3326-gameconsole-r36s.dtb` en
  `projects/ROCKNIX/devices/RK3326/packages/u-boot/config/extlinux/extlinux.conf`
  (la imagen ya arrancará como R36S sin `device-switch`). Requiere rebuild + reflash para beneficio "out of box".

## Validación Moonlight bajo KWin (confirmada por el usuario, 2026-12-22)
- Tras reflashear hubo que **re-emparejar** (`moonlight pair` + `POST /api/pin`): `moonlight list`
  devolvía `You must pair with the PC first` y ES mostraba error 255.
- Con emparejamiento rehecho, **Desktop desde ES bajo KWin funciona completo: vídeo, audio, gamepad y salida**.
  Backup de claves cliente en `E:\r36s\backup\moonlight-cache\`.

## Validado tras la primera validación (usuario, 2026-12-22)
- **Suspensión (`systemctl suspend`, modo `mem`)**: la consola se suspende y **despierta con el botón Power**;
  tras reanudar, todo sigue operativo.
- **PortMaster**: un port probado en esta imagen funciona sin problemas (KWin/`es-run`).
- **Aviso de actualización**: ES muestra actualización disponible porque `update.rocknix.org` (endpoint
  de ROCKNIX upstream) responde al build `20261221 nightly` con la nightly oficial
  `nightly-20261222` → `ROCKNIX-RK3326.aarch64-20261222.tar` (repo `ROCKNIX/distribution-nightly`).
  - **No aplicarla si queremos conservar la capa**: la OTA oficial sustituye KERNEL/SYSTEM y perderíamos
    `/usr/bin/r36s-pad-agent`, `/etc/swap.conf` (zram 512) y posiblemente el FDT por defecto; además
    arrastra el bug ADC R33S de upstream. El updater no conoce nuestro fork (`KingWolfRaudi/RocknixR36S`).
  - Para actualizar base: `git merge` de upstream `next` en el fork, mantener capa, rebuild y reflashear
    (o, si se aplica la OTA, reaplicar capa y `device-switch r36s`).

## Pendiente de validar en esta imagen (requiere usuario)
- Emulación PS1/PSP en esta imagen nueva (en la anterior 20261201 funcionaban PS1 y PSP).
- `Fn+Start` del agente y pruebas de juego con `r36s-pad-agent` (sin cambios en binario; sha idéntico al verificado físicamente).
- Push del fork (`040671d`, FDT r36s por defecto en extlinux) + rebuild para que una SD recién flasheada arranque como R36S sin `device-switch`.
