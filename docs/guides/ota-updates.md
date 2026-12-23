# Actualizaciones OTA propias (GitHub Releases del fork)

Objetivo: que EmulationStation/`rocknix-update` busque actualizaciones **solo en nuestras releases**
(`KingWolfRaudi/RocknixR36S`) y nunca en `update.rocknix.org` (upstream). Así la base se actualiza
en el fork (merge de upstream `next` + rebuild) y los dispositivos reciben OTA `.tar` por su cuenta.

## Piezas
1. **Updater propio**: `distro/rocknix/files/rocknix-update` → se hornea en `/usr/bin/rocknix-update`
   (sustituye al de upstream vía `devices/RK3326/filesystem/`).
   - Interfaz compatible con ES:
     - `rocknix-update check` → imprime versión disponible (YYYYMMDD) y sale 0 si `latest > OS_VERSION`; si no, `No update available.` y sale 1.
     - `rocknix-update update` (o sin args) → descarga `ROCKNIX-RK3326.aarch64-<ver>.tar` + `.sha256` a `/storage/.update/`, verifica SHA-256, exige ≥2 GB libres y pide reinicio.
     - `rocknix-update releases` → lista versiones disponibles (orden descendente).
     - `rocknix-update YYYYMMDD` → fuerza una versión concreta.
   - Fuente: GitHub API `https://api.github.com/repos/KingWolfRaudi/RocknixR36S/releases?per_page=30`
     (público, sin token). Elige la release publicada (no draft) con assets
     `ROCKNIX-RK3326.aarch64-<8 dígitos>.tar` + `.tar.sha256`; mayor versión gana.
   - Requiere `python3` (incluido en ROCKNIX) para parsear JSON; `curl` para descarga.
   - Al reiniciar, el `init` de ROCKNIX aplica `/storage/.update/*.tar` (KERNEL/SYSTEM) con sus MD5.
2. **Workflow de publicación**: `distro/rocknix/files/release-r36s.yml` → `.github/workflows/release-r36s.yml` en el fork.
   - `on: workflow_run [Build] completed` (o `workflow_dispatch` con `run_id`).
   - Descarga el artifact `ROCKNIX-update-RK3326-*` del run del Build, extrae la versión del nombre y publica una GitHub Release
     (`r36s-ota-<ver>-run<id>`) con el `.tar` y su `.sha256` (`GITHUB_TOKEN` con `contents: write`).
   - Nota: el artefacto `.tar` (~1.4 GB) cabe en GitHub Releases (<2 GB por archivo); la imagen SD (2.65 GB) no, sigue en Actions artifacts.

## Flujo de mantenimiento
1. En el fork: `git fetch upstream && git merge upstream/next`, resolver conflictos manteniendo la capa (o re-ejecutar `apply-customizations.sh`).
2. Push a `next` → Actions → Build → Run workflow (solo `RK3326`).
3. Al terminar Build con éxito, `Release R36S update` publica la release OTA automáticamente.
4. En la consola (imagen con updater propio): ES → Ajustes → Actualizaciones (o `rocknix-update update`) descarga la nueva versión; reiniciar aplica la OTA.
5. Para una SD nueva/imagen completa: descargar `ROCKNIX-image-RK3326-<fecha>` del run y flashear (recordar re-emparejar Moonlight si se formatea /storage).

## Pruebas realizadas (2026-12-22, sobre la consola, script en /tmp con overrides de test)
- `check` con JSON mock (release 20261231) → `20261231`, rc=0.
- `releases` mock → `20261231` / `20261220`.
- `check` real contra GitHub → `No update available.` (aún no hay releases), rc=1.
- `update` mock con HTTP local → descarga tar+sha, **SHA-256 OK**, mensaje de reinicio.
- SHA-256 incorrecto → falla y borra archivos descargados; versión inexistente → error claro.
- **Release real (2026-12-23)**: `Release R36S update` run `51216997401` (workflow_dispatch con `run_id=50868627058`)
  → **success**; publicada release `r36s-ota-20261221-run50868627058` (no draft, latest) con assets
  `ROCKNIX-RK3326.aarch64-20261221.tar` (1417 MB) + `.sha256`.
- `rocknix-update releases` en consola contra GitHub real → `20261221`; `check` con OS actual `20261221`
  → `No update available.` (correcto: igual no es actualización).
- **Pendiente**: Build nuevo (con updater propio horneado) → release automática vía `workflow_run`
  → reflashear imagen → probar OTA completa desde ES (detecta versión mayor, descarga, verifica SHA,
  reinicia y aplica). La SD actual aún tiene el `/usr/bin/rocknix-update` de upstream en squashfs RO
  (PATH de ES = `/usr/bin:/usr/sbin`), así que el aviso de upstream seguirá ahí hasta el reflash.
