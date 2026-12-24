# -*- coding: utf-8 -*-
"""Base del hombre lobo: limpia -> reduce a pixel-art -> paleta maestra -> frame 48x32 mirando a la derecha."""
from PIL import Image
import numpy as np
import pathlib, json

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "art" / "werewolf"

# Paleta maestra del hombre lobo (16 colores, indices estables).
PALETTE = [
    ("none",     (0, 0, 0, 0)),
    ("outline",  (7, 7, 15, 255)),
    ("fur_dk0",  (24, 32, 54, 255)),
    ("fur_dk1",  (42, 55, 86, 255)),
    ("fur_mid",  (66, 86, 126, 255)),
    ("fur_lit",  (108, 132, 172, 255)),
    ("fur_hi",   (162, 184, 214, 255)),
    ("ice",      (215, 228, 242, 255)),
    ("white",    (245, 250, 255, 255)),
    ("red_dk0",  (82, 10, 24, 255)),
    ("red_dk1",  (146, 20, 38, 255)),
    ("red",      (212, 34, 50, 255)),
    ("red_lit",  (248, 78, 66, 255)),
    ("red_hi",   (255, 140, 98, 255)),
    ("eye",      (255, 66, 84, 255)),
    ("shadow",   (12, 12, 22, 255)),
]
# Indices de color para mapa ASCII (se excluye none=0)
CHARS = [".", "#", "a", "b", "c", "d", "e", "f", "w", "r", "s", "R", "L", "H", "E", "x"]
RGB = np.array([c[1][:3] for c in PALETTE], dtype=np.float32)

FRAME_W, FRAME_H = 48, 32
PIVOT_X = 24          # centro de pies en el frame
BASE_W, BASE_H = 29, 30
PIVOT_BASE_X = 15     # centro de pies en el bbox ya espejado (0-based, aprox)


def map_to_palette(rgb, alpha):
    h, w = alpha.shape
    px = rgb.astype(np.float32)
    wgt = np.array([2.0, 4.0, 3.0], dtype=np.float32)
    flat = px.reshape(-1, 3)
    pal = RGB[1:]
    dist = (((flat[:, None, :] - pal[None, :, :]) ** 2) * wgt).sum(axis=2)
    idx = dist.argmin(axis=1).reshape(h, w) + 1
    out = np.zeros((h, w), dtype=np.uint8)
    a = alpha > 120
    out[a] = idx[a]
    return out


def idx_to_rgba(idx):
    rgba = np.zeros((idx.shape[0], idx.shape[1], 4), dtype=np.uint8)
    for i, (_, col) in enumerate(PALETTE):
        rgba[idx == i] = col
    return rgba


def build_base_idx():
    img = Image.open(OUT / "concept_clean.png").convert("RGBA")
    crop = img.crop(img.getchannel("A").getbbox())
    small = crop.resize((BASE_W, BASE_H), Image.LANCZOS)
    # espejo horizontal: el concept mira a la izquierda; el juego base mira a la derecha
    small = small.transpose(Image.FLIP_LEFT_RIGHT)
    px = np.asarray(small).astype(np.float32)
    idx_small = map_to_palette(px[..., :3], px[..., 3])
    frame = np.zeros((FRAME_H, FRAME_W), dtype=np.uint8)
    x0 = PIVOT_X - PIVOT_BASE_X
    y0 = FRAME_H - BASE_H
    frame[y0:y0 + BASE_H, x0:x0 + BASE_W] = idx_small
    return frame


if __name__ == "__main__":
    idx = build_base_idx()
    Image.fromarray(idx_to_rgba(idx), "RGBA").save(OUT / "base_frame.png")
    with open(OUT / "base_frame.txt", "w", encoding="utf-8", newline="\n") as f:
        for row in idx:
            f.write("".join(CHARS[int(v)] for v in row) + "\n")    # preview grande sobre fondo del juego
    big = Image.fromarray(idx_to_rgba(idx), "RGBA").resize((FRAME_W * 12, FRAME_H * 12), Image.NEAREST)
    bg = Image.new("RGB", big.size, (18, 17, 32))
    bg.paste(big, (0, 0), big)
    bg.save(OUT / "base_frame_preview.png")
    print("\n".join("".join(CHARS[int(v)] for v in row) for row in idx))
