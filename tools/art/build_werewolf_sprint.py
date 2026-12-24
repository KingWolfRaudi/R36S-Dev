# -*- coding: utf-8 -*-
"""Galope a cuatro patas de Counter Souls (hoja aparte; el lobo de pie sigue en werewolf.png).

Fuente: art/concept/werewolf_sprint_concept_v2.jpg (pixel-art del lobo corriendo a cuatro patas).
Genera 8 frames de galope en celdas 64x36 (pivote 32,36) y hoja assets/werewolf_sprint.png.
"""
from PIL import Image, ImageDraw
import numpy as np
from scipy import ndimage as ndi
import pathlib, math, sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import werewolf_base as WB

SRC = ROOT / "art" / "concept" / "werewolf_sprint_concept_v2.jpg"
OUT = ROOT / "art" / "werewolf_sprint"
GAME_ASSETS = ROOT / "games" / "counter-souls" / "countersouls" / "gamedata" / "assets"
GAME_SRC = ROOT / "games" / "counter-souls" / "countersouls" / "gamedata" / "src"

CELL_W, CELL_H = 64, 36
CONTENT_W, CONTENT_H = 56, 30
ORIGIN_X, ORIGIN_Y = 32, 34
N_FRAMES = 8
FPS = 18


def clean_and_downscale():
    a = np.asarray(Image.open(SRC).convert("RGB")).astype(np.float32)
    h, w, _ = a.shape
    mn = a.min(axis=2)
    sat = a.max(axis=2) - mn
    cand = (mn >= 230) & (sat <= 26)
    four = np.array([[0, 1, 0], [1, 1, 1], [0, 1, 0]])
    lbl, n = ndi.label(cand, structure=four)
    border = np.unique(np.concatenate([lbl[0, :], lbl[-1, :], lbl[:, 0], lbl[:, -1]]))
    border = border[border != 0]
    bg = np.isin(lbl, border)
    areas = ndi.sum(cand, lbl, index=np.arange(1, n + 1))
    for comp in range(1, n + 1):
        if comp not in border and areas[comp - 1] > 2000:
            bg |= (lbl == comp)
    fg = ~bg
    lbl2, n2 = ndi.label(fg, structure=np.ones((3, 3), dtype=int))
    ar = ndi.sum(fg, lbl2, index=np.arange(1, n2 + 1))
    main = lbl2 == (int(np.argmax(ar)) + 1)
    # quitar linea de suelo/dust (gris azulado ~82,89,110) y quedarse solo con patas apoya das
    for y in range(700, h):
        for x in range(w):
            if not main[y, x]:
                continue
            c0, c1, c2 = a[y, x]
            is_line = abs(c0 - 82) < 26 and abs(c1 - 89) < 26 and abs(c2 - 110) < 28
            if y >= 734:
                keep = (140 <= x <= 255 and y <= 756) or (415 <= x <= 575 and y <= 760)
                if not keep or (is_line and y >= 738):
                    main[y, x] = False
            elif is_line and y >= 720:
                main[y, x] = False
    main[:270, :] = False
    ys, xs = np.where(main)
    by0, by1 = ys.min(), ys.max() + 1
    bx0, bx1 = xs.min(), xs.max() + 1
    alpha = main[by0:by1, bx0:bx1].astype(np.float32)
    rgb = a[by0:by1, bx0:bx1] * alpha[..., None]
    chans = []
    for c in range(3):
        ch = np.asarray(Image.fromarray(rgb[..., c].astype(np.float32), mode="F").resize((CONTENT_W, CONTENT_H), Image.LANCZOS))
        chans.append(ch)
    al = np.clip(np.asarray(Image.fromarray(alpha, mode="F").resize((CONTENT_W, CONTENT_H), Image.LANCZOS)), 0, 1)
    rgb_s = np.stack(chans, axis=2)
    with np.errstate(divide="ignore", invalid="ignore"):
        rgb_s = np.where(al[..., None] > 1e-4, rgb_s / np.maximum(al[..., None], 1e-4), 0.0)
    rgb_s = np.clip(rgb_s, 0, 255)
    flat = rgb_s.reshape(-1, 3)
    pal = WB.RGB[1:]
    wgt = np.array([2.0, 4.0, 3.0], dtype=np.float32)
    idx = ((((flat[:, None, :] - pal[None, :, :]) ** 2) * wgt).sum(axis=2).argmin(axis=1).reshape(CONTENT_H, CONTENT_W) + 1).astype(np.uint8)
    idx[al < 0.32] = 0
    frame = np.zeros((CELL_H, CELL_W), dtype=np.uint8)
    frame[4:4 + CONTENT_H, 4:4 + CONTENT_W] = idx
    # limpiar pixeles sueltos (esquirlas de la linea de suelo)
    lbl3, n3 = ndi.label(frame > 0, structure=np.ones((3, 3), dtype=int))
    for comp in range(1, n3 + 1):
        if int((lbl3 == comp).sum()) < 5:
            frame[lbl3 == comp] = 0
    return frame


def blit_nonzero(dst, block, x0, y0, dx, dy):
    h, w = block.shape
    for yy in range(h):
        ty = y0 + yy + dy
        if ty < 0 or ty >= CELL_H:
            continue
        row = block[yy]
        for xx in range(w):
            v = row[xx]
            if v == 0:
                continue
            tx = x0 + xx + dx
            if 0 <= tx < CELL_W:
                dst[ty, tx] = v


def move_region(frame, x0, x1, y0, y1, dx, dy):
    block = frame[y0:y1, x0:x1].copy()
    frame[y0:y1, x0:x1] = 0
    blit_nonzero(frame, block, x0, y0, dx, dy)


def shift_frame(frame, dx, dy):
    out = np.zeros_like(frame)
    blit_nonzero(out, frame, 0, 0, dx, dy)
    return out


# factor de "recogida" (0 = extendido como el concept, 1 = patas recogidas bajo el cuerpo)
GATHER = [0.0, 0.25, 0.65, 1.0, 1.0, 0.65, 0.25, 0.0]


def make_frames(base):
    frames = []
    for k in range(N_FRAMES):
        phase = 2.0 * math.pi * k / N_FRAMES
        g = GATHER[k]
        fr = base.copy()
        # cola ondeando
        tdx = int(round(1.6 * math.sin(phase + 0.9)))
        tdy = int(round(1.6 * math.sin(phase + 2.0)))
        move_region(fr, 3, 13, 9, 19, tdx, tdy)
        # patas traseras: de extendidas atras (0) a recogidas adelante (+6 px)
        hdx = int(round(6.0 * g))
        hdy = -2 if g >= 0.9 else (-1 if g >= 0.5 else 0)
        move_region(fr, 8, 36, 25, 36, hdx, hdy)
        # patas delanteras: de estiradas adelante (0) a recogidas atras (-6 px)
        fdx = -int(round(6.0 * g))
        fdy = -2 if g >= 0.9 else (-1 if g >= 0.5 else 0)
        move_region(fr, 43, 64, 22, 36, fdx, fdy)
        # salto del cuerpo: se eleva cuando va recogido
        by = -1 if g >= 0.5 else 0
        if by:
            fr = shift_frame(fr, 0, by)
        frames.append(fr)
    return frames


def export(base, frames):
    OUT.mkdir(parents=True, exist_ok=True)
    GAME_ASSETS.mkdir(parents=True, exist_ok=True)
    fdir = OUT / "frames"
    fdir.mkdir(exist_ok=True)
    for old in fdir.glob("sprint_*.png"):
        old.unlink()
    for i, fr in enumerate(frames):
        Image.fromarray(WB.idx_to_rgba(fr), "RGBA").save(fdir / f"sprint_{i}.png")
    sheet = np.zeros((CELL_H, CELL_W * len(frames)), dtype=np.uint8)
    for i, fr in enumerate(frames):
        sheet[:, i * CELL_W:(i + 1) * CELL_W] = fr
    sheet_img = Image.fromarray(WB.idx_to_rgba(sheet), "RGBA")
    sheet_img.save(OUT / "werewolf_sprint_sheet.png")
    sheet_img.save(GAME_ASSETS / "werewolf_sprint.png")
    (OUT / "base_frame.png").write_bytes((OUT / "base_frame.png").read_bytes())

    lua = []
    lua.append("-- Generado por tools/art/build_werewolf_sprint.py. No editar a mano.")
    lua.append("-- Galope a cuatro patas (correr con doble toque + mantener). El lobo de pie sigue en werewolf.png.")
    lua.append("return {")
    lua.append('  image = "assets/werewolf_sprint.png",')
    lua.append(f"  cell_w = {CELL_W}, cell_h = {CELL_H}, cols = {len(frames)}, rows = 1,")
    lua.append(f"  origin_x = {ORIGIN_X}, origin_y = {ORIGIN_Y},")
    lua.append("  animations = {")
    nums = ", ".join(str(i + 1) for i in range(len(frames)))
    lua.append(f"    sprint = {{ fps = {FPS}, loop = true, frames = {{ {nums} }} }},")
    lua.append("  },")
    lua.append("}")
    lua.append("")
    text = "\n".join(lua)
    (GAME_SRC / "werewolf_sprint_frames.lua").write_text(text, encoding="utf-8", newline="\n")
    (OUT / "werewolf_sprint_frames.lua").write_text(text, encoding="utf-8", newline="\n")
    print("hoja:", sheet_img.size, "frames:", len(frames), "-> assets/werewolf_sprint.png")


def preview(base, frames):
    # preview 8 frames a 8x
    s = 8
    cols = 4
    rows = (N_FRAMES + cols - 1) // cols
    sheet = Image.new("RGB", (cols * (CELL_W * s + 4) + 4, rows * (CELL_H * s + 18) + 4), (12, 11, 22))
    dr = ImageDraw.Draw(sheet)
    for i, fr in enumerate(frames):
        x = 4 + (i % cols) * (CELL_W * s + 4)
        y = 4 + (i // cols) * (CELL_H * s + 18)
        bg = Image.new("RGB", (CELL_W * s, CELL_H * s), (20, 18, 36))
        ImageDraw.Draw(bg).rectangle([0, CELL_H * s - 2 * s, CELL_W * s, CELL_H * s], fill=(34, 28, 48))
        big = Image.fromarray(WB.idx_to_rgba(fr), "RGBA").resize((CELL_W * s, CELL_H * s), Image.NEAREST)
        bg.paste(big, (0, 0), big)
        sheet.paste(bg, (x, y))
        dr.text((x + 3, y + CELL_H * s + 3), f"sprint_{i}", fill=(240, 240, 250))
    sheet.save(OUT / "preview_sheet.png")
    # gif 6x en bucle
    gifs = []
    for fr in frames:
        bg = Image.new("RGB", (CELL_W * 6, CELL_H * 6), (20, 18, 36))
        ImageDraw.Draw(bg).rectangle([0, CELL_H * 6 - 12, CELL_W * 6, CELL_H * 6], fill=(34, 28, 48))
        big = Image.fromarray(WB.idx_to_rgba(fr), "RGBA").resize(bg.size, Image.NEAREST)
        bg.paste(big, (0, 0), big)
        gifs.append(bg.convert("P", palette=Image.ADAPTIVE, colors=32))
    gifs[0].save(OUT / "preview_sprint.gif", save_all=True, append_images=gifs[1:], duration=int(1000 / FPS), loop=0)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    base = clean_and_downscale()
    Image.fromarray(WB.idx_to_rgba(base), "RGBA").save(OUT / "base_frame.png")
    frames = make_frames(base)
    preview(base, frames)
    export(base, frames)
    print("bytes:", len((GAME_ASSETS / "werewolf_sprint.png").read_bytes()), "fps:", FPS)
    return base, frames


if __name__ == "__main__":
    main()
