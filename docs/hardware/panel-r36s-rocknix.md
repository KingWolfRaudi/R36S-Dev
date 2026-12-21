# Panel de la R36S con ROCKNIX — hallazgos de bring-up

Fecha: 2026-12-20
Unidad: **R36S original** (no clon). Panel exacto desconocido: la SD original de ArkOS murió (partición en raw) y con ella se perdió el DTB/config del panel.
Imagen probada: **ROCKNIX RK3326 `a`** — `ROCKNIX-RK3326.aarch64-20261201-a.img.gz` (release `20261202`), SHA256 verificado (`7da1c6719bac1e5441cc9c4530852266b379bb3238d2ac599829e72944ebe30c`).

## Síntoma

- Primer arranque con la imagen ROCKNIX RK3326 `a`: la consola arranca pero la **pantalla queda negra** (no es brick).
- En la partición de arranque `ROCKNIX` no existía `overlays/mipi-panel.dtbo`.

## Causa

ROCKNIX trae un panel por defecto en el DTB, y las variantes de panel de R36S (incluidos paneles nuevos de unidades 2024+) requieren un **DTBO overlay** en `overlays/mipi-panel.dtbo` de la partición de arranque `ROCKNIX`.

## Método de resolución (sin SSH)

Con la consola apagada y la SD de sistema (32 GB) en el lector del PC:

1. Abrir la partición `ROCKNIX` (FAT).
2. Copiar el candidato a `ROCKNIX/overlays/mipi-panel.dtbo` (crear `overlays` si no existe).
3. Expulsar, insertar SD en la consola, encender y observar.
4. Si no funciona: apagar, sacar SD y probar el siguiente candidato.

Candidatos: release `panel_overlays` de `stolen/r.nix-distribution`
(https://github.com/stolen/r.nix-distribution/releases/tag/panel_overlays), archivos `mipi-panel.dtbo.r36s-panel{1..4}` y `mipi-panel.dtbo.r36s_clone`.

## Resultados (R36S original, ROCKNIX 20261202)

| Candidato | Tamaño | SHA256 | Resultado |
|---|---|---|---|
| `r36s-panel1` | 1565 B | `c2005751c98cd505c686d65d18308ad1abe105a9bd86c6beef87b35a22938054` | Pantalla negra |
| `r36s-panel2` | 5745 B | `8d1dddc717f7b3aceeadc063209bf4f235092a37268e9549b7a92a5d848aa767` | Enciende con **rayas verticales** |
| `r36s-panel3` | 5773 B | `364921615dffcb772e33c6cfbe5af0d7079dbc9a22ca71a3fab0ab96e03b31a2` | Enciende con **rayas verticales** |
| **`r36s-panel4`** | **4865 B** | **`846ee139c96f0c121116234c63025b97cf3f4f947147e6761185ab965f4b77f3`** | **Funciona** (panel correcto) |
| `r36s_clone` | 1837 B | `cb5f6fd860c7fbb82e2bc6b07c7e1db197388dbe9df74bfde5c28c3b3be9e743` | No probado (para R36S clonados/K36) |

### Observaciones
- Pantalla negra con overlay incorrecto **no implica panel muerto**.
- Rayas verticales con `panel2`/`panel3` = secuencia de init/parámetros DSI incorrectos para este panel; no es fallo de hardware.
- El método por lector SD permite iterar sin SSH ni WiFi (útil con pantalla negra).

## Overlay que funciona

- Archivo: `mipi-panel.dtbo` (copia de `mipi-panel.dtbo.r36s-panel4`)
- Copia versionada en este repo: `assets/overlays/r36s-panel4/mipi-panel.dtbo`
  - SHA256: `846ee139c96f0c121116234c63025b97cf3f4f947147e6761185ab965f4b77f3`
  - Tamaño: 4865 bytes
- Origen: `https://github.com/stolen/r.nix-distribution/releases/download/panel_overlays/mipi-panel.dtbo.r36s-panel4`
- Destino en la SD: `/overlays/mipi-panel.dtbo` (partición `ROCKNIX`)
- Contenido (según strings del DTBO): overlay `/dsi@ff450000/panel@0` → `rocknix,generic-dsi`, RGB888, 4 lanes, MIPI clock 29000, 640×480; modo por defecto 60 fps y modos alternativos 50/75 fps incluidos en el DTBO.

## Reproducir

```powershell
# desde Windows con la SD de sistema montada (letra X:)
mkdir X:\overlays
copy assets\overlays\r36s-panel4\mipi-panel.dtbo X:\overlays\mipi-panel.dtbo
# expulsar, poner en la consola, arrancar
```

## Pendientes / a verificar
- Identificar el controlador exacto del panel (el DTBO es `generic-dsi`; no declara vendor).
- Probar modos 50/75 Hz del overlay y medir frame pacing/refresh real.
- Verificar que una actualización de ROCKNIX no pise `overlays/mipi-panel.dtbo`; respaldar el archivo.
- Confirmar si construcción propia (D2) debe hornear `overlays/mipi-panel.dtbo` en la imagen por defecto.
- Comparar comportamiento con ArcherOS `original` (su flasher/generador de overlay).
- Registrar aquí el siguiente bring-up: audio (RK817), mando (evdev/joystick), WiFi, SSH, métricas D1.
