# r36s-pad-agent + r36s-pad-recv — consola R36S como gamepad por red (UDP)

Estado: **MVP CERRADO (2026-12-21)** — probado de extremo a extremo con la consola física y
mando viGEm en Windows: 125 Hz estables, 0 pérdidas/errores, botones/ejes/triggers/L3/R3/
D-pad/Fn=Guide y salida Fn+Start verificados; firewall permitido; agente ~2 % CPU y 6.3 MB RSS.
Pendiente solo el push de los commits locales (credenciales) y, como extras opcionales,
WebSocket/descubrimiento y remapeo configurable.

**Vía USB HID nativa (Linux, plug-and-play):** implementada en `tools/pad-hid/` (`r36s-pad-hid`)
+ `distro/rocknix/files/r36s-usb-hid`, pendiente de build del kernel del fork
(`CONFIG_USB_CONFIGFS_F_HID=y`) y validación física en Ubuntu — ver
[`gamepad-usb-hid.md`](gamepad-usb-hid.md). Incluye Ethernet real directo con adaptadores y
backend `uinput` Linux en `r36s-pad-recv`.

## Componentes

```
crates/r36s-input/       evdev -> PadState (keymap R36S->Xbox 360, calibración ejes, combo Fn+Start)
crates/r36s-transport/   protocolo UDP binario v1 (32 bytes, CRC16/CCITT-FALSE)
tools/pad-agent/         daemon R36S (aarch64): lee /dev/input/eventN, EVIOCGRAB, envia 125 Hz
host/pad-recv/           receiver (Windows: ViGEmBus -> Xbox 360 virtual; --print en cualquier SO)
packaging/systemd/       r36s-pad-agent.service (NO habilitar junto a ES; modo dedicado)
```

## Protocolo v1 (32 bytes, little-endian)

| offset | size | campo |
|---|---|---|
| 0 | 4 | magic `R36P` |
| 4 | 1 | versión = 1 |
| 5 | 1 | tipo = 1 (state) |
| 6 | 2 | `seq` u16 (wrap) |
| 8 | 4 | `timestamp_ms` u32 (ms desde arranque del agente) |
| 12 | 2 | botones u16 (layout Xbox 360 / ViGEm `XButtons`) |
| 14 | 1 | trigger izquierdo 0..255 (L2 digital) |
| 15 | 1 | trigger derecho 0..255 (R2 digital) |
| 16..24 | 8 | `lx, ly, rx, ry` i16 |
| 24 | 1 | batería % (0..100, 255 = ?) |
| 25 | 1 | flags (bit0 = EVIOCGRAB activo) |
| 26 | 2 | reservado 0 |
| 28 | 2 | CRC16/CCITT-FALSE de bytes 0..28 |
| 30 | 2 | reservado 0 |

Puerto UDP por defecto: **47999**. Cola de salida 0; el receiver descarta paquetes inválidos
(magic/versión/tipo/longitud/CRC/reservados) y aplica **watchdog 1000 ms** → estado neutro
(los botones nunca se quedan pegados si se cae el enlace).

## Keymap (físico R36S → Xbox 360)

| R36S (label) | código evdev | botón Xbox / ViGEm |
|---|---|---|
| A | 305 BTN_EAST | A (0x1000) |
| B | 304 BTN_SOUTH | B (0x2000) |
| X | 307 BTN_NORTH | X (0x4000) |
| Y | 308 BTN_WEST | Y (0x8000) |
| L1 / R1 | 310 / 311 | LB / RB |
| L2 / R2 | 312 / 313 | LT / RT (digital 0/255) |
| Select / Start | 314 / 315 | Back / Start |
| L3 / R3 | 317 / 318 | LThumb / RThumb |
| D-pad | 544..547 | D-pad |
| Fn | 316 BTN_MODE | **Guide** (0x0400) en el host; Fn+Start = salir del agente |

Ejes: **ABS_X=0, ABS_Y=1 (stick izquierdo), ABS_RX=3, ABS_RY=4 (stick derecho)** — códigos
estándar de Linux (`ABS_Z=2` no se usa); nominal ±1800. `AxisConfig` por defecto: deadzone 64,
raw_max 1800, invert_y/invert_ry=true (evdev Y abajo-positivo → XInput arriba-positivo),
rescalado tras deadzone. Flags CLI: `--deadzone`, `--raw-max`, `--no-invert-y`.

> Corrección 2026-12-21: la primera versión usaba ABS_RX=2/ABS_RY=3 por error; con eso el
> stick derecho quedaba cruzado (horizontal aparecía como Y invertida y la vertical se perdía).
> Verificado con captura `--print` real y corregido; test de regresión
> `axis_code_values_match_linux_abi`.

## Compilar (WSL Ubuntu)

Requisitos: `rustup` (stable), `gcc-aarch64-linux-gnu`, `gcc-mingw-w64-x86-64`, targets
`aarch64-unknown-linux-gnu` y `x86_64-pc-windows-gnu` (ya configurados en `.cargo/config.toml`).

```bash
cargo test --workspace
cargo build --release --target aarch64-unknown-linux-gnu --bin r36s-pad-agent
cargo build --release --target aarch64-unknown-linux-gnu --bin r36s-pad-recv   # print mode para la consola
cargo build --release --target x86_64-pc-windows-gnu   --bin r36s-pad-recv    # Windows + ViGEm
```

Tamaños: agente 660 KB; receiver Windows 558 KB; receiver aarch64 595 KB (todos stripped).

## Uso

### Host Windows (receiver)
```powershell
# crea el mando virtual Xbox 360 via ViGEmBus y lo actualiza con los paquetes UDP
.\r36s-pad-recv.exe                 # escucha 0.0.0.0:47999
# solo diagnostico (sin mando virtual):
.\r36s-pad-recv.exe --print
# salida limpia tras N segundos:
.\r36s-pad-recv.exe --duration 30
```

### Host Linux (receiver con uinput)
```bash
sudo ./r36s-pad-recv                # /dev/uinput → "R36S Virtual Gamepad" (IDs Xbox 360)
./r36s-pad-recv --print             # solo diagnostico, sin permisos de uinput
```
Si no se ejecuta como root, dar acceso a `/dev/uinput` con una regla udev/grupo `input`
(ver [`gamepad-usb-hid.md`](gamepad-usb-hid.md) §3.2).
Firewall: Windows Defender (perfil Público) **bloquea UDP 47999 entrante** hasta permitir
`r36s-pad-recv.exe` (aparece aviso de Seguridad de Windows al primer uso) o crear regla:
`New-NetFirewallRule -DisplayName "r36s-pad-recv" -Direction Inbound -Program "C:\ruta\r36s-pad-recv.exe" -Protocol UDP -LocalPort 47999 -Action Allow -Profile Any`

### Consola (agente)
```sh
/storage/.local/bin/r36s-pad-agent --host 192.168.10.1 --rate 125
# opciones: --port 47999 --device /dev/input/event3 --no-grab --deadzone 64 --raw-max 1800 --no-invert-y
```
- Por defecto hace **EVIOCGRAB** (modo dedicado: ES deja de recibir input).
- Sale con **Fn+Start**, Ctrl-C o SIGTERM; al salir envía estado neutro y libera el grab.
- Log cada 5 s a stderr con paquetes, tasa real, errores, batería y estado de grab.

### Servicio systemd (opcional, modo dedicado)
```sh
mkdir -p /storage/.config/system.d
cp r36s-pad-agent.service /storage/.config/system.d/
# editar /storage/.config/r36s-pad-agent.conf si el host no es 192.168.10.1
ln -sf ../r36s-pad-agent.service /storage/.config/system.d/multi-user.target.wants/r36s-pad-agent.service
systemctl daemon-reload
systemctl start r36s-pad-agent
```
**No habilitar junto a EmulationStation** salvo que se quiera arrancar la consola en modo pad.

## Resultados de pruebas (2026-12-21, usuario ausente)

- `cargo test --workspace`: **18 tests OK** (10 r36s-input, 8 r36s-transport).
- **Loopback en consola** (agente -> `127.0.0.1:47999` -> `r36s-pad-recv --print`):
  625 paquetes en 5 s = **125.0 Hz**, `bad=0`, `lost=0`, `batt=90%`, `t` incrementando 8 ms,
  watchdog -> neutro a los 1000 ms al cortar. `errors=0` en el agente.
- **Receiver Windows en modo ViGEm** (`--bind 127.0.0.1 --duration 6`, sin paquetes):
  conecta a ViGEmBus, crea "Controlador de Xbox 360 para Windows" (`USB\VID_045E&PID_028E\01`,
  presente), 0 errores de update, y al salir lo desenchufa limpiamente.
- **Captura real en PC (`--print`, 78 s, sin grab)**: stick izq → `lx` ± y `ly` ± (arriba = +ly);
  stick der → horizontal caía en `ry` (bug ABS_RX/RY) y vertical se perdía; A/B/X/Y → 0x1000/
  0x2000/0x4000/0x8000; L1/R1 → 0x0100/0x0200; L2/R2 → lt/rt 255; Select → 0x0020; Start →
  0x0010; L3/R3 → 0x0040/0x0080; D-pad → 0x0001/2/4/8; Fn solo → sin cambio (antes).
  Total 8498 paquetes, `bad=0 lost=0`.
- **Verificación física final tras el arreglo** (captura `--print` real, 53 s, `total=6674 bad=0 lost=0`):
  - Stick derecho: derecha → `rx` + (hasta +24764), izquierda → `-rx` (-26028), arriba → `ry` +
    (+28690), abajo → `-ry` (-24329). Ejes X/Y separados y en sentido XInput correcto.
  - L3 → `btn=0x0040`; R3 → `btn=0x0080`.
  - Fn+Start físico → `btn=0x0410` (Start 0x0010 + Guide 0x0400) y el agente **se detiene**
    (los paquetes cesan; receiver marca `timeout -> neutral`, total congelado en 6674).
  - `joy.cpl` (vista DirectInput) no pinta bien Guide/L3/R3 en algunos casos; los bits llegan
    al host y los juegos XInput los reciben.
- **Tras el arreglo**: `cargo test --workspace` 18 tests OK (10 input + 8 transport);
  simulación uinput: Fn solo → `btn=0x0400` (Guide), Start+Fn → `0x0410` y el agente sale rc=0.
  Agente aarch64 reconstruido y redesplegado en consola (`/storage/.local/bin/r36s-pad-agent`).
- **Integración completa con gamepad virtual uinput** (`scripts/sim_gamepad.py` en la consola,
  sin intervención física; resultado previo al arreglo de ejes): crea `/dev/input/event4`
  (`r36s_Gamepad_sim`), agente con `grab=true` + receiver `--print` en loopback. Resultado (238
  paquetes en ~2 s, `bad=0 lost=0`):
  - `A (305)` → `btn=0x1000` (Xbox A)
  - `L2/R2 (312/313)` → `lt=255 rt=255`
  - `ABS_X=1800` → `lx=32767`; `ABS_Y=1800` → `ly=-32767` (invertido);
    `ABS_RX=-1800` → `rx=-32767`; `ABS_RY=-900` → `ry=15779` (invertido y rescalado)
  - release → todo a 0
  - `Start (315)` → `btn=0x0010`; luego `Fn (316)` con Start pulsado → **el agente sale con
    código 0 (combo Fn+Start)**, envía neutro (`flags` pasa a 0x00) y el receiver marca watchdog
    `timeout (1000 ms) -> neutral state`.
  - `flags=0x01` durante todo el modo grab; ES sigue vivo tras la prueba.
- **Receiver Windows (`--print`) con paquetes UDP locales** (Python → 127.0.0.1:47999): decodifica
  y muestra cambios de estado (`btn=0x1000`, `lt=255 lx=32767 ly=-32767`), `bad=0 lost=0`.
- **Consola -> PC por Ethernet (firewall permitido por el usuario)**: verificado extremo a extremo.
  - `--print` (puerto 47999): `link up from 192.168.10.15`, `total=874 bad=0 lost=0`, watchdog
    `timeout (1000 ms) -> neutral state` al terminar; agente `sent=625 rate=125.0Hz errors=0 battery=92%`.
  - Modo ViGEm (puerto 48001): mando virtual `USB\VID_045E&PID_028E\01` presente durante la sesión,
    `total=998 bad=0 lost=0 upd_err=0 link=up src=192.168.10.15`, y desenchufado limpiamente al salir.
- **Push a GitHub**: pendiente de que el usuario pulse *Push origin* en GitHub Desktop (el CLI usa
  la credencial de `Hugin-Devs`; GitHub Desktop está autenticado como `KingWolfRaudi`).
- **USB HID nativo (Linux)**: `r36s-pad-hid` + `r36s-usb-hid` implementados; falta build del fork con `CONFIG_USB_CONFIGFS_F_HID=y`, actualizar la consola y validar en Ubuntu (`gamepad-usb-hid.md`).
- **Pendiente (requiere usuario)**:
  1. Probar botones/ejes con el mando virtual de nuevo (`uinput` Linux) y probar el HID directo.
  2. Empujar el fork y lanzar Actions Build RK3326 + Release OTA (credencial actual sin permiso).
  3. Probar Ethernet real directo con adaptadores y medir latencia extremo a extremo.
