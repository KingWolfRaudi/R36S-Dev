# -*- coding: utf-8 -*-
"""Genera el diagrama de mapeo de mando de Counter Souls (art/ui/controls_xbox.png)."""
from PIL import Image, ImageDraw, ImageFont
import pathlib, math

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "art" / "ui"
OUT.mkdir(parents=True, exist_ok=True)

S = 2  # supersampling
W, H = 1100, 700
img = Image.new("RGB", (W * S, H * S), (15, 14, 28))
d = ImageDraw.Draw(img)


def F(size, bold=False):
    name = "arialbd.ttf" if bold else "arial.ttf"
    try:
        return ImageFont.truetype(name, size * S)
    except Exception:
        return ImageFont.load_default()


def P(x, y):
    return (int(x * S), int(y * S))


def rr(x0, y0, x1, y1, r, fill=None, outline=None, width=1):
    d.rounded_rectangle([x0 * S, y0 * S, x1 * S, y1 * S], radius=r * S, fill=fill, outline=outline, width=max(1, int(width * S)))


def text(x, y, s, size=16, fill=(235, 232, 245), bold=False, anchor="la"):
    d.text(P(x, y), s, font=F(size, bold), fill=fill, anchor=anchor)


def centered(x, y, s, size=16, fill=(235, 232, 245), bold=False):
    text(x, y, s, size, fill, bold, "mm")


def line(x0, y0, x1, y1, col=(120, 112, 150), width=1.5):
    d.line([P(x0, y0), P(x1, y1)], fill=col, width=max(1, int(width * S)))


def circle(cx, cy, r, fill=None, outline=None, width=1):
    d.ellipse([(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S], fill=fill, outline=outline, width=max(1, int(width * S)))


def rotated_ellipse(cx, cy, w, h, angle, fill):
    layer = Image.new("RGBA", (int(w * 1.6 * S), int(h * 1.6 * S)), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    lw, lh = int(w * 1.6 * S), int(h * 1.6 * S)
    ld.ellipse([(lw - w * S) / 2, (lh - h * S) / 2, (lw + w * S) / 2, (lh + h * S) / 2], fill=fill)
    layer = layer.rotate(angle, resample=Image.BICUBIC)
    px, py = int(cx * S - lw / 2), int(cy * S - lh / 2)
    img.paste(layer, (px, py), layer)


# Fondo y cabecera
rr(16, 16, W - 16, H - 16, 18, fill=(18, 17, 34), outline=(72, 64, 104), width=2)
text(W / 2, 40, "COUNTER SOULS", 30, (255, 214, 112), True, "mm")
text(W / 2, 68, "Mapeo de mando — Xbox / SDL GameController (PC y R36S)", 15, (196, 190, 222), False, "mm")

# Cuerpo del mando
BODY = (42, 40, 68)
EDGE = (112, 104, 152)
rotated_ellipse(338, 372, 138, 238, 20, BODY)
rotated_ellipse(762, 372, 138, 238, -20, BODY)
rr(300, 192, 800, 392, 78, fill=BODY)
# contorno del cuerpo
rr(300, 192, 800, 392, 78, outline=EDGE, width=2.5)

# Gatillos L2/R2
rr(318, 108, 432, 154, 20, fill=(58, 52, 92), outline=EDGE, width=2)
rr(668, 108, 782, 154, 20, fill=(58, 52, 92), outline=EDGE, width=2)
centered(375, 131, "L2", 17, (245, 238, 255), True)
centered(725, 131, "R2", 17, (245, 238, 255), True)
# Bumpers LB/RB
rr(292, 160, 430, 194, 16, fill=(52, 48, 84), outline=EDGE, width=2)
rr(670, 160, 808, 194, 16, fill=(52, 48, 84), outline=EDGE, width=2)
centered(361, 177, "LB", 17, (245, 238, 255), True)
centered(739, 177, "RB", 17, (245, 238, 255), True)

# Stick izquierdo
circle(400, 250, 34, fill=(28, 27, 48), outline=(150, 142, 190), width=2)
circle(400, 250, 17, fill=(66, 62, 100), outline=(180, 172, 212), width=1.5)
# Cruceta
rr(384, 300, 416, 368, 8, fill=(30, 29, 52), outline=(150, 142, 190), width=2)
rr(366, 318, 434, 350, 8, fill=(30, 29, 52), outline=(150, 142, 190), width=2)
rr(392, 326, 408, 342, 4, fill=(86, 80, 124))
# Botones centrales Back/Guide/Start
rr(490, 208, 522, 230, 10, fill=(52, 48, 84), outline=EDGE, width=2)
rr(578, 208, 610, 230, 10, fill=(52, 48, 84), outline=EDGE, width=2)
circle(550, 219, 15, fill=(70, 62, 108), outline=EDGE, width=2)
text(506, 195, "Back", 11, (200, 194, 225), False, "mm")
text(594, 195, "Start", 11, (200, 194, 225), False, "mm")
text(550, 189, "Guide", 11, (200, 194, 225), False, "mm")

# Botones ABXY
BX, BY = 674, 252
circle(674, 252, 60, fill=(27, 26, 46), outline=(80, 74, 112), width=2)
circle(BX, BY - 42, 21, fill=(236, 196, 54))
circle(BX - 42, BY, 21, fill=(64, 132, 236))
circle(BX + 42, BY, 21, fill=(226, 66, 66))
circle(BX, BY + 42, 21, fill=(70, 190, 108))
centered(BX, BY - 42, "Y", 19, (20, 18, 32), True)
centered(BX - 42, BY, "X", 19, (20, 18, 32), True)
centered(BX + 42, BY, "B", 19, (255, 255, 255), True)
centered(BX, BY + 42, "A", 19, (20, 18, 32), True)

# Etiquetas izquierda
text(42, 246, "Mover", 20, (255, 214, 112), True)
text(42, 272, "Stick izquierdo o cruceta", 15, (214, 208, 235))
text(42, 292, "Doble toque + mantener: correr (4 patas)", 14, (150, 220, 170))
line(206, 268, 362, 250)

text(42, 330, "Forja de Alma", 20, (255, 214, 112), True)
text(42, 356, "Cruceta arriba (interactuar)", 15, (214, 208, 235))
line(250, 352, 372, 320)

text(42, 428, "LB o L2", 20, (110, 220, 255), True)
text(42, 454, "Amuleto de Sal (barrera)", 15, (214, 208, 235))
line(160, 446, 330, 178)
line(160, 446, 722, 132)

text(42, 520, "Guía rápida", 18, (255, 214, 112), True)
text(42, 548, "Start: pausa", 15, (224, 218, 240))
text(42, 572, "Back / Select: atrás o salir", 15, (224, 218, 240))
text(42, 596, "Guide + Start (Fn+Start en R36S): salir", 15, (224, 218, 240))

# Etiquetas derecha
text(882, 208, "Y", 24, (236, 196, 54), True, "mm")
text(900, 208, "Parry", 18, (240, 234, 250), True)
text(852, 250, "X", 24, (96, 156, 244), True, "mm")
text(868, 242, "Combo 3 garrazos", 16, (240, 234, 250), True)
text(868, 262, "izq -> der -> pesado", 12, (170, 190, 230))
text(968, 250, "B", 24, (240, 100, 100), True, "mm")
text(982, 250, "Rodada", 18, (240, 234, 250), True)
line(738, 250, 820, 250)
text(900, 300, "A: Saltar /", 18, (120, 220, 150), True)
text(900, 324, "confirmar", 18, (120, 220, 150), True)
text(900, 348, "En el aire: doble salto", 14, (150, 220, 170))
line(716, 294, 894, 308)
line(744, 126, 962, 126)
text(966, 120, "RB o R2", 20, (110, 220, 255), True)
text(966, 146, "Aullido Lejano", 15, (214, 208, 235))
text(966, 168, "(distancia)", 15, (214, 208, 235))

# Pie: teclado y menús
rr(42, 628, W - 42, 676, 12, fill=(26, 24, 46), outline=(64, 58, 94), width=1.5)
text(W / 2, 646, "Forja: arriba/abajo elige · A compra · B cierra     |     Teclado: WASD/flechas mover · Z saltar · X combo 3 garrazos · Shift rodada · E parry · U aullido · I amuleto · P pausa · Esc atrás",
     13, (200, 194, 225), False, "mm")

out = img.resize((W, H), Image.LANCZOS)
out.save(OUT / "controls_xbox.png")
print("guardado", OUT / "controls_xbox.png", out.size)
