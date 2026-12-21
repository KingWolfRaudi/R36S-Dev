# R36S-Dev

Biblioteca de desarrollo, herramientas y documentación para la consola **R36S** (Rockchip RK3326, ArkOS/distros mainline).

Repo en construcción. Estado y plan: ver documentación.

## Estructura

```
docs/hardware/      # hallazgos de hardware y bring-up (paneles, mandos, energía...)
assets/overlays/    # overlays/DTBO propios o verificados (con trazabilidad de origen)
```

## Documentación

- [Panel de la R36S con ROCKNIX — hallazgos de bring-up](docs/hardware/panel-r36s-rocknix.md): panel original desconocido tras morir la SD; overlay `r36s-panel4` (`mipi-panel.dtbo`) funcionando en R36S original.
- [D1/F0 — Scorecard ROCKNIX en R36S original](docs/scorecards/d1-rocknix-r36s.md): recon on-device (kernel 7.1.2, GPU Mali, CPU/thermal, RAM, input, audio, OTG, red, Moonlight/PortMaster/ES) y pruebas (zram, audio ruta HP, mando, streaming).
- [Guía Sunshine + Moonlight](docs/guides/sunshine-moonlight.md): instalación host Windows, emparejamiento, scripts ES y resultados de la sesión de prueba.
