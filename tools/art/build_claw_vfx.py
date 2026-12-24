# -*- coding: utf-8 -*-
"""Genera el VFX de zarpazos de Counter Souls a partir del pack sparkling-monster-claw-rips.

Fuente (local, ignorada por git): art/vfx/claw_rips/raw/2207_w032_n002_553b_p1_553.jpg
  - Mitad izquierda -> zarpazo ligero (paso 1 ascendente; paso 2 = mismo volteado vertical).
  - Mitad derecha   -> zarpazo pesado (3 frames: aparicion, impacto, disipacion).

Salidas versionadas:
  art/vfx/claw_rips/claw_vfx.png / .gif / preview_sheet.png / preview_*.gif
  games/counter-souls/countersouls/gamedata/assets/claw_vfx.png
  games/counter-souls/countersouls/gamedata/src/claw_vfx_frames.lua
"""
from PIL import Image, ImageDraw
import numpy as np
from scipy import ndimage as ndi
import pathlib, json, sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
RAW = ROOT / "art" / "vfx" / "claw_rips" / "raw" / "2207_w032_n002_553b_p1_553.jpg"
OUT = ROOT / "art" / "vfx" / "claw_rips"
GAME_ASSETS = ROOT / "games" / "counter-souls" / "countersouls" / "gamedata" / "assets"
GAME_SRC = ROOT / "games" / "counter-souls" / "countersouls" / "gamedata" / "src"

LIGHT_W, LIGHT_H = 36, 25
HEAVY_W, HEAVY_H = 58, 40
HEAVY_FLIP = True  # True = zarpazo pesado descendente (golpe desde arriba)

# Paleta VFX: 0 transparente; 1..7 rojos/ascuas/blanco (coherente con la paleta del lobo)
PALETTE = [
    ("none", (0, 0, 0, 0)),
    ("red_dk0", (82, 10, 24, 255)),
    ("red_dk1", (146, 20, 38, 255)),
    ("red", (212, 34, 50, 255)),
    ("red_lit", (248, 78, 66, 255)),
    ("red_hi", (255, 140, 98, 255)),
    ("gold", (255, 214, 112, 255)),
    ("white", (245, 250, 255, 255)),
]
RGB = np.array([c[1][:3] for c in PALETTE], dtype=np.float32)
BRIGHT = np.array([0, 2, 3, 4, 5, 6, 7, 7], dtype=np.uint8)   # +1 nivel
FADE = np.array([0, 0, 0, 2, 3, 3, 4, 5], dtype=np.uint8)     # apaga y descarta colas oscuras


def idx_to_rgba(idx):
    out = np.zeros((idx.shape[0], idx.shape[1], 4), dtype=np.uint8)
    for i, (_, col) in enumerate(PALETTE):
        out[idx == i] = col
    return out


def load_alpha_crop():
    im = np.asarray(Image.open(RAW).convert("RGB")).astype(np.float32)
    R, G, B = im[..., 0], im[..., 1], im[..., 2]
    # alfa suave a partir del rojo (el fondo es marron oscuro ~40,15,12; el efecto es rojo/brillo)
    alpha = np.clip((R - 60.0) / 110.0, 0.0, 1.0)
    mask = (R > 150) & ((G + B) > 80)
    lbl, n = ndi.label(mask, structure=np.ones((3, 3), dtype=int))
    areas = ndi.sum(mask, lbl, index=np.arange(1, n + 1))
    big = np.isin(lbl, [i + 1 for i, a in enumerate(areas) if a > 400])
    big &= mask
    h, w = R.shape
    return im, alpha, big, w, h


def cluster_crop(im, alpha, big, x0, x1, pad=28):
    sub = big[:, x0:x1]
    ys, xs = np.where(sub)
    bx0, bx1 = max(x0, xs.min() + x0 - pad), min(x1, xs.max() + x0 + pad)
    by0, by1 = max(0, ys.min() - pad), min(im.shape[0], ys.max() + pad)
    rgb = im[by0:by1, bx0:bx1].copy()
    al = alpha[by0:by1, bx0:bx1].copy()
    al[al < 0.04] = 0.0
    return rgb * al[..., None], al  # RGB premultiplicado


def downscale_premult(rgb_pm, alpha, w, h):
    chans = []
    for c in range(3):
        ch = Image.fromarray(rgb_pm[..., c].astype(np.float32), mode="F").resize((w, h), Image.LANCZOS)
        chans.append(np.asarray(ch))
    al = np.asarray(Image.fromarray(alpha.astype(np.float32), mode="F").resize((w, h), Image.LANCZOS))
    al = np.clip(al, 0.0, 1.0)
    rgb = np.stack(chans, axis=2)
    with np.errstate(divide="ignore", invalid="ignore"):
        rgb = np.where(al[..., None] > 1e-4, rgb / np.maximum(al[..., None], 1e-4), 0.0)
    return np.clip(rgb, 0, 255), al


def to_palette(rgb, alpha, alpha_thr=0.32):
    h, w = alpha.shape
    flat = rgb.reshape(-1, 3)
    pal = RGB[1:]
    wgt = np.array([2.0, 4.0, 3.0], dtype=np.float32)
    dist = (((flat[:, None, :] - pal[None, :, :]) ** 2) * wgt).sum(axis=2)
    idx = dist.argmin(axis=1).reshape(h, w) + 1
    idx[alpha < alpha_thr] = 0
    # limpieza: pixeles sueltos de brillo bajo -> transparente
    return idx.astype(np.uint8)


def remap_frame(idx, table):
    return table[idx]


def main():
    if not RAW.is_file():
        raise SystemExit(f"falta la fuente {RAW}")
    im, alpha, big, w, h = load_alpha_crop()
    split = 3300

    # --- ligero: mitad izquierda ---
    l_rgb, l_al = cluster_crop(im, alpha, big, 0, split)
    l_rgb_s, l_al_s = downscale_premult(l_rgb, l_al, LIGHT_W, LIGHT_H)
    light_full = to_palette(l_rgb_s, l_al_s, 0.30)
    light_fade = remap_frame(light_full, FADE)
    light_up = [light_full, light_fade]
    light_down = [np.flipud(f) for f in light_up]

    # --- pesado: mitad derecha ---
    r_rgb, r_al = cluster_crop(im, alpha, big, split, w)
    r_rgb_s, r_al_s = downscale_premult(r_rgb, r_al, HEAVY_W, HEAVY_H)
    heavy_full = to_palette(r_rgb_s, r_al_s, 0.30)
    heavy_bright = remap_frame(heavy_full, BRIGHT)
    heavy_fade = remap_frame(heavy_full, FADE)
    heavy = [heavy_full, heavy_bright, heavy_fade]
    heavy_alt = [np.flipud(f) for f in heavy]
    if HEAVY_FLIP:
        heavy = heavy_alt

    # --- hoja: fila unica con 1 px de separacion ---
    frames = {}
    x = 0
    sheet_h = max(LIGHT_H, HEAVY_H)

    def place(name, arr):
        nonlocal x
        h_, w_ = arr.shape
        frames[name] = {"x": x, "y": 0, "w": int(w_), "h": int(h_), "arr": arr}
        x += w_ + 1

    for i, fr in enumerate(light_up):
        place(f"light_up_{i}", fr)
    for i, fr in enumerate(light_down):
        place(f"light_down_{i}", fr)
    for i, fr in enumerate(heavy):
        place(f"heavy_{i}", fr)
    sheet_w = x - 1
    sheet = np.zeros((sheet_h, sheet_w), dtype=np.uint8)
    for f in frames.values():
        sheet[0:f["h"], f["x"]:f["x"] + f["w"]] = f["arr"]
    sheet_img = Image.fromarray(idx_to_rgba(sheet), "RGBA")
    OUT.mkdir(parents=True, exist_ok=True)
    GAME_ASSETS.mkdir(parents=True, exist_ok=True)
    sheet_img.save(OUT / "claw_vfx.png")
    sheet_img.save(GAME_ASSETS / "claw_vfx.png")

    # --- metadatos Lua ---
    def frames_lua(names):
        return ", ".join("{{ {x}, {y}, {w}, {h} }}".format(**{k: frames[n][k] for k in ("x", "y", "w", "h")}) for n in names)

    lua = []
    lua.append("-- Generado por tools/art/build_claw_vfx.py. No editar a mano.")
    lua.append("-- VFX de zarpazos (ligero desde la variante izquierda del pack, pesado desde la derecha).")
    lua.append("return {")
    lua.append('  image = "assets/claw_vfx.png",')
    lua.append(f"  sheet_w = {sheet_w}, sheet_h = {sheet_h},")
    lua.append("  animations = {")
    lua.append(f"    light_up = {{ fps = 20, offset_x = 18, offset_y = -1, frames = {{ {frames_lua(['light_up_0', 'light_up_1'])} }} }},")
    lua.append(f"    light_down = {{ fps = 20, offset_x = 18, offset_y = -1, frames = {{ {frames_lua(['light_down_0', 'light_down_1'])} }} }},")
    lua.append(f"    heavy = {{ fps = 14, offset_x = 27, offset_y = -2, frames = {{ {frames_lua(['heavy_0', 'heavy_1', 'heavy_2'])} }} }},")
    lua.append("  },")
    lua.append("}")
    lua.append("")
    tex = "\n".join(lua)
    (GAME_SRC / "claw_vfx_frames.lua").write_text(tex, encoding="utf-8", newline="\n")
    (OUT / "claw_vfx_frames.lua").write_text(tex, encoding="utf-8", newline="\n")

    # paleta de referencia (JSON)
    pal = {
        "name": "Counter Souls - Claw VFX",
        "colors": [{"index": i, "name": n, "rgb": list(c[:3]), "hex": "#{:02x}{:02x}{:02x}".format(*c[:3])}
                   for i, (n, c) in enumerate(PALETTE)],
    }
    (OUT / "claw_vfx_palette.json").write_text(json.dumps(pal, indent=2) + "\n", encoding="utf-8", newline="\n")

    # --- previews ---
    scale = 6
    entries = [
        ("light_up", [frames["light_up_0"]["arr"], frames["light_up_1"]["arr"]]),
        ("light_down", [frames["light_down_0"]["arr"], frames["light_down_1"]["arr"]]),
        ("heavy", heavy),
    ]
    cell_w = max(LIGHT_W, HEAVY_W) * scale + 8
    cell_h = max(LIGHT_H, HEAVY_H) * scale
    maxf = 3
    pv = Image.new("RGB", (120 + maxf * (cell_w + 6), len(entries) * (cell_h + 20) + 10), (18, 17, 32))
    dr = ImageDraw.Draw(pv)
    for r, (name, arrs) in enumerate(entries):
        y0 = 8 + r * (cell_h + 20)
        dr.text((8, y0 + 10), name, fill=(240, 235, 250))
        dr.text((8, y0 + 34), f"{len(arrs)} frames", fill=(170, 164, 195))
        for c, arr in enumerate(arrs):
            big = Image.fromarray(idx_to_rgba(arr), "RGBA").resize((arr.shape[1] * scale, arr.shape[0] * scale), Image.NEAREST)
            x0 = 120 + c * (cell_w + 6)
            pv.paste(big, (x0, y0 + (cell_h - big.height)), big)
    pv.save(OUT / "preview_sheet.png")

    # previews animados (en bucle) sobre fondo del juego
    for name, arrs in entries:
        gifs = []
        seq = arrs + (arrs[-2::-1] if len(arrs) > 1 else [])
        for arr in seq:
            canvas = Image.new("RGB", (arr.shape[1] * scale, arr.shape[0] * scale), (20, 18, 36))
            big = Image.fromarray(idx_to_rgba(arr), "RGBA").resize(canvas.size, Image.NEAREST)
            canvas.paste(big, (0, 0), big)
            gifs.append(canvas.convert("P", palette=Image.ADAPTIVE, colors=32))
        gifs[0].save(OUT / f"preview_{name}.gif", save_all=True, append_images=gifs[1:], duration=70, loop=0)

    # preview alternativo del pesado sin voltear (para comparar)
    alt_pv = Image.new("RGB", (HEAVY_W * scale + 8, HEAVY_H * scale + 8), (20, 18, 36))
    alt = Image.fromarray(idx_to_rgba(heavy_alt[0]), "RGBA").resize((HEAVY_W * scale, HEAVY_H * scale), Image.NEAREST)
    alt_pv.paste(alt, (4, 4), alt)
    alt_pv.save(OUT / "preview_heavy_unflipped.png")

    print("hoja VFX:", sheet_img.size, "frames:", len(frames))
    for n in ("light_up_0", "light_down_0", "heavy_0"):
        f = frames[n]
        print(" ", n, f["w"], "x", f["h"], "px:", int((f["arr"] > 0).sum()), "pixeles")


if __name__ == "__main__":
    main()
