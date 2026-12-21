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
