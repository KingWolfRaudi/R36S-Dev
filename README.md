# R36S-Dev

Biblioteca de desarrollo, herramientas y documentación para la consola **R36S** (Rockchip RK3326, base **ROCKNIX** mainline).

## Estado

- **Fase A (en curso)**: workspace Rust con el agente gamepad (`r36s-pad-agent`), protocolo UDP v1 (`r36s-transport`), input/evdev (`r36s-input`) y receiver Windows con ViGEm (`r36s-pad-recv`).
- **D1 completado** sobre ROCKNIX 20261201: panel, SSH, GPU, audio, mando, zram, Moonlight+Sunshine, PortMaster, PS1/PSP, carga.
- **Fase B**: fork ROCKNIX (`KingWolfRaudi/RocknixR36S`) compilando en GitHub Actions; pendiente capa de personalización (panel4, zram, binarios propios).
- ArcherOS descartada.

## Estructura

```
crates/r36s-input/        # evdev -> PadState (keymap R36S->Xbox, calibración, Fn+Start)
crates/r36s-transport/    # protocolo UDP binario v1 (32 B, CRC16)
tools/pad-agent/          # daemon R36S (aarch64): evdev + EVIOCGRAB + UDP 125 Hz
host/pad-recv/            # receiver: Windows ViGEmBus (Xbox 360 virtual) o --print
packaging/systemd/        # unidad systemd del agente (modo dedicado)
docs/hardware/            # hallazgos de bring-up (panel, ...)
docs/guides/              # Sunshine+Moonlight, gamepad agent
docs/scorecards/          # resultados D1/F0
assets/overlays/          # DTBO verificados (panel r36s-panel4)
```

## Documentación

- [HARDWARE.md](HARDWARE.md): ficha técnica de la consola (SoC, GPU, RAM, pantalla, audio, energía, mandos, puertos, software y métricas medidas).
- [Panel de la R36S con ROCKNIX](docs/hardware/panel-r36s-rocknix.md): overlay `r36s-panel4` (`mipi-panel.dtbo`).
- [D1/F0 — Scorecard ROCKNIX en R36S original](docs/scorecards/d1-rocknix-r36s.md): recon on-device y pruebas (zram, audio ruta HP, mando, streaming).
- [Guía Sunshine + Moonlight](docs/guides/sunshine-moonlight.md): host Windows, emparejamiento, scripts ES, ViGEmBus.
- [Agente gamepad por red (UDP)](docs/guides/gamepad-agent.md): protocolo, keymap, build, uso y resultados de pruebas.

## Build rápido (WSL Ubuntu)

```bash
cargo test --workspace
cargo build --release --target aarch64-unknown-linux-gnu --bin r36s-pad-agent
cargo build --release --target aarch64-unknown-linux-gnu --bin r36s-pad-recv   # print mode
cargo build --release --target x86_64-pc-windows-gnu   --bin r36s-pad-recv    # Windows + ViGEm
```
Toolchains en WSL: `rustup target add aarch64-unknown-linux-gnu x86_64-pc-windows-gnu`,
`apt install gcc-aarch64-linux-gnu gcc-mingw-w64-x86-64` (linkers en `.cargo/config.toml`).
