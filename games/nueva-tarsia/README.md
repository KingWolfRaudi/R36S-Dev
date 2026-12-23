# Nueva Tarsia — roguelike de acción 2D (S1 LÖVE 11.5)

Roguelike de acción **Dead Cells-like** para R36S (objetivo primario; también PC). Fantasía oscura / terror: un hombre lobo invocado por los aldeanos de **Nueva Tarsia** como último recurso contra las criaturas del averno. No es de este mundo: al morir, una cláusula del contrato lo reinvoca.

Lienzo interno **320×240** (4:3, pixel-perfect ×2 en R36S) escalado entero y centrado en cualquier ventana. Ficha de stack y presupuesto: [`STACK.md`](STACK.md). Decisión de stack: [`docs/guides/roguelike-s1-handoff.md`](../../docs/guides/roguelike-s1-handoff.md).

## Estado (MVP / vertical slice)

- **Mapa híbrido estilo Dead Cells**: grafo conceptual de 9 nodos + biblioteca de 18 salas hechas a mano (ASCII/tabla Lua) + ensamblador con semilla, backtracking y piezas sin repetir; enemigos, cofre, altar y antorchas colocados por reglas sobre anclas.
- **Grafo de la run**: `Forja Inicial -> Combate A -> [Combate B -> Élite Fantasma | Combate D -> (Tesoro opcional)] -> Forja Media -> Combate C -> Salida`. La bifurcación se elige por la puerta (suelo = rama del espectro; plataforma y puerta alta = rama del tesoro).
- **Hombre lobo**: correr, salto variable, garra (cuerpo a cuerpo), rodada con i-frames, **parry** (refleja proyectiles y aturde melee), habilidad a distancia **Aullido Lejano** y barrera **Amuleto de Sal** (desbloqueables).
- **Enemigos**: aldeano poseído (melee telegrafiado), mastín corrupto (embestida) y **fantasma** (élite flotante: teletransporte, orbes espectrales reflejables, fase 2 al 50 %). Puertas selladas durante el combate.
- **Fragmentos de alma**: los sueltan los enemigos y el cofre. **Al morir se pierde el 50 % de los fragmentos del run sin gastar** (redondeo a favor del jugador); el resto pasa al banco. Al ganar pasan el 100 %. El banco no se pierde.
- **Dos Forjas de Alma**: la **Inicial** (principio del run) vende mejoras permanentes con el banco; la **Media** (garantizada a mitad de run) vende compras temporales del run (curación, +daño, escudo). El 100 % de run acaba en la Salida (Puerta del Averno).
- **Guardado** `clave=valor` atómico en `$XDG_DATA_HOME`: banco, niveles de mejora, desbloqueos, runs, muertes, victorias, mejor tiempo. Reinicio rápido por reinvocación al morir.
- **Contrato S1**: vsync + cap explícito 60 fps, mando SDL `GameController` + teclado, Fn+Start sale, SFX sintetizados (placeholder), arte geométrico provisional.
- Tests puros: `tests/run.lua` (Lua 5.1+/5.4, sin LÖVE).

## Controles

| Acción | Teclado | Mando (SDL) | R36S |
|---|---|---|---|
| Mover | Flechas / A-D | Stick izq. / cruceta | Stick / cruceta |
| Saltar / confirmar | Z / Espacio / C | A | A |
| Garra (ataque) | X / J / V | X | X |
| Rodada / cerrar | Shift izq. / B / K | B | B |
| Parry | E / L | Y | Y |
| Aullido (distancia) | U / G | RB / R2 | RB / R2 |
| Amuleto (barrera) | I / H | LB / L2 | LB / L2 |
| Interactuar (forja) | Arriba / W | Cruceta arriba | Cruceta arriba |
| Pausa | P / Enter | Start | Start |
| Atrás / salir | Esc / Backspace | Select | Select |
| Salir directo | Ctrl+Q | Fn+Start (Guide+Start) | Fn+Start |

## Estructura

```
port.json / Nueva Tarsia.sh     empaquetado PortMaster (runtime compartido love_11.5)
nuevatarsia/gamedata/
  conf.lua                      identidad, 640x480, vsync, sin physics/video
  main.lua                      estados, jugador, combate, forjas, HUD, probe/autoplay, dibujo
  src/graph.lua                 grafo conceptual de Nueva Tarsia (puro)
  src/pieces.lua                biblioteca de 18 salas hechas a mano (puro)
  src/assembler.lua             ensamblado con semilla + backtracking (puro)
  src/populate.lua              reglas de enemigos/cofre/altar/meta/antorchas (puro)
  src/rng.lua                   RNG determinista Park-Miller (puro)
  src/economy.lua               fragmentos, mejoras, objetos, perdida al morir (puro)
  src/run.lua                   estado de run, muerte/victoria, fragmentos (puro)
  src/enemies.lua               specs + IA de aldeano, mastin y fantasma (puro)
  src/physics.lua               AABB sobre tiles, one-way (puro)
  src/util.lua, src/scale.lua   utilidades y escalado entero (puro)
  src/input.lua                 acciones logicas teclado + GameController SDL
  src/save.lua                  guardado clave=valor atomico
  src/audio.lua                 SFX sintetizados en runtime (placeholder)
tests/run.lua                   tests puros (Lua 5.1+/5.4, sin LOVE)
```

## Probar en PC

```bash
love nueva-tarsia/nuevatarsia/gamedata
love nueva-tarsia/nuevatarsia/gamedata --probe --probe-secs 15 --autoplay
love nueva-tarsia/nuevatarsia/gamedata --probe --probe-secs 120 --autoplay --seed 7
lua tests/run.lua                              # tests puros (desde games/nueva-tarsia)
python scripts/validate_templates.py           # desde la raiz del repo
```

Flags: `--probe`, `--probe-secs N` (2–300, def. 5), `--autoplay`, `--seed N`.
Variables equivalentes: `R36S_PROBE=1`, `R36S_PROBE_SECS`, `R36S_AUTOPLAY=1`.
El probe escribe `probe.txt` y `probe.png` en el directorio de guardado (`%APPDATA%/LOVE/nuevatarsia` en Windows; `conf/` en el puerto) y sale con 0.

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
- Presupuesto interno: ≤150 entidades activas y ≤300 partículas/proyectiles. En el slice: ≤3 enemigos + 1 fantasma por sala, ≤64 chispas, ≤60 recogibles, ≤~20 proyectiles → muy por debajo.
- Sin postproceso/MSAA; transparencias limitadas a HUD, luces de antorcha/portal y chispas.

## Validación

- **PC (LÖVE 11.5 Windows, `lovec.exe`)**: ver [`STACK.md`](STACK.md) para el resultado del probe/autoplay y el detalle.
- **R36S**: pendiente de copiar el puerto y probar runtime `love_11.5`, mando, fps, guardado y soak propio de 60 min con cargador desconectado (confirmación previa del usuario).
- **Tests puros**: 4628 comprobaciones en verde (piezas, grafo, 200 semillas de ensamblado, población, economía, pérdida 50 %, save, IA de enemigos, física).

## Próximos pasos

1. Validar en R36S (probe, mando físico, audio real si se añade) y soak de 60 min en descarga.
2. Sustituir placeholders geométricos por pixel-art propio (Aseprite/GIMP, atlas, animaciones) y SFX/música reales (WAV/OGG).
3. Contenido tras validar rendimiento: más piezas, eventos/decoración, segundo bioma, más habilidades/objetos, mejora de reducción de pérdida de fragmentos, lore entre runs.
4. Ajuste de dificultad/ritmo con partidas manuales y telemetría.
