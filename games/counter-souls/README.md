# Counter Souls — roguelike de acción 2D (S1 LÖVE 11.5, bioma 1: Nueva Tarsia)

Roguelike de acción **Dead Cells-like** para R36S (objetivo primario; también PC). Fantasía oscura / terror: un hombre lobo invocado por los aldeanos de **Nueva Tarsia** como último recurso contra las criaturas del averno. No es de este mundo: al morir, una cláusula del contrato lo reinvoca.

Lienzo interno **320×240** (4:3, pixel-perfect ×2 en R36S) escalado entero y centrado en cualquier ventana. Ficha de stack y presupuesto: [`STACK.md`](STACK.md). Lore canónico: [`LORE.md`](LORE.md). Decisión de stack: [`docs/guides/roguelike-s1-handoff.md`](../../docs/guides/roguelike-s1-handoff.md).

## Estado (MVP / vertical slice)

- **Mapa 2D continuo estilo Dead Cells**: estructura fija de 9 salas (`forja_inicial`, `combate_a`, `especial`, `combate_b`, `elite`, `combate_c`, `forja_media`, `combate_d`, `salida`) + biblioteca de 18 salas grandes hechas a mano (38–52 × 20–24 tiles; ~2–3 pantallas de ancho) con puertos en los cuatro lados: puertas `E/W` de 2×2 tiles al nivel del suelo y huecos `N/S` con **escalera/trampilla** (`H`/`h`). Ensamblador 2D determinista con backtracking: coloca cada sala alineando puertos opuestos en X o en Y (sin solapes), espeja piezas para variar, compone una **rejilla global de tiles** y conecta automáticamente puertos libres que queden enfrentados como atajos/bucles; el resto se sella.
- **Árbol de la run**: `Forja Inicial → Combate A → [Encuentro Especial (cofre) | Combate B → [Élite Fantasma | Combate C → Forja Media → Combate D → Salida]]`. Todo es recorrible en continuo por el mundo físico (sin teletransporte ni fundidos): se puede **volver atrás** por salas ya limpiadas libremente; cofres, forjas y salas mantienen su estado y los enemigos no reaparecen. La sensación de mapa abierto depende de la biblioteca: cuando dos salas vecinas tienen puertos libres alineados se abren atajos extra.
- **Puertas dinámicas y escaleras**: al entrar en una sala sin limpiar se sellan sus conexiones con rejas (4 enemigos por combate o el fantasma élite) y se abren al limpiarla. El movimiento es continuo en X e Y; las escaleras se suben/bajan con Arriba/Abajo (salto para soltarse) y las trampillas del suelo se atraviesan al trepar. Cámara 2D con suavizado, look-ahead horizontal, sesgo vertical y clamp al nivel; fondo con parallax en ambos ejes; solo se dibujan las celdas visibles.
- **Hombre lobo**: caminar, **correr con doble toque + mantener la dirección** (ventana 0,28 s), salto variable, **doble salto en el aire** (reutiliza la animación de bolita), **combo de 3 garrazos** (izquierda ligero → derecha ligero opuesto → izquierda pesado; pulsar o mantener X, con buffer y ventana de gracia de 0,30 s), **rodada en bolita que gira y se levanta** con i-frames (0,32 s), **parry** (refleja proyectiles y aturde melee), habilidad a distancia **Aullido Lejano** y barrera **Amuleto de Sal** (desbloqueables).
- **Combo de garrazos**: paso 1 y 2 → 0,24 s cada uno, daño ×1, hitbox 24×10 px (`y+5`), avance 5 px. Paso 3 (pesado) → 0,46 s, daño ×2, hitbox 30×13 px (`y+4`), avance 11 px y aturde 0,3 s; VFX grande de zarpazo. No se camina durante el ataque (solo el avance del golpe). Tras el pesado el combo vuelve al paso 1.
- **Giro entre garrazos**: el lobo puede girarse hacia la dirección pulsada durante la recuperación (y en reposo/gracia), sin caminar; el siguiente golpe del combo (también el que viene de buffer) sale hacia el nuevo lado. La postura queda fijada solo en viento+activo (0,13 s ligeros / 0,26 s pesados). El VFX y su desvanecido usan la dirección fijada del golpe (`attack_dir`), así no parpadean a mitad de zarpazo.
- **Sprite del protagonista**: hoja propia de 48 frames (48×32 por celda, pivote en los pies en 24,32, 16 colores; 384×192) con animaciones `idle`, `run`, `jump`, `attack_left`, `attack_right`, `attack_heavy`, `roll` (bolita girando), `getup` (desenroscarse), `parry`, `hurt`, `death`, `cast_howl`, `cast_ward`. Sustituye al placeholder geométrico.
- **VFX de zarpazos**: hoja `assets/claw_vfx.png` (264×32) con 3 animaciones: `light_up` (30×21 px, paso 1, variante izquierda del pack original), `light_down` (30×21 px, paso 2, la misma volteada en vertical) y `heavy` (46×32 px, paso 3, variante derecha, 3 frames: aparición, impacto, disipación).
- **Hitbox del jugador**: 12×18 px (antes 10×14).
- **Enemigos** (aún geométricos): 4 por sala de combate (aldeano poseído melee telegrafiado y mastín corrupto que embiste) y **fantasma** (élite flotante: teletransporte, orbes espectrales reflejables, fase 2 al 50 %). 17 enemigos por run (4×4 + élite).
- **Fragmentos de alma**: los sueltan los enemigos y el cofre. **Al morir se pierde el 50 % de los fragmentos del run sin gastar** (redondeo a favor del jugador); el resto pasa al banco. Al ganar pasan el 100 %. El banco no se pierde.
- **Dos Forjas de Alma**: la **Inicial** (principio del run) vende mejoras permanentes con el banco; la **Media** (garantizada a mitad de run) vende compras temporales del run (curación, +daño, escudo). El 100 % de run acaba en la Salida (Puerta del Averno).
- **Guardado** `clave=valor` atómico en `$XDG_DATA_HOME`: banco, niveles de mejora, desbloqueos, runs, muertes, victorias, mejor tiempo (`identity = countersouls`). Reinicio rápido por reinvocación al morir.
- **Contrato S1**: vsync + cap explícito 60 fps, mando SDL `GameController` + teclado, Fn+Start sale, SFX sintetizados (placeholder), arte de escenario/enemigos aún geométrico.
- Tests puros: `tests/run.lua` (Lua 5.1+/5.4, sin LÖVE), 7348 comprobaciones (incluye 200 semillas de ensamblado 2D, escaleras, cámara y navegación).

## Ejecutable Windows (para probar)

```powershell
python tools/build_windows.py
```

Genera en `dist/`:
- `dist/counter-souls-win64/Counter Souls.exe` — `love.exe` fusionado con el juego (no requiere instalar LÖVE); lleva al lado las DLL del runtime, `LEEME.txt`, `CONTROLES.md`, `CONTROLES-mando.png` y `LORE.md`.
- `dist/counter-souls-win64.zip` — carpeta comprimida para copiar a otro PC.
- `dist/counter-souls.love` — archivo `.love` suelto (para `love` o `lovec`).

Doble clic en `Counter Souls.exe` para jugar. **Guardado y probe**: `%APPDATA%\countersouls\` (con `love gamedata` o `.love` suelto es `%APPDATA%\LOVE\countersouls\`). `dist/` está ignorado por git; se regenera con el script.

Prueba automática del ejecutable:

```powershell
& "dist\counter-souls-win64\Counter Souls.exe" --probe --probe-secs 15 --autoplay --seed 7
```

## Controles

Resumen; tabla completa, diagrama y notas de detección del mando en [`CONTROLES.md`](CONTROLES.md) ([diagrama](../../art/ui/controls_xbox.png)):

| Acción | Mando (Xbox / SDL) | Teclado |
|---|---|---|
| Mover | Stick izq. / cruceta | Flechas / WASD |
| Escalera (subir/bajar) | Cruceta arriba/abajo en el hueco | Arriba/Abajo o W/S (A salta y suelta) |
| Correr | Doble toque + mantener dirección | Igual |
| Saltar / confirmar | A (en el aire: doble salto en bolita) | Z / Espacio / C (segundo toque en el aire) |
| Garra (combo 3: izq → der → pesado) | X (pulsar o mantener para encadenar) | X / J / V |
| Rodada (bolita) / cerrar | B | Shift izq. / B / K |
| Parry | Y | E / L |
| Aullido (distancia) | RB / R2 | U / G |
| Amuleto (barrera) | LB / L2 | I / H |
| Interactuar (forja) | Cruceta arriba | Arriba / W |
| Pausa | Start | P / Enter |
| Atrás / salir | Back / Select | Esc / Backspace |
| Salir directo | Guide+Start (Fn+Start en R36S) | Ctrl+Q |

En R36S el mando aparece como `r36s_Gamepad`. El `probe.txt` indica `input_mode=gamepad` (SDL GameController), `raw` (fallback) o `keyboard`. En una escalera, Arriba/Abajo trepa y A salta para soltarse; Arriba junto a un altar de forja abre la forja (los altares no están sobre escaleras).

## Estructura

```
port.json / Counter Souls.sh    empaquetado PortMaster (runtime compartido love_11.5)
countersouls/gamedata/
  conf.lua                      identidad countersouls, 640x480, vsync, sin physics/video
  main.lua                      estados, jugador, combate, forjas, HUD, probe/autoplay, dibujo
  assets/werewolf.png           hoja de sprites del hombre lobo (384x192, 8x6 celdas de 48x32)
  assets/claw_vfx.png           VFX de zarpazos (264x32: light_up 30x21, light_down 30x21, heavy 46x32)
  src/graph.lua                 arbol fijo de 9 salas de Nueva Tarsia (puro)
  src/pieces.lua                biblioteca de 18 salas grandes con puertos en 4 lados (puro)
  src/assembler.lua             ensamblado 2D con semilla + backtracking, rejilla global y atajos (puro)
  src/populate.lua              reglas de enemigos/cofre/altar/meta/spawn/antorchas en mundo (puro)
  src/camera.lua                camara 2D: suavizado, look-ahead, sesgo vertical y clamp (puro)
  src/climb.lua                 consultas de escaleras/trampillas H/h (puro)
  src/nav.lua                   rutas y objetivos sobre las conexiones del nivel (puro)
  src/rng.lua                   RNG determinista Park-Miller (puro)
  src/economy.lua               fragmentos, mejoras, objetos, perdida al morir (puro)
  src/run.lua                   estado de run, muerte/victoria, fragmentos (puro)
  src/enemies.lua               specs + IA de aldeano, mastin y fantasma (puro)
  src/sprint.lua                carrera por doble pulsacion + mantener (puro)
  src/jump.lua                  salto y doble salto (puro)
  src/combo.lua                 combo de 3 garrazos: pasos, buffer, gracia (puro)
  src/werewolf_frames.lua       metadatos de animaciones (generado; indices 1-based)
  src/claw_vfx_frames.lua       metadatos del VFX de zarpazos (generado)
  src/physics.lua               AABB sobre tiles, one-way y trampillas H/h (puro)
  src/util.lua, src/scale.lua   utilidades y escalado entero (puro)
  src/input.lua                 acciones logicas teclado + GameController SDL
  src/save.lua                  guardado clave=valor atomico
  src/audio.lua                 SFX sintetizados en runtime (placeholder)
tests/run.lua                   tests puros (Lua 5.1+/5.4, sin LOVE)
```

Arte y pipeline fuera del juego:

```
art/concept/werewolf_concept.jpg   concept original del protagonista
art/ui/controls_xbox.png           diagrama de mapeo de mando (generado por tools/art/controls_diagram.py)
tools/build_windows.py             empaqueta dist/ (exe fusionado + DLL + docs + zip)
games/counter-souls/LEEME.txt      readme corto que acompana al ejecutable Windows
art/werewolf/werewolf.aseprite     proyecto LibreSprite/Aseprite (abrir en LibreSprite)
art/werewolf/werewolf_sheet.png    hoja final 384x192 (fuente de assets/werewolf.png)
art/werewolf/werewolf_frames.gif   GIF 1x transparente de los 48 frames (import/export)
art/werewolf/preview_sheet.png     hoja de contacto 6x con todas las animaciones
art/werewolf/preview_<anim>.gif    previews 6x por animacion
art/werewolf/werewolf.gpl          paleta maestra de 16 colores (GIMP/LibreSprite)
art/werewolf/palette_index.json    paleta + indices
art/werewolf/frames/               frames individuales 48x32 PNG
tools/art/clean_concept.py         limpia fondo de tablero y linea de suelo del concept
tools/art/werewolf_base.py         reduce a pixel-art, paleta maestra y frame base 48x32
tools/art/build_werewolf.py        genera frames, hoja, metadatos Lua, GIFs y previews
art/vfx/claw_rips/raw/             originales del pack de zarpazos (jpg, eps, zip; ignorado por git)
art/vfx/claw_rips/claw_vfx.png     hoja VFX 264x32 + previews (light_up/light_down/heavy)
tools/art/build_claw_vfx.py        extrae, limpia y pixel-art del pack -> assets/claw_vfx.png
```

## Arte: hombre lobo

- **Origen**: concept `art/concept/werewolf_concept.jpg` (1024×1024, fondo de cuadros incrustado). `clean_concept.py` elimina fondo, huecos interiores y línea de suelo; `werewolf_base.py` reduce a pixel-art, aplica la paleta maestra de 16 colores y lo espeja para mirar a la derecha.
- **Paleta** (16): contorno casi negro, 5 azules de pelaje, hielo, blanco, 5 rojos de melena/garra, ojo y sombra.
- **Formato**: hoja 8 columnas × 6 filas de celdas 48×32 (384×192), pivote de dibujo en pies `(24, 32)`, frames indexados 1..48.
- **Animaciones**:

| Tag | Frames | FPS | Bucle |
|---|---|---|---|
| `idle` | 4 | 4 | sí |
| `run` | 6 | 12 (18 al correr) | sí |
| `jump` | 2 | 8 | no (subida/caída por `vy`) |
| `attack_left` | 4 | 16 | no (combo paso 1: mano izquierda) |
| `attack_right` | 4 | 16 | no (combo paso 2: mano derecha) |
| `attack_heavy` | 5 | 12 | no (combo paso 3: pesado mano izquierda) |
| `roll` | 6 | 24 | sí (rodada en suelo y bolita del doble salto) |
| `getup` | 3 | 24 | no (desenroscarse tras la rodada) |
| `parry` | 2 | 14 | no |
| `hurt` | 2 | 12 | no |
| `death` | 5 | 10 | no |
| `cast_howl` | 3 | 10 | no |
| `cast_ward` | 2 | 10 | no |

- **Regenerar**:

```bash
python tools/art/clean_concept.py
python tools/art/werewolf_base.py
python tools/art/build_werewolf.py
python tools/art/build_claw_vfx.py
# proyecto de edicion en LibreSprite (CLI batch):
D:\tools\LibreSprite\libresprite.exe -b art\werewolf\werewolf_frames.gif --save-as art\werewolf\werewolf.aseprite
```

`build_werewolf.py` escribe `assets/werewolf.png` y `src/werewolf_frames.lua`; `build_claw_vfx.py` lee los originales de `art/vfx/claw_rips/raw/` y escribe `assets/claw_vfx.png` + `src/claw_vfx_frames.lua` (más previews). Los frames del cuerpo no llevan los arcos: el zarpazo lo dibuja el VFX encima. Para retoques manuales: abrir `art/werewolf/werewolf.aseprite` o la hoja en LibreSprite/Aseprite (paleta `werewolf.gpl`), exportar y actualizar la hoja + metadatos (o volver a ejecutar el script si el cambio es en el generador).

## Probar en PC

```bash
love counter-souls/countersouls/gamedata
love counter-souls/countersouls/gamedata --probe --probe-secs 15 --autoplay
love counter-souls/countersouls/gamedata --probe --probe-secs 150 --autoplay --seed 7
lua tests/run.lua                              # tests puros (desde games/counter-souls)
python scripts/validate_templates.py           # desde la raiz del repo
```

Flags: `--probe`, `--probe-secs N` (2–300, def. 5), `--autoplay`, `--seed N`.
Variables equivalentes: `R36S_PROBE=1`, `R36S_PROBE_SECS`, `R36S_AUTOPLAY=1`. Para QA visual: `R36S_SHOT_EVERY=N` (con `--probe`, guarda `shot_NNN.png` cada N s) y `R36S_TRACE=1` (escribe `trace.txt` con estado, sala y posición cada segundo).
El probe escribe `probe.txt` y `probe.png` en el directorio de guardado (`%APPDATA%/LOVE/countersouls` con `love gamedata`/`.love`; `%APPDATA%/countersouls` con el `.exe` fusionado; `conf/` en el puerto) y sale con 0. Incluye dimensiones del nivel, conexiones y atajos (`level=`, `connections=`, `extra=`).

`--autoplay` es un bot: explora la rama especial y la élite (vuelve atrás por salas limpias), camina hasta las puertas E/W, **sube y baja escaleras** hasta el suelo de la sala destino, hace parry reactivo a windups y orbes, compra en las forjas, saquea el cofre, cruza la Salida y reinvoca si muere. Con el mapa grande una run completa ronda 90–110 s a velocidad de caminar; usar `--probe-secs 150` para ver una victoria y el arranque de la segunda run.

## Economía (resumen)

| Fuente | Fragmentos |
|---|---|
| Aldeano / mastín | 2 cada uno |
| Fantasma (élite) | 8 |
| Cofre (encuentro especial) | 12 |

- **Muerte**: `perdidos = floor(frag_run * 0.5)`; el resto va al banco. Hook de mejora futura: `Economy.loss_fraction(profile)` (reducción del % de pérdida; no vendible aún en el MVP).
- **Forja Inicial** (banco): Pacto de Carne (+2 vida máx/nivel, 5 niveles, coste 10·(nivel+1)), Garras Afiladas (+1 daño/nivel, 4 niveles, coste 12·(nivel+1)), Aullido Lejano (15), Amuleto de Sal (15).
- **Forja Media** (fragmentos del run): Venda de lino (8, cura 50 %), Ungüento de ceniza (10, +25 % daño hasta fin del run), Talismán de hueso (6, +1 escudo).

## Presupuesto R36S (S1)

- 60 fps con vsync y cap explícito; techo térmico **SoC ≤82 °C en soak de 60 min** en descarga.
- CPU ≤0.4–0.5 núcleos, RSS ≤200 MB, arranque ≤5 s, VRAM ≤64 MB.
- Presupuesto interno: ≤150 entidades activas y ≤300 partículas/proyectiles. En el slice: ≤4 enemigos + 1 fantasma por sala (17 en la run), ≤64 chispas, ≤60 recogibles, ≤~20 proyectiles, 2 hojas pequeñas (sprites 384×192 + VFX 264×32) y solo las celdas visibles de la rejilla → muy por debajo.
- Sin postproceso/MSAA; transparencias limitadas a HUD, luces de antorcha/portal y chispas.

## Validación

- **PC (LÖVE 11.5 Windows, `lovec.exe` y `Counter Souls.exe`, 2026-12-24, mapa 2D continuo)**: probe/autoplay sobre 5 semillas con save limpio (1, 2, 4, 7 y 24) a 60 fps, `muertes=0`, victoria completa en 92–115 s (recorriendo especial, élite, combate_c, forja media, combate_d y salida, con backtracking por escaleras y puertas) y segunda run en curso a los 130–150 s; la semilla 4 incluye un atajo extra (`extra=1`) y también completa la run. `lua_mem_kb` ~3–7 MB; `probe.txt`/`probe.png` OK. Capturas de QA (`R36S_SHOT_EVERY`) verificadas: salas anchas con scroll y cámara, plataformas alcanzables, escaleras N/S, trampillas, cofre, altar, puertas con reja al entrar en combate y portal de salida. Detalle en [`STACK.md`](STACK.md).
- **R36S**: pendiente de copiar el puerto y probar runtime `love_11.5`, mando, fps, guardado y soak propio de 60 min con cargador desconectado (confirmación previa del usuario).
- **Tests puros**: 7348 comprobaciones en verde (validador de piezas y espejos, grafo de 9 salas, 200 semillas de ensamblado 2D sin solapes con puertos alineados/atajos/determinismo/variedad en X e Y, población en mundo, economía, pérdida 50 %, save, IA de enemigos, física con trampillas, cámara, escaleras con recorrido real por el mapa, navegación, sprint, doble salto, combo con giro y metadatos de hojas de sprites/VFX).

## Próximos pasos

1. Arte de salas con nanobanana + pixel-art (tilesets/props/fondos de Nueva Tarsia) cuando lo veamos; de momento la geometría/placeholder ya es jugable y legible.
2. Sprites de los demás elementos: aldeano poseído, mastín corrupto y fantasma élite; pantalla de título/logo de Counter Souls y UI con la paleta del juego.
3. Validar en R36S (probe, mando físico, audio real si se añade) y soak de 60 min en descarga.
4. Contenido tras validar rendimiento: más piezas, eventos/decoración, segundo bioma, más habilidades/objetos, mejora de reducción de pérdida de fragmentos, lore entre runs.
5. Ajuste de dificultad/ritmo con partidas manuales y telemetría.
