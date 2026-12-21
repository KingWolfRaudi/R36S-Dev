# D1 / F0 — Scorecard ROCKNIX en R36S original (recon on-device)

Fecha: 2026-12-20
Dispositivo: R36S original, SD sistema 32 GB, panel con overlay `r36s-panel4` (ver `docs/hardware/panel-r36s-rocknix.md`).
Acceso: SSH `root@192.168.10.15` (puerto OTG con hub USB + Ethernet QinHeng 10/100). Se añadió clave pública a `/storage/.ssh/authorized_keys`.

## Plataforma
| Item | Valor |
|---|---|
| Distro | ROCKNIX `20261201` (official, rama `next`, build `1f458414f03e0ae6ce946c742f1580d1421c93b8`) |
| Kernel | Linux **7.1.2** `#1 SMP PREEMPT Tue Dec 1 20:43:45 UTC 2026` **aarch64** |
| Device | `/flash/device.name` = `r36s`; DTB `rk3326-gameconsole-r36s.dtb`; `Machine model: Game Console R36S` |
| Overlay | `/flash/overlays/mipi-panel.dtbo` (`r36s-panel4`, 4865 B) vía `FDTOVERLAYS` en `extlinux.conf` |
| Cmdline | `boot=UUID=3592-9CC4 disk=UUID=... quiet console=ttyS2,1500000 console=tty0 uboot.hwid_adc=a,r33s` |

## Almacenamiento y arranque
- `/flash`: partición vfat 2.0 GB (1.3 GB usados) — KERNEL, SYSTEM, dtbs, overlays, extlinux.
- `/`: squashfs **solo lectura** (loop0, 1.3 GB).
- `/storage`: ext4 27.2 GB en `/dev/mmcblk1p2` (119 MB usados al inicio), `/roms -> /storage/roms`.
- Segunda ranura SD no poblada en este recon.

## Pantalla / DRM
- Panel: `panel-generic-dsi ff450000.dsi.0: lanes 4, format 0, mode e03`; `rockchip-drm` + `fb0`.
- `wlr-randr` (DSI-1): **640x480 @ 59.936 Hz** (preferred/current); modos disponibles **75.033 Hz** y **50.022 Hz**; physical 52x70 mm; scale 1.
- Backlight: `/sys/class/backlight/backlight` 127/255.

## GPU
- Kernel: **mali_kbase out-of-tree r54p2-02eac0** (taint kernel), GPU arch 7.0.9. `CONFIG_DRM_PANFROST=m` compilado pero no cargado.
- Userland: **libmali** blob — GLES 3.2 `v1.g29p1-12eac0...` (`GL_RENDERER: Mali-G31`), Vulkan 1.3.303 Mali-G31.
- Devfreq GPU `ff400000.gpu`: cur=min=max=**560 MHz**, governor `simple_ondemand`.
- Benchmark: `glmark2-es2-wayland --size 640x480` (vía Sway): **Score 396** (use-vbo 425 fps, texture 500+ fps, phong 291 fps, bump high-poly 157 fps; muestras).

## CPU / térmica / RAM
- 4x Cortex-A35, governor `ondemand`, frecuencias disponibles **1008000 / 1296000 kHz** (cur 1296 MHz). Gobernadores: ondemand, powersave, performance, schedutil.
- Thermal zones: `soc-thermal` 60.4 °C, `gpu-thermal` 60.4 °C (en reposo con ES+Sway).
- RAM: 981 MB total, ~326 MB usados en reposo (654 MB disponibles). **Swap/zram: ninguno activo** (`CONFIG_ZRAM=m`, lzo-rle disponible).
- Top RSS en reposo: `emulationstation` **163 MB**, `sway` **52 MB**, `tailscaled` 35 MB, `smbd` 16 MB, `wireplumber` 15 MB, `pipewire-pulse` 13 MB, `pipewire` 11 MB, `systemd` 20 MB.

## Mando (input)
- Dispositivo: `r36s_Gamepad` (`rocknix-singleadc-joypad` / DT `odroidgo3-joypad`) → `/dev/input/event3` + `/dev/input/js0`.
- Ejes: ABS min **-1800** max **1800**, fuzz 32, flat 32, deadzone 64; `invert-absx/invert-absy` activos; 17 GPIO keys + 4 ADC keys.
- Botones (DT): `BTN_DPAD_UP/DOWN/LEFT/RIGHT`, `BTN_EAST/SOUTH/WEST/NORTH` (A/B/X/Y), `BTN_THUMBL/R`, `BTN_MODE` (**Fn**), `BTN_TL/TR` (L1/R1), `BTN_TL2/TR2` (L2/R2), `BTN_SELECT`, `BTN_START`.
- **Rumble: driver reporta `has rumble` y `rumble setup success`**, FF capabilities presentes (`FF=107030000`) — verificar físicamente.
- `/dev/uinput` y `/dev/uhid` presentes. `evtest`, `jstest` instalados. Permisos `/dev/input/event*` root:input 660; `js0` 644.

## Audio
- ALSA card0 `rk817_int` (`simple-card`, `ff070000.i2s-rk817-hifi`), playback+capture; `/dev/snd/*`.
- Mixer: `Master`, `Mic Capture Gain`, `Playback Mux`. Jack auriculares: input `rk817_int Headphones` (SW=4).
- PipeWire + WirePlumber + pipewire-pulse activos; `aplay`, `amixer`, `wpctl`, `pactl` disponibles. (Falta prueba auditiva altavoz/auriculares.)

## Decode de vídeo
- `hantro_vpu` cargado (V4L2 stateless, `CONFIG_VIDEO_HANTRO_ROCKCHIP=y`, `HEVC_RFC` NO), `/dev/video0`, `/dev/video1`; `VIDEO_ROCKCHIP_RGA=y`.
- Sin MPP vendor (`/dev/mpp*` no existe, no `librockchip_mpp`).

## USB OTG / gadget
- UDC `ff300000.usb` presente, `state=not attached`. `CONFIG_USB_CONFIGFS=y`; funciones compiladas: NCM, ECM, RNDIS, MASS_STORAGE, F_FS (ffs). **`CONFIG_USB_CONFIGFS_F_HID` NO compilado** → HID gamepad gadget requeriría kernel propio (D3/D2).
- Configs gadget existentes en configfs: `cdc` (ncm), `mtp`; script `/usr/bin/usbgadget`.
- En uso ahora: puerto OTG como host con hub `1a86:809d` + LAN `1a86:5394` (USB 10/100) → `eth0` a 100 Mb/s.

## Red (Ethernet USB, no WiFi en este test)
- IP `192.168.10.15/24`, gw `192.168.10.110`; `tailscale0` activo (100.125.45.47/32).
- RTT PC→consola: min/avg/max **0/0/1 ms**, 0 % pérdida.
- RTT consola→PC `192.168.10.1`: 30/30 paquetes, **min/avg/max 0.624/1.074/1.517 ms**, 0 % pérdida. Consola→gw: avg 0.889 ms.
- `iw` presente; sin interfaz WiFi en este arranque (dongle no conectado/ausente).

## Energía
- Batería: `1895784 / 3380000` µAh (**56 %**), `VOLTAGE_AVG` 3.616 V, `CURRENT_AVG` -760 mA (descarga), `CHARGE_FULL_DESIGN` 3400 mAh; `CONSTANT_CHARGE_CURRENT_MAX` 2000000 µA (2 A).
- `rk817-charger`: `ONLINE=0` (puerto de carga USB-C no conectado; alimentación por OTG/hub).
- LED class: `blue::` (trigger por defecto). Sin ventilador.

## Stack / software
- Launcher: **EmulationStation 16.0.0** bajo **Sway** (`/usr/bin/sway -V`), Sway arranca como root (`sway.sh`), sin X11.
- `runemu.sh` por sistema; `es_systems.cfg` en `/usr/config/emulationstation/`.
- RetroArch + `retroarch32`; **471** `.info` de cores en `/usr/lib/libretro`. Standalone: ppsspp, duckstation-sa, flycast, yabasanshiro, amiberry, scummvm, gzdoom, OpenBOR, drastic.
- **PortMaster**: config en `/storage/.config/PortMaster` (`control.txt`, `mapper.txt`), `start_portmaster.sh`, `portmaster_sway_fullscreen.sh`.
- **Moonlight Embedded 2.7.1-master-7754442** preinstalado (`/usr/bin/moonlight`). Config `/storage/.config/moonlight/moonlight.conf`: `width=640 height=480 fps=60 bitrate=15000 codec=h264 platform=sdl quitappafter=true`.
  - `ldd`: enlaza FFmpeg (`libavcodec.so.63`, `libavutil`, `libdav1d`), SDL2, EGL/GLES, ALSA, PulseAudio, libevdev, libgamestream, libmoonlight-common, libcurl. **NO enlaza `librockchip_mpp`** → `platform = rk` no disponible en este build; usa decode software (`sdl`).
- Python **3.14.7**; `gdb`, `glmark2-es2-wayland`, `glxinfo`, `vulkaninfo`, `wlr-randr`, `fbset`, `dmesg` presentes. **No** `gcc`, `cargo`, `rustc`, `iperf3`, `lsblk` (busybox limitado).
- Servicios: systemd (PID1), sway, emulationstation, pipewire(+pulse/wireplumber), NetworkManager, smbd, tailscaled, sshd, systemd-resolved.

## Hallazgos / oportunidades
1. **RAM**: ES+Sway ≈ 215 MB RSS en reposo; Tailscale/SMB activos por defecto (≈50 MB). Candidatos a recorte/desactivación en perfil propio. zram soportado pero **no activado**.
2. **CPU/GPU**: ROCKNIX limita CPU a 1296 MHz (sin 1416/1512) y GPU a 560 MHz fijo (sin 600/650); oportunidad OPP/OC validado (D3).
3. **GPU**: blob libmali (GLES 3.2/Vulkan 1.3) con kernel kbase; Panfrost está compilado como módulo → evaluar cambio y rendimiento.
4. **Moonlight**: build actual sin MPP (decode software a 640×480@60). Evaluar CPU/rendimiento con Sunshine; si insuficiente, cross-build con `platform=rk` + MPP (o V4L2 hantro) en D2/D3.
5. **OTG gadget**: UDC disponible; HID gamepad requiere `CONFIG_USB_CONFIGFS_F_HID=y` (kernel propio) — compatible con plan F3.
6. **Rumble**: parece soportado por hardware/driver; confirmar con test FF y documentar.

## Pruebas realizadas (2026-12-20/21)

### zram (activado)
- `rocknix-memory-manager --zram-size 512 --zram-algo lz4` → escribe `/storage/.config/swap.conf` (`ZRAM_SIZE="512"`, `ZRAM_ALGO="lz4"`), persistente.
- `rocknix-memory-manager --reload` → `/dev/zram0 lz4 512M` swap prioridad 100; `free`: Swap 511 MB; KSM Running, MGLRU enabled, `vm.swappiness=100`.
- Pendiente: medir con emulador + Moonlight cargando para ver uso real de swap/comprimir.

### Audio — hallazgo de ruta (altavoz en salida HP)
- `amixer -c 0` controles: `Master` (0–255), `Mic Capture Gain`, `Playback Mux` enum `HP`/`SPK`.
- **En esta unidad R36S original, el altavoz suena con `Playback Mux = HP` (valor 0, default) y queda mudo con `SPK` (valor 1).** Confirmado con 3 pruebas diferenciadas (1 pitido = SPK+PipeWire → silencio; 2 pitidos = SPK+ALSA directo → silencio; **3 pitidos = HP+PipeWire → audible por altavoz sin auriculares**).
- Conclusión práctica: **dejar `Playback Mux` en `HP`** (valor por defecto; no cambiarlo). El sink PipeWire `Built-in Audio Headphones` es el correcto; volumen Master 100 % / sink 1.00 funciona.
- `hp-det` = `gpio2 RK_PC6` (gpio-598) lee `hi` siempre y `event1` reporta `SW_HEADPHONE_INSERT=1`: el kernel cree que hay auriculares siempre. No impide el audio por altavoz con mux HP.
- `pw-play`, `aplay` (ALSA directo con PipeWire parado) y `paplay` OK. PipeWire 1.6.8 + WirePlumber + pipewire-pulse.
- Pendiente: confirmar que auriculares físicos suenan igual con mux HP (esperado sí).

### Mando (evtest real, todos los botones pulsados)
- Dispositivo `/dev/input/event3` (`r36s_Gamepad`), ejes `ABS_X/Y/RX/RY` nominales ±1800.
- Códigos verificados (todos presentes en log `evtest`):
  - `304 BTN_SOUTH` = **B**, `305 BTN_EAST` = **A**, `307 BTN_NORTH` = **X**, `308 BTN_WEST` = **Y**
  - `310 BTN_TL` = L1, `311 BTN_TR` = R1, `312 BTN_TL2` = L2, `313 BTN_TR2` = R2
  - `314 BTN_SELECT`, `315 BTN_START`, `316 BTN_MODE` = **Fn**, `317 BTN_THUMBL` = L3, `318 BTN_THUMBR` = R3
  - D-pad: `544` UP, `545` DOWN, `546` LEFT, `547` RIGHT
- Rangos observados al mover sticks a tope: ABS_X `-1334..1800`, ABS_Y `-1278..1607`, ABS_RX `-1740..1646`, ABS_RY `-1581..1307` → no siempre alcanza ±1800; el agente debe calibrar/normalizar por rango observado (deadzone 64, fuzz/flat 32, `invert-absx/absy` activos).
- Nota: ROCKNIX mantiene procesos `evtest` sobre event0/2/3 (integración de hotkeys/ES) → para grab exclusivo (`EVIOCGRAB`) el agente deberá convivir o el modo dedicado parará ES.

### Moonlight + Sunshine (streaming PC → consola)
- Guía completa y comandos: [`docs/guides/sunshine-moonlight.md`](../guides/sunshine-moonlight.md).
- Host Windows: Sunshine `v2026.914.233613` (servicio `SunshineService`, web `https://192.168.10.1:47990`), emparejado con el cliente R36S (`moonlight pair 192.168.10.1` + `POST /api/pin`).
- Consola: `moonlight-embedded 2.7.1` en ROCKNIX, config 640×480@60 H.264 15 Mbps **`platform=sdl`** (decode software; el binario no enlaza MPP/RK).
- Sesión de prueba (24 s): `CLIENT CONNECTED` en Sunshine, captura 59.79 fps, audio Opus 48 kHz estéreo; en consola `moonlight` **41–55 % CPU** (≈0.5 núcleo A35), **RSS 72–76 MB**, temp SoC 60→**66 °C**, MemAvailable ~648 MB; ES+Sway siguen residentes.
- Lanzamiento desde ES: scripts en `/storage/roms/moonlight/Desktop.sh` y `Steam Big Picture.sh` (`moonlight stream -app "<App>" 192.168.10.1`).
- Host: GT 730 solo expone **libx264 software** en este Sunshine (sin NVENC); suficiente a 640×480.
- Pendiente: **ViGEmBus** (gamepad virtual) — instalador silencioso falló; probar interactivo. Confirmación visual/auditiva del usuario y salida limpia con combo de Moonlight.

## Checklist de pruebas D1
- [x] Arranque + panel (overlay r36s-panel4)
- [x] SSH por Ethernet OTG
- [x] Display/modos/DRM, GPU bench base, CPU/thermal/RAM
- [x] Input enumerado (evdev/js) y probado con pulsaciones reales
- [x] Audio: ruta HP = altavoz; SPK mudo (dejar HP)
- [x] zram activado (512 MB lz4) y persistente
- [x] Moonlight contra Sunshine: sesión 640×480@60, CPU/RSS/temp medidos
- [x] ViGEmBus 1.22.0 instalado vía `winget --id ViGEm.ViGEmBus` + mando virtual Xbox 360 creado (`USB\VID_045E&PID_028E\01`, Sunshine: `Gamepad 0 will be Xbox 360 controller (default)`)
- [x] Audio de Moonlight en consola y salida con combo confirmados por el usuario (lanzado desde ES; por SSH con ES encima → pantalla oscura/sin audio)
- [x] **PortMaster** probado por el usuario: funciona sin problemas
- [x] **Emulación PS1 y PSP** probada por el usuario: funcionan sin problemas (sin FPS/telemetría registrados aún)
- [x] **Carga por puerto USB-C de carga** probada por el usuario: funciona
- [ ] WiFi dongle (no conectado; se usa hub USB Ethernet en OTG)
- [ ] Suspender/sleep (consumo y wake)
- [ ] Métricas de FPS/temperatura en sesión de emulación (opcional, para scorecard)
- [ ] Prueba completa ArcherOS (requiere backup/restore de la SD única)
