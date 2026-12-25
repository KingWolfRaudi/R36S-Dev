# R36S — Características técnicas

Ficha técnica de la consola **R36S** (unidad original analizada), con datos de datasheet/fuentes
públicas y **verificados on-device** con ROCKNIX `20261201` (kernel 7.1.2). Donde algo es
observación empírica de esta unidad concreta se indica.

## Identificación
- **Modelo**: Game Console R36S (handheld retro Linux, RK3326). Unidad **original** (no clon).
- **Device name en ROCKNIX**: `r36s`; DTB `rk3326-gameconsole-r36s.dtb`; `Machine model: Game Console R36S`.
- **Revisiones**: placas originales V12–V30 (diferencias de panel); existen clones K36/V12/V20/G80C
  y variantes "Soysauce" con diferencias de panel, mux de sticks, audio y batería (no aplican a esta unidad).

## SoC / CPU
- **Rockchip RK3326** (ARMv8-A).
- **CPU**: 4× ARM Cortex-A35 (64-bit), hasta ~1.3 GHz nominales (1512 MHz es el máximo nominal
  usado por proyectos de OC; ROCKNIX de serie solo expone 1008 y 1296 MHz, governor `ondemand`).
- **GPU**: ARM **Mali-G31** (MP2, Bifrost; arch 7.0.9 r0p0).
  - ROCKNIX: kernel out-of-tree `mali_kbase` r54p2 + blob **libmali** → **OpenGL ES 3.2**
    (`GL_RENDERER: Mali-G31`) y **Vulkan 1.3.303**; módulo Panfrost compilado pero no cargado.
  - Devfreq GPU en ROCKNIX: 560 MHz fijos (cur=min=max).
  - `glmark2-es2-wayland --size 640x480`: **Score 396** (referencia en esta unidad).
- **VPU / vídeo**: Hantro `px30-vpu` mainline (`hantro_vpu`): `/dev/video0` encoder,
  `/dev/video1` decoder (V4L2 stateless; H.264/VP9; `HANTRO_HEVC_RFC` no habilitado).
  `VIDEO_ROCKCHIP_RGA` (2D) habilitado. Sin MPP vendor ni `/dev/mpp_service` en ROCKNIX.
- **Memoria**: **1 GB** RAM (981 MiB visibles). ROCKNIX: sin swap de disco; zram configurado a
  mano/para imagen propia en 512 MB lz4 (KSM y MGLRU activos).

## Almacenamiento
- **2 ranuras microSD**:
  - TF1 (sistema): ROCKNIX → partición `ROCKNIX` vfat ~2 GB (`/flash`: kernel, dtbs, overlays,
    extlinux) + `storage` ext4 (~27 GB en tarjeta de 32 GB, `/storage`, `/roms`); raíz `/` es
    squashfs de solo lectura ~1.3 GB (loop).
  - TF2 (juegos/ROMs): operativa (ROMs PS1/PSP y saves del usuario en segunda tarjeta).
- Arranque por U-Boot propio de ROCKNIX (`u-boot-legacy`/`u-boot`, extlinux).

## Pantalla
- **3.5" MIPI-DSI 640×480** (única resolución), panel con controlador genérico `generic-dsi`
  (variantes originales: Sitronix ST7703, Elida KD35T133 o clones; paneles nuevos 2024 requieren
  overlay).
- **Overlay que funciona en esta unidad**: `r36s-panel4` (`mipi-panel.dtbo`, 4865 B,
  SHA256 `846ee139…77f3`) → `/flash/overlays/mipi-panel.dtbo` (`FDTOVERLAYS` en extlinux).
  - DSI: RGB888, 4 lanes, MIPI clock 29 MHz; tamaño físico 52×70 mm.
  - Modos `wlr-randr` (DSI-1): **640×480 @ 59.936 Hz** (preferido/actual), 75.033 Hz, 50.022 Hz.
- Backlight PWM 0–255 (`/sys/class/backlight/backlight`).
- Otros overlays conocidos de la comunidad: `r36s-panel1..3`, `r36s_clone`, `cb408`.

## Audio
- **RK817 codec integrado** (tarjeta ALSA `rk817_int`, `simple-audio-card` sobre `i2s1_2ch`),
  altavoz mono + jack 3.5 mm con detección por GPIO (`hp-det` = gpio2 PC6, active-high).
  Micrófono vía codec.
- Mezcla ALSA: `Master` (0–255), `Mic Capture Gain`, `Playback Mux` (`HP`/`SPK`).
- **Hallazgo de esta unidad original**: el altavoz suena con **`Playback Mux = HP`** (default) y
  queda mudo con `SPK`; con HP el audio sale por el altavoz sin auriculares conectados.
  El jack reporta "auriculares insertados" siempre (gpio flotando) pero no afecta con mux HP.
- Stack en ROCKNIX: PipeWire 1.6.8 + WirePlumber + pipewire-pulse; `pw-play`, `aplay`, `paplay`,
  `amixer`, `wpctl` operativos.
- Amplificador Class-D externo: TCS7191A (según documentación de hardware de referencia).

## Energía / gestión
- **PMIC RK817**: reguladores, RTC, codec, cargador y fuel gauge (batería Li-Ion).
  Cargador lineal ME4057 (según documentación de referencia); carga por USB-C dedicado
  (probada por el usuario, funciona).
- Batería: Li-Ion **3.4 Ah** diseño (`CHARGE_FULL_DESIGN` 3,380,000 µAh), 3.4–4.2 V,
  corriente máx. de carga 2 A; en pruebas: ~90 % con 3.6 V y descarga ~0.76 A bajo uso.
  - **Capacidad real medida (2026-12-23)**: **≈1.19 Ah / 4.33 Wh de 100 % a 3.30 V en carga**
    (~1.22–1.25 Ah hasta el corte de protección; **~36 % de los 3.4 Ah de diseño**),
    autonomía ≈1.4 h a 0.85 A. El gauge `charge_full=3380 mAh` ("99.4 %") es nominal y no
    refleja la degradación; el % mostrado no es fiable (vacío real al 71–53 % mostrado) →
    usar **tensión bajo carga ≈3.3 V** o la guardia de `r36s-soak.sh`. Recomendado sustituir
    la celda (1S Li-Ion 3.4 Ah, reemplazable) para sesiones largas. Detalle en
    `docs/scorecards/f3-calibration.md`.
- Consumo observado (orientativo): SoC 60 °C en reposo con ES+Sway; 66 °C tras 24 s de
  streaming Moonlight con decode software. Sin ventilador.
- Zonas térmicas: `soc-thermal`, `gpu-thermal`.
- Botón de encendido vía `rk805 pwrkey`; teclas de volumen `gpio-keys-vol`.

## Controles / mandos
- Un único dispositivo evdev **`r36s_Gamepad`** (driver `rocknix-singleadc-joypad`, nodo DT
  `odroidgo3-joypad`) + joystick `/dev/input/js0`: 17 teclas GPIO + 4 ADC (mux SARADC,
  `gpio3 PB3/PB0/PB5`), ejes `ABS_X/Y/RX/RY` con rango nominal **-1800..1800**, fuzz 32,
  flat 32, deadzone 64, `invert-absx/invert-absy`.
- **Mapa evdev verificado** (etiqueta física → código):

| Control | Código evdev | Notas |
|---|---|---|
| A | 305 `BTN_EAST` | layout Xbox: A derecha |
| B | 304 `BTN_SOUTH` | |
| X | 307 `BTN_NORTH` | |
| Y | 308 `BTN_WEST` | |
| L1 / R1 | 310 `BTN_TL` / 311 `BTN_TR` | |
| L2 / R2 | 312 `BTN_TL2` / 313 `BTN_TR2` | digitales (no analógicos) |
| Select / Start | 314 / 315 | |
| Fn | 316 `BTN_MODE` | hotkey / combo salida Fn+Start |
| L3 / R3 | 317 `BTN_THUMBL` / 318 `BTN_THUMBR` | stick click |
| D-pad | 544/545/546/547 | UP/DOWN/LEFT/RIGHT |

- Rangos observados al mover sticks a tope: X `-1334..1800`, Y `-1278..1607`,
  RX `-1740..1646`, RY `-1581..1307` (no siempre llega a ±1800 → calibrar/normalizar).
- El driver declara Force Feedback/rumble (`has rumble`, `rumble setup success`, `FF=107030000`);
  motores físicos por confirmar.
- Combo de salida usado por el agente gamepad: **Fn+Start**.
- Hotkeys de sistema en ROCKNIX: L1+START+SELECT salir, SELECT+START+Vol ± WiFi, etc.

## Puertos y conectividad
- **USB-C OTG** (datos; UDC `ff300000.usb`, `state=not attached` en reposo): usado como host con
  hub USB + Ethernet USB (QinHeng 10/100, `eth0` a 100 Mb/s, RTT consola↔PC ~1 ms).
  - Como gadget: configfs con NCM, ECM, RNDIS, MASS_STORAGE, F_FS; configs `cdc` y `mtp` en ROCKNIX.
  - `CONFIG_USB_CONFIGFS_F_HID` **no** está compilado en el kernel ROCKNIX oficial/nightly; el fork R36S-Dev lo habilita (`CONFIG_USB_CONFIGFS_F_HID=y`, `CONFIG_USB_F_HID=y`) y añade `/usr/bin/r36s-usb-hid` + `/usr/bin/r36s-pad-hid` para mando USB HID nativo (pendiente de build/flash/validación; ver `docs/guides/gamepad-usb-hid.md`).
- **USB-C de carga** (independiente del OTG; carga probada OK).
- **Jack 3.5 mm** (auriculares/mic).
- **WiFi**: sin chip interno; solo por dongle USB (ROCKNIX recomienda Realtek/Ralink; p.ej. RTL8188).
  No conectado en la sesión de pruebas (se usó Ethernet USB).
- **Bluetooth**: sin chip interno; solo por dongle USB (no probado).
- Sin salida HDMI/vídeo externo (no disponible en el hardware de la consola).
- LED de estado controlable por sysfs (`/sys/class/leds/blue::` en ROCKNIX).
- Botones volumen arriba/abajo y power.

## Software de referencia
- **ROCKNIX `20261201`** (oficial, rama `next`, build aarch64): kernel **Linux 7.1.2** PREEMPT
  aarch64, glibc 2.44, systemd, Sway + EmulationStation 16.0.0, RetroArch + 471 cores libretro,
  standalone (PPSSPP, DuckStation, Flycast, YabaSanshiro, Amiberry, ScummVM, GZDoom, OpenBOR,
  Drastic), PortMaster, **Moonlight Embedded 2.7.1** (config 640×480@60, H.264, 15 Mbps,
  `platform=sdl` software decode; binario sin `librockchip_mpp`), Python 3.14.7, PipeWire 1.6.8.
- **Imagen propia `20261221`** (fork `RocknixR36S`, base `next` 20-dic-2026, commit `b573023`):
  mismo kernel 7.1.2 + glibc 2.44/ES 16.0.0/RetroArch 471 cores/Moonlight 2.7.1/PortMaster,
  pero **KWin** en lugar de Sway (`kwin_wayland --drm --xwayland`, ~113 MB RSS) y lanzamiento de
  juegos vía `/usr/bin/es-run`; horneados overlay `r36s-panel4`, zram 512 MB lz4 y
  `/usr/bin/r36s-pad-agent`. Detalle y validación: `docs/scorecards/d2-image-propia-v1.md`.
  Ojo: en `next`, el arranque sin `FDT` explícito elige R33S por ADC; requiere
  `/usr/bin/device-switch r36s` o el `FDT` horneado en `extlinux.conf`.
- Ocupación RAM en reposo:
  - Oficial 20261201 (ES+Sway): ~300–330 MB usados de 981 MB; ES 163 MB RSS, Sway 52 MB,
    tailscaled 35 MB, smbd 16 MB, PipeWire/WirePlumber ~40 MB.
  - Imagen propia 20261221 (ES+KWin): 289 MB usados / 691 MB disponibles; ES 143 MB RSS,
    kwin_wayland 113 MB, systemd 18 MB, wireplumber 15 MB, pipewire-pulse 13 MB, pipewire 11 MB;
    tailscaled/smbd no residentes en top.
- **Arkos antiguo** (base de referencia): Ubuntu 19.10 armhf, glibc 2.30, kernel vendor 4.4,
  SDL2/ALSA/LÖVE; EOL.
- **Moonlight/Sunshine**: probado PC Windows 11 (i5-4590, GT 730, encoder libx264 software)
  → R36S; sesión 640×480@60, audio Opus 48 kHz, `moonlight` 41–55 % CPU (~0.5 núcleo A35),
  RSS 72–76 MB, temp 60→66 °C. Mando virtual Xbox 360 vía ViGEmBus en host.
- **Gamepad remoto propio** (`r36s-dev`): agente Rust evdev → UDP 32 B/125 Hz → receiver Windows
  con ViGEmBus (Xbox 360 virtual) o `--print`. Documentado en `docs/guides/gamepad-agent.md`.

## Resumen de valores medidos (ROCKNIX 20261201, esta unidad)
| Métrica | Valor |
|---|---|
| Kernel / userland | Linux 7.1.2 aarch64 / ROCKNIX 20261201 (glibc 2.44) |
| CPU disponible | 1008 / 1296 MHz (`ondemand`); temp ~60 °C reposo |
| GPU | Mali-G31, 560 MHz fijos, GLES 3.2 / Vulkan 1.3, glmark2 640×480 = 396 |
| RAM | 981 MiB; ~300–330 MB en uso con ES+Sway; zram 512 MB lz4 |
| Pantalla | 640×480 @ 59.936 Hz (también 75.03 / 50.02 Hz) |
| Red Ethernet USB | 100 Mb/s, RTT ~1 ms, 0 % pérdida |
| Moonlight (decode soft) | 41–55 % CPU, RSS 72–76 MB, 66 °C |
| Batería | 3.4 Ah diseño; **capacidad real medida ≈1.19 Ah / 4.33 Wh hasta 3.30 V (~36 %; gauge de % no fiable)**; carga 2 A máx., puerto carga OK |
| Almacenamiento | 32 GB SD sistema (vfat boot 2 GB + ext4 27 GB) + 2ª SD ROMs |
