# Guía — Sunshine (host Windows) + Moonlight (cliente R36S)

Fecha: 2026-12-20
Probado con: R36S original + ROCKNIX 20261201 ↔ PC Windows 11 IoT LTSC (i5-4590, GT 730).

## 1. Host: Sunshine en Windows

- Versión probada: **v2026.914.233613** (repo `SunshineStream/Sunshine`).
- Instalador: `Sunshine-Windows-AMD64-installer.msi` (~32 MB):
  `https://github.com/SunshineStream/Sunshine/releases/download/v2026.914.233613/Sunshine-Windows-AMD64-installer.msi`
- Instalación silenciosa con elevación (UAC):
  `msiexec /i Sunshine-Windows-AMD64-installer.msi /qn /norestart /l*v install.log`
- Instala y arranca el servicio **`SunshineService`**; web UI en **https://localhost:47990** (puertos 47984/47989/47990/48010).
- Reglas de firewall: el instalador crea reglas entrantes "Sunshine" (perfil Any).

### Credenciales web
`--creds` debe ejecutarse **elevado** (escribe `C:\Program Files\Sunshine\config\sunshine_state.json`):

```powershell
# PowerShell como administrador
Stop-Service SunshineService -Force
& 'C:\Program Files\Sunshine\sunshine.exe' --creds <usuario> <password>
Start-Service SunshineService
```

Credenciales de prueba usadas: usuario `aegir`, password temporal `r36s-sunshine` (cambiar).

### API de emparejamiento (v2026)
- Listar solicitudes pendientes: `GET /api/pin` (Basic auth con credenciales web) → `{"pairings":[{"address":"192.168.10.15","id":"<32hex>","name":"roth"}]}`.
- Aceptar PIN: `POST /api/pin` con `Content-Type: application/json` y body:
  `{"pairing_id":"<id>","pin":"<4dígitos>","name":"R36S"}` → `{"status":true}`.
- La petición POST espera a que Moonlight complete el handshake (hasta `ping_timeout`).
- Nota: pasar el JSON a `curl.exe` desde PowerShell 5 con `-d` rompe las comillas → usar `--data-binary @archivo.json`.

### Encoder / limitaciones observadas (GT 730)
- Sunshine detecta solo **libx264 [software]** (no NVENC en esta GPU/driver): para 640×480@60 va sobrado.
- Captura del escritorio a 1366×768@59.79 Hz (reescala al cliente).
- Sin `ViGEmBus` Sunshine avisa: `ViGEmBus is not installed or running...` → no habrá gamepad virtual hasta instalarlo.

## 2. Cliente: Moonlight en la R36S (ROCKNIX)

- `moonlight-embedded 2.7.1-master-7754442` ya viene en ROCKNIX (`/usr/bin/moonlight`).
- Config: `/storage/.config/moonlight/moonlight.conf` (por defecto en ROCKNIX):
  `width=640`, `height=480`, `fps=60`, `bitrate=15000`, `codec=h264`, `platform=sdl`, `quitappafter=true`.
  - **`platform=sdl`** = decode por software (el binario no enlaza `librockchip_mpp`; no hay `platform=rk` en este build).
- Claves/certificado del cliente tras emparejar: `/storage/.cache/moonlight/` (`client.p12`, `client.pem`, `key.pem`, `uniqueid.dat`).
- Emparejar: `moonlight pair 192.168.10.1` → imprime PIN de 4 dígitos; aceptar en host (API/UI).
- **Tras reflashear la SD hay que volver a emparejar**: `/storage` es nuevo y se pierden
  `/storage/.cache/moonlight/*`; `moonlight list` responde `You must pair with the PC first` y
  ES muestra error 255 (no es fallo de KWin/`es-run`). Rehacer `pair` + `POST /api/pin`.
  Backup de claves cliente: `/storage/.cache/moonlight/` (`client.p12`, `client.pem`, `key.pem`, `uniqueid.dat`).
- Listar apps: `moonlight list 192.168.10.1` → `Steam Big Picture`, `Desktop`.

### Lanzar desde EmulationStation
ROCKNIX define el sistema `moonlight`: ejecuta `/bin/sh %ROM%` para cada `.sh` en `/storage/roms/moonlight/`. Scripts creados:

```sh
#!/bin/sh
export SDL_VIDEODRIVER=wayland
export SDL_AUDIODRIVER=pulseaudio
export XDG_CONFIG_HOME=/storage/.config
exec /usr/bin/moonlight stream -app "Desktop" 192.168.10.1
```
- `Desktop.sh` y `Steam Big Picture.sh`.
- Sintaxis CLI: `moonlight stream -app "<Nombre>" <host>` (la app va con `-app`; pasarla como posición da `Too many options`).
- Config se autocargan desde `$HOME/.config/moonlight/moonlight.conf` (`HOME=/storage`).

### Lanzamiento por SSH (solo para diagnóstico)
```sh
export XDG_RUNTIME_DIR=/var/run/0-runtime-dir WAYLAND_DISPLAY=wayland-1 \
       SDL_VIDEODRIVER=wayland SDL_AUDIODRIVER=pulseaudio \
       HOME=/storage XDG_CONFIG_HOME=/storage/.config
timeout 24 moonlight stream -app Desktop 192.168.10.1
```
- **Ojo**: lanzado por SSH con ES arrancado, la sesión se establece (Sunshine ve `CLIENT CONNECTED`) pero **la pantalla se queda oscura y no se oye audio en consola** (la ventana de ES queda encima y no se libera la salida). La vía que funciona es **lanzar desde ES** (scripts `.sh` del sistema moonlight) → vídeo a pantalla completa y audio OK, y sale limpio con el combo de Moonlight.
- El test por SSH solo sirve para medir CPU/RSS del proceso o si se para ES antes.

## 3. Resultado de la prueba (2026-12-20)

- Host: `New streaming session started`, `CLIENT CONNECTED`, captura 1366×768 @ 59.79 fps, audio virtual S24/48 kHz → Opus 48 kHz estéreo 512 kbps, `CLIENT DISCONNECTED` al matar el cliente.
- Consola: proceso `moonlight` **41–55 % CPU** (≈0.5 de un núcleo A35), **RSS 72–76 MB**; temperatura SoC 60 → **66 °C**; `MemAvailable` ~648 MB. Decode software suficiente a 640×480@60 en esta prueba.
- ES+Sway siguen residentes mientras Moonlight corre (ES ~19 % CPU/163 MB): oportunidad de recorte si se integra el streaming como app propia.
- Conexión: Ethernet USB 100 Mb/s, RTT ~1 ms.

## 4. Gamepad virtual (ViGEmBus) y estado

- Instalado **ViGEmBus 1.22.0** con `winget`: `winget install --id ViGEm.ViGEmBus -e --silent` (el ID correcto es `ViGEm.ViGEmBus`; `Nefarius.ViGEmBus` no existe en winget). El instalador directo con `/S` falló (`0xE0000001`); winget sí funcionó.
- Servicio `ViGEmBus` = Running (driver kernel `ViGEmBus.sys`), `SunshineService` reiniciado.
- Con sesión Moonlight desde ES: Sunshine loguea `Gamepad 0 will be Xbox 360 controller (default)` y aparece el dispositivo virtual `USB\VID_045E&PID_028E\01` ("Controlador de Xbox 360 para Windows", presente).
- Ojo al probar en `joy.cpl`: este PC ya tenía un mando virtual de **Parsec** (`USB\VID_045E&PID_028E\0FC5063`, Parsec Virtual USB Adapter). El de ViGEm es el otro (`...\01`).
- **Confirmado por el usuario**: desde ES se ve el Desktop a pantalla completa, **se oye el audio del PC en la consola** (altavoz, ruta HP del códec) y la sesión sale limpia.

## 5. Pendiente / mejoras
- Opcional: build de `moonlight-embedded` con `platform=rk` (MPP) o decode V4L2 hantro para bajar del ~0.5 núcleo actual; ajustar resolución del escritorio del host a 640×480 si se quiere 1:1.
- Añadir más apps/atajos ES (p. ej. apps de Sunshine para lanzar juegos directamente) y valorar ocultar ES/Sway durante el stream para liberar ~215 MB RSS.
