# Counter Souls — roguelike de acción 2D (S1 LÖVE 11.5, bioma 1: Nueva Tarsia)

Roguelike de acción **Dead Cells-like** para R36S (objetivo primario; también PC). Fantasía oscura / terror: un hombre lobo invocado por los aldeanos de **Nueva Tarsia** como último recurso contra las criaturas del averno. No es de este mundo: al morir, una cláusula del contrato lo reinvoca.

Lienzo interno **320×240** (4:3, pixel-perfect ×2 en R36S) escalado entero y centrado en cualquier ventana. Ficha de stack y presupuesto: [`STACK.md`](STACK.md). Lore canónico: [`LORE.md`](LORE.md). Decisión de stack: [`docs/guides/roguelike-s1-handoff.md`](../../docs/guides/roguelike-s1-handoff.md).

## Estado (MVP / vertical slice)

- **Mapa híbrido estilo Dead Cells**: grafo conceptual de 9 nodos + biblioteca de 18 salas hechas a mano (ASCII/tabla Lua) + ensamblador con semilla, backtracking y piezas sin repetir; enemigos, cofre, altar y antorchas colocados por reglas sobre anclas.
- **Grafo de la run**: `Forja Inicial -> Combate A -> [Combate B -> Élite Fantasma | Combate D -> (Tesoro opcional)] -> Forja Media -> Combate C -> Salida`. La bifurcación se elige por la puerta (suelo = rama del espectro; plataforma y puerta alta = rama del tesoro).
- **Puertas**: 2 tiles de ancho × 2 de alto (32×32 px) para que cruce el sprite del hombre lobo. Se sellan durante el combate y se abren al limpiar la sala.
- **Hombre lobo**: caminar, **correr con doble toque + mantener la dirección** (ventana 0,28 s; al correr galopa **a cuatro patas** con hoja propia `werewolf_sprint.png`), salto variable, **doble salto en el aire** (reutiliza la animación de bolita), **combo de 3 garrazos** (izquierda ligero → derecha ligero opuesto → izquierda pesado; pulsar o mantener X, con buffer y ventana de gracia de 0,30 s), **rodada en bolita que gira y se levanta** con i-frames (0,32 s), **parry** (refleja proyectiles y aturde melee), habilidad a distancia **Aullido Lejano** y barrera **Amuleto de Sal** (desbloqueables).
- **Combo de garrazos**: paso 1 y 2 → 0,24 s cada uno, daño ×1, hitbox 24×10 px (`y+5`), avance 5 px. Paso 3 (pesado) → 0,46 s, daño ×2, hitbox 30×13 px (`y+4`), avance 11 px y aturde 0,3 s; VFX grande de zarpazo. No se camina durante el ataque (solo el avance del golpe). Tras el pesado el combo vuelve al paso 1.
- **Giro entre garrazos**: el lobo puede girarse hacia la dirección pulsada durante la recuperación (y en reposo/gracia), sin caminar; el siguiente golpe del combo (también el que viene de buffer) sale hacia el nuevo lado. La postura queda fijada solo en viento+activo (0,13 s ligeros / 0,26 s pesados). El VFX y su desvanecido usan la dirección fijada del golpe (`attack_dir`), así no parpadean a mitad de zarpazo.
- **Sprite del protagonista**: hoja propia de 48 frames (48×32 por celda, pivote en los pies en 24,32, 16 colores; 384×192) con animaciones `idle`, `run`, `jump`, `attack_left`, `attack_right`, `attack_heavy`, `roll` (bolita girando), `getup` (desenroscarse), `parry`, `hurt`, `death`, `cast_howl`, `cast_ward`. Sustituye al placeholder geométrico.
- **Galope a cuatro patas (correr)**: hoja aparte `assets/werewolf_sprint.png` (512×36, 8 frames en fila, celdas 64×36, pivote en pies 32,34, 18 fps en bucle, misma paleta de 16 colores) basada en `art/concept/werewolf_sprint_concept_v2.jpg`. Solo se usa al correr (doble toque + mantener); **el lobo de pie sigue en `assets/werewolf.png`** para el resto de acciones. Pipeline: `tools/art/build_werewolf_sprint.py`; previews en `art/werewolf_sprint/`.
- **VFX de zarpazos**: hoja `assets/claw_vfx.png` (264×32) con 3 animaciones: `light_up` (30×21 px, paso 1, variante izquierda del pack original), `light_down` (30×21 px, paso 2, la misma volteada en vertical) y `heavy` (46×32 px, paso 3, variante derecha, 3 frames: aparición, impacto, disipación).
- **Hitbox del jugador**: 12×18 px (antes 10×14).
- **Enemigos** (aún geométricos): aldeano poseído (melee telegrafiado), mastín corrupto (embestida) y **fantasma** (élite flotante: teletransporte, orbes espectrales reflejables, fase 2 al 50 %).
- **Fragmentos de alma**: los sueltan los enemigos y el cofre. **Al morir se pierde el 50 % de los fragmentos del run sin gastar** (redondeo a favor del jugador); el resto pasa al banco. Al ganar pasan el 100 %. El banco no se pierde.
- **Dos Forjas de Alma**: la **Inicial** (principio del run) vende mejoras permanentes con el banco; la **Media** (garantizada a mitad de run) vende compras temporales del run (curación, +daño, escudo). El 100 % de run acaba en la Salida (Puerta del Averno).
- **Guardado** `clave=valor` atómico en `$XDG_DATA_HOME`: banco, niveles de mejora, desbloqueos, runs, muertes, victorias, mejor tiempo (`identity = countersouls`). Reinicio rápido por reinvocación al morir.
- **Contrato S1**: vsync + cap explícito 60 fps, mando SDL `GameController` + teclado, Fn+Start sale, SFX sintetizados (placeholder), arte de escenario/enemigos aún geométrico.
- Tests puros: `tests/run.lua` (Lua 5.1+/5.4, sin LÖVE), 4791 comprobaciones.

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

En R36S el mando aparece como `r36s_Gamepad`. El `probe.txt` indica `input_mode=gamepad` (SDL GameController), `raw` (fallback) o `keyboard`.

## Estructura

```
port.json / Counter Souls.sh    empaquetado PortMaster (runtime compartido love_11.5)
countersouls/gamedata/
  conf.lua                      identidad countersouls, 640x480, vsync, sin physics/video
  main.lua                      estados, jugador, combate, forjas, HUD, probe/autoplay, dibujo
  assets/werewolf.png           hoja de sprites del hombre lobo de pie (384x192, 8x6 celdas de 48x32)
  assets/werewolf_sprint.png    galope a cuatro patas (512x36, 8 frames de 64x36, solo al correr)
  assets/claw_vfx.png           VFX de zarpazos (264x32: light_up 30x21, light_down 30x21, heavy 46x32)
  src/graph.lua                 grafo conceptual del bioma Nueva Tarsia (puro)
  src/pieces.lua                biblioteca de 18 salas hechas a mano (puro)
  src/assembler.lua             ensamblado con semilla + backtracking (puro)
  src/populate.lua              reglas de enemigos/cofre/altar/meta/antorchas (puro)
  src/rng.lua                   RNG determinista Park-Miller (puro)
  src/economy.lua               fragmentos, mejoras, objetos, perdida al morir (puro)
  src/run.lua                   estado de run, muerte/victoria, fragmentos (puro)
  src/enemies.lua               specs + IA de aldeano, mastin y fantasma (puro)
  src/sprint.lua                carrera por doble pulsacion + mantener (puro)
  src/jump.lua                  salto y doble salto (puro)
  src/combo.lua                 combo de 3 garrazos: pasos, buffer, gracia (puro)
  src/werewolf_frames.lua       metadatos de animaciones del lobo de pie (generado; indices 1-based)
  src/werewolf_sprint_frames.lua metadatos del galope a cuatro patas (generado)
  src/claw_vfx_frames.lua       metadatos del VFX de zarpazos (generado)
  src/physics.lua               AABB sobre tiles, one-way (puro)
  src/util.lua, src/scale.lua   utilidades y escalado entero (puro)
  src/input.lua                 acciones logicas teclado + GameController SDL
  src/save.lua                  guardado clave=valor atomico
  src/audio.lua                 SFX sintetizados en runtime (placeholder)
tests/run.lua                   tests puros (Lua 5.1+/5.4, sin LOVE)
```

Arte y pipeline fuera del juego:

```
art/concept/werewolf_concept.jpg   concept original del protagonista (de pie)
art/concept/werewolf_sprint_concept_v2.jpg  concept pixel-art del galope a cuatro patas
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
art/werewolf_sprint/               galope: base_frame.png, werewolf_sprint_sheet.png (512x36), frames/, previews
tools/art/build_werewolf_sprint.py limpia el concept del galope, lo reduce y monta los 8 frames -> assets/werewolf_sprint.png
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
| `run` | 6 | 12 | sí (caminar; al correr se usa `werewolf_sprint.png`) |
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
python tools/art/build_werewolf_sprint.py
# proyecto de edicion en LibreSprite (CLI batch):
D:\tools\LibreSprite\libresprite.exe -b art\werewolf\werewolf_frames.gif --save-as art\werewolf\werewolf.aseprite
```

`build_werewolf.py` escribe `assets/werewolf.png` y `src/werewolf_frames.lua`; `build_claw_vfx.py` lee los originales de `art/vfx/claw_rips/raw/` y escribe `assets/claw_vfx.png` + `src/claw_vfx_frames.lua`; `build_werewolf_sprint.py` lee `art/concept/werewolf_sprint_concept_v2.jpg`, limpia el fondo blanco y la línea de suelo, reduce el galope a 56×30 dentro de celdas 64×36 y genera los 8 frames (patas, cola y salto del cuerpo), `assets/werewolf_sprint.png` y `src/werewolf_sprint_frames.lua`. Los frames del cuerpo no llevan los arcos: el zarpazo lo dibuja el VFX encima. Para retoques manuales: abrir `art/werewolf/werewolf.aseprite` o la hoja en LibreSprite/Aseprite (paleta `werewolf.gpl`), exportar y actualizar la hoja + metadatos (o volver a ejecutar el script si el cambio es en el generador).

## Probar en PC

```bash
love counter-souls/countersouls/gamedata
love counter-souls/countersouls/gamedata --probe --probe-secs 15 --autoplay
love counter-souls/countersouls/gamedata --probe --probe-secs 120 --autoplay --seed 7
lua tests/run.lua                              # tests puros (desde games/counter-souls)
python scripts/validate_templates.py           # desde la raiz del repo
```

Flags: `--probe`, `--probe-secs N` (2–300, def. 5), `--autoplay`, `--seed N`.
Variables equivalentes: `R36S_PROBE=1`, `R36S_PROBE_SECS`, `R36S_AUTOPLAY=1`.
El probe escribe `probe.txt` y `probe.png` en el directorio de guardado (`%APPDATA%/LOVE/countersouls` con `love gamedata`/`.love`; `%APPDATA%/countersouls` con el `.exe` fusionado; `conf/` en el puerto) y sale con 0.

`--autoplay` es un bot: elige la rama del espectro (puerta de suelo), hace parry reactivo a windups y orbes, compra en las forjas, saquea cofres, cruza la Salida y reinvoca si muere. Sirve de prueba de humo y de soak.

## Economía (resumen)

| Fuente | Fragmentos |
|---|---|
| Aldeano / mastín | 2 cada uno |
| Fantasma (élite) | 8 |
| Cofre de tesoro | 12 |

- **Muerte**: `perdidos = floor(frag_run * 0.5)`; el resto va al banco. Hook de mejora futura: `Economy.loss_fraction(profile)` (reducción del % de pérdida; no vendible aún en el MVP).
- **Forja Inicial** (banco): Pacto de Carne (+2 vida máx/nivel, 5 niveles, coste 10·(nivel+1)), Garras Afiladas (+1 daño/nivel, 4 niveles, coste 12·(nivel+1)), Aullido Lejano (15), Amuleto de Sal (15).
- **Forja Media** (fragmentos del run): Venda de lino (8, cura 50 %), Ungüento de ceniza (10, +25 % daño hasta fin del run), Talismán de hueso (6, +1 escudo).

## Presupuesto R36S (S1)

- 60 fps con vsync y cap explícito; techo térmico **SoC ≤82 °C en soak de 60 min** en descarga.
- CPU ≤0.4–0.5 núcleos, RSS ≤200 MB, arranque ≤5 s, VRAM ≤64 MB.
- Presupuesto interno: ≤150 entidades activas y ≤300 partículas/proyectiles. En el slice: ≤3 enemigos + 1 fantasma por sala, ≤64 chispas, ≤60 recogibles, ≤~20 proyectiles, 3 hojas pequeñas (sprites 384×192 + galope 512×36 + VFX 264×32) → muy por debajo.
- Sin postproceso/MSAA; transparencias limitadas a HUD, luces de antorcha/portal y chispas.

## Validación

- **PC (LÖVE 11.5 Windows, `lovec.exe`, 2026-12-24, con lobo de pie + galope a cuatro patas al correr, puertas de 2 tiles, sprint, rodada en bolita, doble salto, combo de 3 garrazos con VFX reducidos y giro entre golpes)**: probe/autoplay 55 s desde save limpio (`--seed 7`): 60 fps, 0 muertes, 1 victoria y segunda run en curso, mejor tiempo 27.68 s, `probe.txt`/`probe.png` OK. QA con teclado simulado: doble toque + mantener corre a ~134 px/s y muestra el galope a cuatro patas (`werewolf_sprint.png`); la rodada muestra la bolita y se levanta; el doble salto muestra la bolita en el aire; manteniendo X se ve el combo completo (ligero ascendente, ligero descendente y pesado) y, girando a la izquierda durante la recuperación, los siguientes garrazos salen hacia la izquierda con su VFX. Detalle en [`STACK.md`](STACK.md).
- **R36S**: pendiente de copiar el puerto y probar runtime `love_11.5`, mando, fps, guardado y soak propio de 60 min con cargador desconectado (confirmación previa del usuario).
- **Tests puros**: 4798 comprobaciones en verde (piezas con puertas de 2 tiles, grafo, 200 semillas de ensamblado, población, economía, pérdida 50 %, save, IA de enemigos, física, sprint, doble salto, combo de 3 garrazos con giro entre golpes y metadatos de las hojas del lobo de pie, galope a cuatro patas y VFX).

## Próximos pasos

1. Sprites de los demás elementos: aldeano poseído, mastín corrupto y fantasma élite; luego tileset/props de Nueva Tarsia y fondos.
2. Pantalla de título/logo de Counter Souls y UI con la paleta del juego.
3. Validar en R36S (probe, mando físico, audio real si se añade) y soak de 60 min en descarga.
4. Contenido tras validar rendimiento: más piezas, eventos/decoración, segundo bioma, más habilidades/objetos, mejora de reducción de pérdida de fragmentos, lore entre runs.
5. Ajuste de dificultad/ritmo con partidas manuales y telemetría.
