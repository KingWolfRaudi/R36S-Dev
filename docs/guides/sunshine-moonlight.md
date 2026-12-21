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

### Prueba directa por SSH (entorno de ES)
```sh
export XDG_RUNTIME_DIR=/var/run/0-runtime-dir WAYLAND_DISPLAY=wayland-1 \
       SDL_VIDEODRIVER=wayland SDL_AUDIODRIVER=pulseaudio \
       HOME=/storage XDG_CONFIG_HOME=/storage/.config
timeout 24 moonlight stream -app Desktop 192.168.10.1
```

## 3. Resultado de la prueba (2026-12-20)

- Host: `New streaming session started`, `CLIENT CONNECTED`, captura 1366×768 @ 59.79 fps, audio virtual S24/48 kHz → Opus 48 kHz estéreo 512 kbps, `CLIENT DISCONNECTED` al matar el cliente.
- Consola: proceso `moonlight` **41–55 % CPU** (≈0.5 de un núcleo A35), **RSS 72–76 MB**; temperatura SoC 60 → **66 °C**; `MemAvailable` ~648 MB. Decode software suficiente a 640×480@60 en esta prueba.
- ES+Sway siguen residentes mientras Moonlight corre (ES ~19 % CPU/163 MB): oportunidad de recorte si se integra el streaming como app propia.
- Conexión: Ethernet USB 100 Mb/s, RTT ~1 ms.

## 4. Pendiente
- `ViGEmBus` (v1.22.0) no instaló en modo silencioso (`/S` devolvió `0xE0000001`; winget sin paquete): probar instalador interactivo con UAC. Necesario para que el mando de la R36S llegue al PC como Xbox 360 virtual.
- Verificar audio de la sesión en consola (el altavoz de esta unidad usa la ruta `HP` del códec; ver scorecard D1).
- Opcional: build de `moonlight-embedded` con `platform=rk` (MPP) o decode V4L2 hantro para bajar CPU; ajustar resolución de escritorio del host a 640×480 si se quiere 1:1.
