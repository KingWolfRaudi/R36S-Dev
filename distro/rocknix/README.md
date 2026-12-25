# Capa de personalización de ROCKNIX (fork `KingWolfRaudi/RocknixR36S`)

Objetivo: hornear en la imagen propia lo que hoy aplicamos a mano en la SD, sin romper
emulación/PortMaster/Moonlight.

## Cambios preparados (aplicar con `apply-customizations.sh`)

1. **zram por defecto (512 MB, lz4)**
   - `projects/ROCKNIX/devices/RK3326/options`: `ZRAM_SWAP_SIZE="0"` → `"512"`.
   - El build genera `/etc/swap.conf` con `ZRAM_SIZE="512"` y `ZRAM_ALGO="lz4"` (ya estaba lz4)
     vía `projects/ROCKNIX/packages/sysutils/util-linux/package.mk`; `rocknix-memory-manager.service`
     lo aplica al arrancar. Equivale a lo probado on-device con `rocknix-memory-manager --zram-size 512 --zram-algo lz4`.
2. **DTB R36S por defecto en `extlinux.conf`** (hallazgo post-flash 2026-12-22):
   - En la imagen `next` sin `FDT` explícito, el script de arranque de U-Boot (`a_boot.ini`) usa
     detección por ADC: en esta R36S original el valor cae en el rango de **R33S** y arranca con
     `Game Console R33S` (`r33s_joypad`, sin sticks analógicos correctos), no con R36S.
   - Solución: añadir `FDT /rk3326-gameconsole-r36s.dtb` a
     `projects/ROCKNIX/devices/RK3326/packages/u-boot/config/extlinux/extlinux.conf` (el script lo
     inserta tras `FDTDIR /`) y/o ejecutar en la consola `/usr/bin/device-switch r36s` + reboot
     (escribe el `FDT` en `/flash/extlinux/extlinux.conf` y `/flash/device.name`).
3. **Overlay de panel R36S (r36s-panel4) horneado**
   - Se copia `assets/overlays/r36s-panel4/mipi-panel.dtbo` a
     `projects/ROCKNIX/devices/RK3326/filesystem/usr/share/bootloader/overlays/mipi-panel.dtbo`.
   - `scripts/image` copia `devices/RK3326/filesystem/*` al rootfs; el `bootloader/update.sh` de RK3326
     copia `$SYSTEM_ROOT/usr/share/bootloader/overlays/*` → `/flash/overlays/` (verificado en el árbol
     de fuentes); `extlinux.conf` de RK3326 ya declara `FDTOVERLAYS /overlays/mipi-panel.dtbo`.
   - Nota: al ser una imagen enfocada a R36S, el overlay va para todo RK3326; no afecta a esta unidad.
3. **Binario `r36s-pad-agent` preinstalado (opcional)**
   - Si se pasa la ruta del binario aarch64 a `apply-customizations.sh`, se copia a
     `projects/ROCKNIX/devices/RK3326/filesystem/usr/bin/r36s-pad-agent` (dentro del squashfs RO).
   - No se habilita servicio por defecto (modo dedicado entraría en conflicto con ES).
     Para usarlo: `/usr/bin/r36s-pad-agent --host <IP>` o crear unidad apuntando a `/usr/bin/...`.
4. **Updater OTA propio**: se hornea `files/rocknix-update` en
   `devices/RK3326/filesystem/usr/bin/rocknix-update` (sustituye al de upstream) y se añade
   `files/release-r36s.yml` como `.github/workflows/release-r36s.yml` en el fork.
   - Las actualizaciones se buscan **solo** en GitHub Releases de `KingWolfRaudi/RocknixR36S`
     (assets `ROCKNIX-RK3326.aarch64-<YYYYMMDD>.tar` + `.sha256`); se acabó el aviso de
     `update.rocknix.org`. Detalle y pruebas en `docs/guides/ota-updates.md`.
   - El workflow `Release R36S update` se dispara al completar `Build` (o a mano con `run_id`)
     y publica el `.tar` + `.sha256` como release.
5. **Defaults de idioma y zona horaria**: en `projects/ROCKNIX/packages/rocknix/config/system/configs/system.cfg`
   se cambia `system.language=en_US` → **`es_ES`** y `system.timezone=America/New_York` → **`America/Caracas`**.
   Al primer arranque (o tras update en instalación limpia) `post-update` copia `/usr/config/system/` a
   `/storage/.config/system/`; en instalaciones existentes se respeta la config del usuario.
   También se activa **`ssh.enabled=1`** por defecto (en builds `nightly`/oficiales upstream SSH viene
   apagado; en la imagen 20261223 hubo que activarlo a mano en ES → `NETWORK SERVICES → ENABLE SSH`).
   Nota de seguridad: usuario `root` / password `rocknix`; cambiar con `passwd` o usar clave SSH.
6. **No se toca**: `Playback Mux` (default HP ya es el correcto en esta unidad), Moonlight,
   PortMaster, RetroArch, ES, red. `ZRAM_COMPRESSION_ALGO="lz4"` ya estaba.

## Uso

```bash
# desde la raíz de R36S-Dev, sobre un clone de tu fork en rama next
distro/rocknix/apply-customizations.sh /ruta/a/RocknixR36S [ruta/al/r36s-pad-agent-aarch64]
cd /ruta/a/RocknixR36S && git diff && git status
```

El script es idempotente (sed + cp). Revisar el diff, commitear y push al fork; luego
`Actions → Build → Run workflow` marcando `RK3326`.

## Pendiente / ideas siguientes

- [x] Añadir `CONFIG_USB_CONFIGFS_F_HID=y` al kernel y daemon `r36s-pad-hid` + lanzador `r36s-usb-hid` (HID gadget nativo para Linux; commit local en el fork pendiente de push/build/validación — ver `docs/guides/gamepad-usb-hid.md`).
- OPP/OC CPU (1416/1512), GPU (600/650), RAM (786 MHz) — patch de DTB/OPP inspirado en aArkOS
  (con validación y rollback); no incluir sin medir temperaturas/estabilidad.
- Valorar quitar/opcional `tailscaled`/`smbd` por defecto (~50 MB RSS en reposo).
- Empaquetar `r36s-pad-recv` Windows y `r36s-pad-agent` como artifacts/releases del repo.
- **Push pendiente**: la credencial de git del PC es de `Hugin-Devs`; para subir commits a
  `KingWolfRaudi/*` hay que autenticar esa cuenta (PAT) o cambiar credencial.
