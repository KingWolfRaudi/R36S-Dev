# -*- coding: utf-8 -*-
"""Limpia el fondo de tablero incrustado y la linea de suelo del concept del hombre lobo."""
from PIL import Image
import numpy as np
from scipy import ndimage as ndi
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "art" / "concept" / "werewolf_concept.jpg"
OUT = ROOT / "art" / "werewolf"
OUT.mkdir(parents=True, exist_ok=True)

im = Image.open(SRC).convert("RGB")
a = np.asarray(im).astype(np.int16)
R, G, B = a[..., 0], a[..., 1], a[..., 2]
mx = a.max(axis=2)
mn = a.min(axis=2)
sat = mx - mn

# Candidato a fondo: cuadros blanco y gris azulado (con tolerancia a artefactos JPEG).
light_white = (mn >= 198) & (sat <= 34)
gray = (R >= 92) & (R <= 178) & (G >= R - 4) & (B >= G - 4) & ((B - R) >= 4) & ((B - R) <= 48) & (sat <= 42)
candidate = light_white | gray

four = np.array([[0, 1, 0], [1, 1, 1], [0, 1, 0]])
lbl, n = ndi.label(candidate, structure=four)
border = np.unique(np.concatenate([lbl[0, :], lbl[-1, :], lbl[:, 0], lbl[:, -1]]))
border = border[border != 0]
bg = np.isin(lbl, border)

# Huecos de fondo encerrados por la silueta (huecos entre brazos/piernas): componentes candidatos
# grandes no conectados al borde. Se excluyen los brillos blancos/hielo del personaje (mas pequeños).
for comp in range(1, n + 1):
    if comp in border:
        continue
    area = int((lbl == comp).sum())
    if area >= 10000:
        bg |= (lbl == comp)

# Halo claro pegado al fondo (solo pixeles muy claros/neutros, no el pelaje azulado ni el rojo)
fg = ~bg
bg_d1 = ndi.binary_dilation(bg, iterations=1)
bg_d2 = ndi.binary_dilation(bg, iterations=2)
halo = bg_d1 & fg & (mn >= 150) & (sat <= 60)
halo2 = bg_d2 & fg & (mn >= 185) & (sat <= 30)
bg |= halo | halo2
alpha = (~bg).astype(np.uint8) * 255

# Recorte de la linea de suelo (barra negra horizontal con blobs) conservando las patas/garras.
# Filas 930..979: solo se conservan las zonas de las dos patas.
# Filas >=980: solo garras derechas.
ys, xs = np.where(alpha > 0)
for y in range(928, im.height):
    for x in range(im.width):
        if alpha[y, x] == 0:
            continue
        keep = False
        if 904 <= y <= 979:
            if 205 <= x <= 318 or 680 <= x <= 838:
                keep = True
        elif y >= 980:
            if 680 <= x <= 838:
                keep = True
        if not keep:
            alpha[y, x] = 0
# Recorta el bloque de suelo que queda bajo las patas (linea horizontal dentro de las cajas):
# por debajo de y=976 solo se conservan garras derechas; las patas izquierdas acaban en 976.
alpha[977:, 0:680] = 0

# Elimina componentes sueltos pequenos (ruido JPEG en bordes)
lbl2, n2 = ndi.label(alpha > 0, structure=np.ones((3, 3), dtype=int))
areas = ndi.sum(alpha > 0, lbl2, index=np.arange(1, n2 + 1))
for i, area in enumerate(areas, start=1):
    if area < 400:
        alpha[lbl2 == i] = 0

rgba = np.dstack([a.astype(np.uint8), alpha])
Image.fromarray(rgba, "RGBA").save(OUT / "concept_clean.png")
prev = Image.new("RGB", im.size, (255, 0, 255))
prev.paste(Image.fromarray(rgba, "RGBA"), (0, 0), Image.fromarray(rgba, "RGBA"))
prev.save(OUT / "concept_clean_preview.jpg", quality=92)
ys, xs = np.where(alpha > 0)
print("bbox limpio:", xs.min(), ys.min(), xs.max(), ys.max())
