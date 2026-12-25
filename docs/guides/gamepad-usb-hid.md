# R36S como mando USB HID en Linux (Ubuntu) — con Ethernet real como alternativa

Estado (2026-12-25): **implementación lista, pendiente de build del kernel del fork y validación física**
(`r36s-pad-hid` + `r36s-usb-hid` compilan y sus tests pasan; falta actualizar la imagen de la
R36S con `CONFIG_USB_CONFIGFS_F_HID=y` y probar con la laptop Ubuntu).

## 1. Resumen de la solución

| Vía | Qué ve Ubuntu | Software en Ubuntu | Kernel en consola | Estado |
|---|---|---|---|---|
| **USB-C directo → HID gadget** | Mando HID estándar (`hid-generic` → `/dev/input/eventX` + `jsX`) | Ninguno (plug-and-play a nivel de kernel) | `CONFIG_USB_CONFIGFS_F_HID=y` + `usb_f_hid` | Implementado; pendiente build/flash/prueba |
| **Ethernet real con adaptadores** | Red directa + mando virtual `uinput` | `r36s-pad-recv` (backend `uinput` nuevo) | Sin cambios (OTG como host) | Implementado en código; pendiente prueba directa |
| **USB gadget de red + UDP** | Adaptador de red USB + mando virtual `uinput` | `r36s-pad-recv` | Sin cambios (NCM/ECM/RNDIS ya presentes) | Alternativa sin rebuild; no plug-and-play |

Notas clave:

- La R36S tiene **un solo puerto OTG de datos** (el otro USB-C es solo carga): no se puede usar a
  la vez como host (hub/Ethernet) y como dispositivo (HID o red USB). Para sesiones largas, cargar
  por el USB-C de carga mientras el OTG va a la laptop.
- El mando HID aparece en Linux como **gamepad HID genérico**: el kernel lo reconoce
  automáticamente, pero si un juego SDL2/Steam pide un mapeo concreto habrá que validarlo o
  añadir un mapeo SDL/Steam Input.
- Batería real medida: ~1.19 Ah útiles (~1.4 h a 0.85 A); el modo mando con ES en reposo consume
  ~0.73–0.77 A. Cargar por el puerto dedicado para sesiones largas.

## 2. USB HID gadget (vía principal)

### 2.1 Qué incluye la imagen del fork

En el fork `KingWolfRaudi/RocknixR36S` (rama `next`, commit `02d6f9b237`):

- `projects/ROCKNIX/devices/RK3326/linux/linux.aarch64.conf`:
  `CONFIG_USB_CONFIGFS_F_HID=y` y `CONFIG_USB_F_HID=y`.
- `/usr/bin/r36s-pad-hid` (aarch64, ~645 KB): lee `r36s_Gamepad` por evdev (EVIOCGRAB por
  defecto), traduce el estado con `r36s-input` y escribe informes HID en `/dev/hidg0` a 125 Hz
  (ajustable `--rate`). Sale con **Fn+Start**, Ctrl-C o SIGTERM.
- `/usr/bin/r36s-usb-hid`: script que crea el gadget configfs `r36s_hid` (VID:PID `1209:0001`,
  producto `R36S USB Gamepad`), lo enlaza al UDC `ff300000.usb`, ejecuta el daemon y lo limpia al
  salir (desenlaza UDC y devuelve el rol host si no hay VBUS).

### 2.2 Build/instalación de la imagen

```bash
# En el PC (WSL), desde R36S-Dev: aplicar capa al fork (idempotente)
bash distro/rocknix/apply-customizations.sh /mnt/d/GitHub/RocknixR36S \
  /mnt/d/GitHub/RocknixR36S/projects/ROCKNIX/devices/RK3326/filesystem/usr/bin/r36s-pad-agent \
  /mnt/d/GitHub/RocknixR36S/projects/ROCKNIX/devices/RK3326/filesystem/usr/bin/r36s-launcher \
  target/aarch64-unknown-linux-gnu/release/r36s-pad-hid

# Commit + push al fork y lanzar Actions → Build (RK3326) → Release R36S update
```

- En GitHub Actions: `Actions → Build → Run workflow` con `RK3326`; al terminar, el workflow
  `Release R36S update` publica el `.tar` OTA. Instalar desde ES (`Ajustes → Actualizaciones`) o
  `rocknix-update update` y reiniciar.
- Mientras no haya release, copiar manualmente `r36s-pad-hid` y `r36s-usb-hid` a
  `/usr/bin/` de la consola + el kernel con `F_HID` (no sirve solo copiar el binario: el kernel
  actual sin `CONFIG_USB_CONFIGFS_F_HID` no crea `/dev/hidg0`).

### 2.3 Uso en consola

```sh
# Opción A: sin hub conectado (cable USB-C de datos directo a la laptop)
/usr/bin/r36s-usb-hid
# opciones del daemon tras --: --rate 250 --no-grab --device /dev/input/eventN ...

# Opción B: lanzando por SSH con el hub OTG/Ethernet aún conectado
nohup /usr/bin/r36s-usb-hid --wait >/tmp/usb-hid.log 2>&1 &
# espera a que desenchufes el hub OTG (hasta 300 s) y conecta el cable USB-C de datos a la laptop

# Salir: Fn+Start en la consola (o Ctrl-C/SIGTERM) → el script desenlaza el gadget
/usr/bin/r36s-usb-hid status
/usr/bin/r36s-usb-hid stop
```

`--wait` imprime `waiting for OTG host device to be unplugged...` y espera a que el hub deje de
estar configurado; después monta el gadget HID. El daemon hace EVIOCGRAB por defecto (el frontend
de la consola deja de recibir input mientras actúa de mando); al salir libera el grab.

### 2.4 Comprobar en Ubuntu

```bash
lsusb | grep -i 1209:0001          # R36S-Dev R36S USB Gamepad
dmesg | tail -20                   # hid-generic ... input: R36S USB Gamepad
ls -l /dev/input/event* /dev/input/js*
sudo apt install evtest joystick   # si faltan
sudo evtest                         # elegir R36S USB Gamepad; probar botones/ejes/hat
jstest /dev/input/js0
```

Mapeo del informe HID (16 bytes, sin Report ID):

- `bytes 0..2`: 16 botones (bit 0 A, 1 B, 2 X, 3 Y, 4 LB, 5 RB, 6 Select/Back, 7 Start,
  8 Guide/Fn, 9 L3, 10 R3; resto 0).
- `byte 2` (nibble bajo): hat D-pad `0`=arriba … `7`=arriba-izquierda, `8`=centro; nibble alto 0.
- `bytes 3..11`: `LX, LY, RX, RY` i16 little-endian; **Y negativo = arriba** (convención
  evdev/SDL; el estado XInput interno se invierte al codificar).
- `bytes 11..13`: `LT, RT` u8 (`0`/`255`; L2/R2 digitales).
- `bytes 13..16`: padding constante 0.

Descriptor HID (93 bytes): Generic Desktop / Game Pad, 16 botones, hat, 4 ejes de 16 bits con
signo, 2 ejes de trigger de 8 bits sin signo. `r36s-pad-hid --dump-descriptor` lo imprime en
binario; el script lo usa al crear el gadget (una sola fuente de verdad).

## 3. Ethernet real directo (con adaptadores USB-Ethernet)

No es plug-and-play, pero no toca el kernel y sirve de plan B o para usar la consola en red sin
router/switch.

### 3.1 Hardware y red

- Consola: adaptador **USB-Ethernet** en el puerto OTG (modo host). Validado con QinHeng
  10/100 (`1a86:5394`); otros chips con driver en el kernel (`CONFIG_USB_NET_*`) también.
- Laptop Ubuntu: puerto RJ45 o segundo adaptador USB-Ethernet. Cable directo (auto-MDIX).
- IPs estáticas de ejemplo (interfaz `eth0` en consola y `enx...`/`eth0` en laptop):
  ```sh
  # consola (root)
  ip addr add 10.77.0.2/24 dev eth0 2>/dev/null || true
  ip link set eth0 up
  # laptop Ubuntu
  sudo ip addr add 10.77.0.1/24 dev <iface>
  sudo ip link set <iface> up
  ```
  Si el gestor de red de ROCKNIX reconfigura `eth0`, comprobar `ip -br addr` y asignar la IP
  después de que el adaptador aparezca.

### 3.2 Ejecutar agente y receiver (Linux `uinput`)

```sh
# Consola (agente UDP; graba el mando y sale con Fn+Start)
/storage/.local/bin/r36s-pad-agent --host 10.77.0.1 --rate 125

# Laptop Ubuntu (receiver; crea un mando virtual Xbox 360 con /dev/uinput)
# Opción 1: como root
sudo ./r36s-pad-recv
# Opción 2: usuario con acceso a /dev/uinput (grupo input o regla udev)
#   /etc/udev/rules.d/99-uinput.rules:
#   KERNEL=="uinput", SUBSYSTEM=="misc", MODE="0660", GROUP="input"
#   sudo udevadm control --reload-rules && sudo udevadm trigger
#   sudo usermod -aG input "$USER"   # cerrar sesión y volver a entrar
./r36s-pad-recv
```

- Diagnóstico sin crear mando virtual: `./r36s-pad-recv --print`.
- El receiver Linux crea `R36S Virtual Gamepad` con IDs Xbox 360 (`045e:028e:0114`, bus USB)
  mediante `uinput`; en Windows sigue usando ViGEmBus (sin cambios).
- Si hay cortes, el watchdog de 1000 ms pone el mando virtual en neutro.

## 4. Pendientes de validación física (orden recomendado)

1. Push del fork desde GitHub Desktop (credencial actual `Hugin-Devs` no tiene permiso en
   `KingWolfRaudi/RocknixR36S`), build CI RK3326 y actualizar/flashear la consola.
2. En consola: `zcat /proc/config.gz | grep -E 'USB_(F|CONFIGFS_F)_HID'` debe mostrar `=y`;
   `/usr/bin/r36s-usb-hid` debe crear `/dev/hidg0`.
3. En Ubuntu: enumerar HID, `evtest`/`jstest` con todos los botones, sticks (dirección Y),
   D-pad, L2/R2, Fn+Start (sale y desenchufa), reconexión de cable, recarga por USB-C de carga
   simultánea y prueba con SDL2/Steam Input (documentar si hace falta mapeo).
4. Medir consumo/CPU/RSS del daemon y autonomía en modo mando.
5. Probar Ethernet directo con adaptadores y `r36s-pad-recv` `uinput` en Ubuntu.
6. Actualizar esta guía, `gamepad-agent.md`, HARDWARE/README y skill con resultados reales.
