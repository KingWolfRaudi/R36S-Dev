# Counter Souls — Controles (PC / Windows y R36S)

![Mapeo de mando Xbox](../../art/ui/controls_xbox.png)

Diagrama: [`art/ui/controls_xbox.png`](../../art/ui/controls_xbox.png) (generado con `tools/art/controls_diagram.py`).

## Mando (Xbox / SDL GameController)

El juego lee el mando por **SDL GameController** (`isGamepad`). Funcionan mandos Xbox/XInput, Xbox 360, DualShock/DualSense, Switch Pro y genéricos con mapeo SDL. En R36S el mando aparece como `r36s_Gamepad`.

| Acción | Botón (Xbox / SDL) | R36S (logical) | Alternativa teclado |
|---|---|---|---|
| Mover | Stick izquierdo / cruceta izquierda | Stick / cruceta | Flechas o A / D |
| Escalera (subir/bajar) | Cruceta arriba/abajo en el hueco | Arriba/Abajo | Arriba/Abajo o W/S (A salta y suelta) |
| Correr | **Doble toque + mantener** la dirección (ventana 0,28 s) | Igual | Igual |
| Saltar / confirmar | **A** (en el aire: **doble salto** en bolita) | A (derecha, `a`) | Z / Espacio / C (segundo toque en el aire: doble salto) |
| Garra (combo de 3) | **X** | X (arriba, `x`) | X / J / V |
| Rodada (bolita, i-frames) / cerrar | **B** | B (abajo, `b`) | Shift izq. / B / K |
| Parry | **Y** | Y (izquierda, `y`) | E / L |
| Aullido Lejano (distancia) | **RB** o **R2** | RB / R2 | U / G |
| Amuleto de Sal (barrera) | **LB** o **L2** | LB / L2 | I / H |
| Interactuar con la Forja | Cruceta arriba | Cruceta arriba | Arriba / W |
| Pausa | **Start** | Start | P / Enter |
| Atrás / salir desde pausa | **Back / Select** | Select | Esc / Backspace |
| Salir directo al escritorio | **Guide + Start** | Fn + Start | Ctrl + Q |

Notas:
- **Combo de garrazos** (X): 1.º mano izquierda (ligero), 2.º mano derecha (ligero opuesto), 3.º mano izquierda (**pesado**: ×2 daño, más alcance, aturde 0,3 s). Pulsa X en cada paso o mantenlo para encadenar; pulsar durante un ataque queda en buffer. Tras un ligero hay 0,30 s de gracia para seguir el combo; tras el pesado se reinicia. No se camina durante el garrazo: cada paso tiene su pequeño avance. **Giro entre garrazos**: durante la recuperación de cada golpe puedes girar hacia la dirección pulsada (sin caminar) y el siguiente garrazo sale hacia el nuevo lado; en viento+activo la postura queda fijada.
- **Correr**: pulsa y suelta la dirección, y vuelve a pulsarla y mantenerla en menos de 0,28 s. Al soltar o cambiar de dirección se vuelve a caminar. El botín/golpe cancela la carrera.
- **Rodada** (B): el lobo se hace bolita, gira y se levanta (0,32 s, invulnerable mientras rueda).
- **Doble salto**: pulsa A otra vez en el aire; el lobo se convierte en bolita girando y da un segundo impulso. Al tocar suelo se recupera.
- Los gatillos **L2/R2** se leen como ejes SDL (umbral > 0,5), no como botones; por eso comparten acción con LB/RB.
- **Interactuar** es solo cruceta arriba (teclado: Arriba / W). El stick hacia arriba no abre la forja.
- **Escaleras y trampillas**: en los huecos con escalera (`H` entre salas) sube/baja con Arriba/Abajo (cruceta o stick); al llegar al suelo sale solo. En una trampilla del suelo (`h`) pulsa Abajo para bajar; Arriba para subir. **A** salta y suelta la escalera; una dirección horizontal también te suelta. Las puertas laterales se cruzan caminando; si la sala tiene enemigos, se cierran con una reja roja hasta limpiarla.

## Menús

| Pantalla | Acciones |
|---|---|
| **Forja de Alma** | Cruceta/stick arriba-abajo: elegir. **A**: comprar la mejora/objeto seleccionado. **B** (o Start / Select): cerrar. |
| **Pausa** | **A** o **Start**: continuar. **Select / Back**: salir al escritorio. |
| **Reinvocación (muerte)** | **A** o **Start**: nueva invocación. **Select / Back**: salir. |
| **Puerta del Averno (victoria)** | **A**: nueva invocación. **Start / Select**: salir. |

## Cómo comprobar que el mando se detecta

Lanza el juego con `--probe --probe-secs 5` (o `--autoplay`). El archivo `probe.txt` se escribe en:
- ejecutable Windows fusionado (`Counter Souls.exe`): `%APPDATA%\countersouls\`
- `love gamedata` o `.love` suelto: `%APPDATA%\LOVE\countersouls\`

Incluye:

```
joystick_count=1
input_mode=gamepad
joystick=Xbox 360 Controller is_gamepad=true
```

- `input_mode=gamepad`: mando reconocido por SDL GameController; usa la tabla de arriba.
- `input_mode=raw`: mando no reconocido como GameController; se usa el fallback crudo (A=saltar, B=rodada, X=garra, Y=parry, LB=amuleto, RB=aullido, Back=atrás, Start=pausa, cruceta arriba=interactuar).
- `input_mode=keyboard`: no hay mando conectado; se juega con teclado.

## Resumen de una línea

**Mover** stick/cruceta · **Arriba/Abajo** escalera o forja · **A** saltar/confirmar · **X** garra · **B** rodada/cerrar · **Y** parry · **RB/R2** aullido · **LB/L2** amuleto · **Start** pausa · **Select** atrás/salir · **Fn+Start** salir.
