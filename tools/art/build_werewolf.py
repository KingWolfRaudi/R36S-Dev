# -*- coding: utf-8 -*-
"""Genera la hoja de sprites animada del hombre lobo de Counter Souls.

Pipeline: concept (art/concept) -> base pixel-art con paleta maestra -> frames por
transformacion de regiones -> hoja PNG + metadatos Lua + previsiones GIF/contacto.
Los frames son pixel-art puro (48x32) con pivote en los pies (24, 32).
"""
from PIL import Image, ImageDraw
import numpy as np
import pathlib, json, math, shutil, sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import werewolf_base as WB

OUT = ROOT / "art" / "werewolf"
FRAMES_DIR = OUT / "frames"
GAME_ASSETS = ROOT / "games" / "counter-souls" / "countersouls" / "gamedata" / "assets"
GAME_SRC = ROOT / "games" / "counter-souls" / "countersouls" / "gamedata" / "src"

W, H = WB.FRAME_W, WB.FRAME_H
CI = {c: i for i, c in enumerate(WB.CHARS)}
IDX_NONE = 0
IDX_OUTLINE = CI["#"]
IDX_FUR_DK0 = CI["a"]
IDX_FUR_DK1 = CI["b"]
IDX_FUR_MID = CI["c"]
IDX_FUR_LIT = CI["d"]
IDX_FUR_HI = CI["e"]
IDX_ICE = CI["f"]
IDX_WHITE = CI["w"]
IDX_RED_DK0 = CI["r"]
IDX_RED_DK1 = CI["s"]
IDX_RED = CI["R"]
IDX_RED_LIT = CI["L"]
IDX_RED_HI = CI["H"]
IDX_EYE = CI["E"]
IDX_SHADOW = CI["x"]

# Division: torso/cabeza/brazo/cola en filas 0..25; piernas en filas 26..31.
LEG_TOP = 26


def empty():
    return np.zeros((H, W), dtype=np.uint8)


def blit_nonzero(dst, block, x0, y0, dx, dy):
    h, w = block.shape
    for yy in range(h):
        ty = y0 + yy + dy
        if ty < 0 or ty >= H:
            continue
        row = block[yy]
        for xx in range(w):
            v = row[xx]
            if v == 0:
                continue
            tx = x0 + xx + dx
            if 0 <= tx < W:
                dst[ty, tx] = v


def compose(base, upper=(0, 0), legL=(0, 0), legR=(0, 0)):
    """Recompone el frame desplazando torso/brazos/cola (upper) y cada pierna."""
    out = empty()
    # piernas (filas LEG_TOP..H), izquierda cols 0..23, derecha cols 24..47
    blit_nonzero(out, base[LEG_TOP:H, 0:24], 0, LEG_TOP, legL[0], legL[1])
    blit_nonzero(out, base[LEG_TOP:H, 24:48], 24, LEG_TOP, legR[0], legR[1])
    # torso/cabeza/brazos/cola encima
    blit_nonzero(out, base[0:LEG_TOP, 0:48], 0, 0, upper[0], upper[1])
    return out


def set_px(frame, x, y, idx):
    if 0 <= x < W and 0 <= y < H:
        frame[y, x] = idx


def get_px(frame, x, y):
    if 0 <= x < W and 0 <= y < H:
        return frame[y, x]
    return 0


def rect_fill(frame, x0, y0, x1, y1, idx):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            set_px(frame, x, y, idx)


def move_arm(frame, dx, dy, x0=32, x1=41, y0=16, y1=25):
    """Mueve el bloque del brazo/garras delanteras (zona derecha, sin torso)."""
    block = frame[y0:y1, x0:x1].copy()
    frame[y0:y1, x0:x1] = 0
    blit_nonzero(frame, block, x0, y0, dx, dy)


def move_left_arm(frame, dx, dy, x0=14, x1=19, y0=12, y1=22):
    """Mueve el bloque del brazo izquierdo (zona izquierda del torso, cols 14-18)."""
    block = frame[y0:y1, x0:x1].copy()
    frame[y0:y1, x0:x1] = 0
    blit_nonzero(frame, block, x0, y0, dx, dy)


def glow(frame, pts, base_idx=IDX_RED_LIT, hot_idx=IDX_RED_HI):
    for k, (x, y) in enumerate(pts):
        set_px(frame, x, y, hot_idx if k % 2 == 0 else base_idx)


def draw_slash(frame, x0, y0, x1, y1, core_idx, edge_idx, core_from=0.25, core_to=0.78):
    """Trazo de garra diagonal: nucleo claro y borde rojo."""
    steps = max(abs(x1 - x0), abs(y1 - y0)) * 2
    for i in range(steps + 1):
        t = i / steps
        x = int(round(x0 + (x1 - x0) * t))
        y = int(round(y0 + (y1 - y0) * t))
        col = core_idx if (core_from <= t <= core_to) else edge_idx
        set_px(frame, x, y, col)
        set_px(frame, x - 1, y, edge_idx)
        if 0.35 <= t <= 0.68:
            set_px(frame, x, y - 1, core_idx)


def brighten_reds(frame, x0, x1, y0, y1, steps=1):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            v = get_px(frame, x, y)
            if 9 <= v <= 12:
                set_px(frame, x, y, min(13, v + steps))


def add_streaks(frame, length, row_ys):
    """Estelas de velocidad hacia atras (izquierda) para rodada."""
    for k, y in enumerate(row_ys):
        x1 = 18 - k
        x0 = max(1, x1 - length - (k % 2))
        for x in range(x0, x1 + 1):
            if get_px(frame, x, y) == 0:
                col = IDX_FUR_LIT if (x + y + k) % 3 else IDX_ICE
                set_px(frame, x, y, col)


def squash_frame(base, scale_y, scale_x=1.0):
    """Aplasta el sprite contra el suelo (muerte), manteniendo pivote abajo-centro."""
    h = max(2, int(round(H * scale_y)))
    w = max(2, int(round(W * scale_x)))
    img = Image.fromarray(WB.idx_to_rgba(base), "RGBA").resize((w, h), Image.NEAREST)
    arr = np.asarray(img).copy()
    out = empty()
    x0 = (W - w) // 2
    y0 = H - h
    # recolocar y re-mapear a indices de paleta
    small = np.asarray(WB.map_to_palette(arr[..., :3].astype(np.float32), arr[..., 3]))
    for yy in range(h):
        for xx in range(w):
            tx, ty = x0 + xx, y0 + yy
            if 0 <= tx < W and 0 <= ty < H:
                out[ty, tx] = small[yy, xx]
    return out


def make_roll_frames(n=6):
    """Bola de hombre lobo girando (estilo Sonic) para rodada y doble salto."""
    frames = []
    cx, cy = 24, H - 9  # centro de la bola: en el suelo (y en el aire coincide con el centro del jugador)
    for k in range(n):
        ang = 2.0 * math.pi * k / n
        cs, sn = math.cos(ang), math.sin(ang)
        fr = empty()
        for y in range(H):
            for x in range(W):
                dx, dy = x - cx, y - cy
                r = math.sqrt(dx * dx + dy * dy)
                if r > 9.3:
                    continue
                if r > 7.6:
                    fr[y, x] = IDX_OUTLINE
                    continue
                # coordenadas locales que giran con la bola (u = direccion de la melena)
                u = dx * cs + dy * sn
                v = -dx * sn + dy * cs
                # pelaje con luz desde arriba-izquierda
                light = -(dx + dy)
                if u > 0.8 and abs(v) <= 3.1:
                    # mechon rojo de melena cruzando la bola
                    if v < -1.2:
                        idx = IDX_RED_LIT
                    elif v > 1.6:
                        idx = IDX_RED_DK1
                    elif u > 4.2 and abs(v) < 1.2:
                        idx = IDX_RED_HI
                    else:
                        idx = IDX_RED
                elif u < -2.4 and abs(v - 0.6) < 1.9:
                    # mancha blanca/hielo del pecho
                    idx = IDX_WHITE if (u < -3.8 and v < 1.0) else IDX_ICE
                elif light > 4.5:
                    idx = IDX_FUR_MID
                elif light < -4.5:
                    idx = IDX_FUR_DK0
                else:
                    idx = IDX_FUR_DK1
                fr[y, x] = idx
        # penacho de cola/puntas rojas sobresaliendo del contorno (gira con la bola)
        tuft = [(8, 0, IDX_RED_LIT), (9, 0, IDX_RED), (10, 0, IDX_RED_LIT), (9, 1, IDX_RED),
                (10, 1, IDX_RED), (8, -2, IDX_RED), (9, -2, IDX_RED_LIT), (10, -1, IDX_RED_LIT)]
        for u, v, c in tuft:
            dx = int(round(u * cs - v * sn))
            dy = int(round(u * sn + v * cs))
            x, y = cx + dx, cy + dy
            if 0 <= x < W and 0 <= y < H and fr[y, x] == 0:
                fr[y, x] = c
        frames.append(fr)
    return frames


def build_animations():
    base = WB.build_base_idx()
    anims = {}

    # --- idle (4): respiracion sutil, torso baja 1 px y sube ---
    idle = []
    for dy in (0, 1, 1, 0):
        idle.append(compose(base, upper=(0, dy)))
    # parpadeo de ojos en el frame 2 (si hay pixeles de ojo)
    anims["idle"] = {"fps": 4, "loop": True, "frames": idle}

    # --- run (6): zancada alterna, ligera inclinacion hacia delante y bob ---
    run_poses = [
        ((1, 0), (-3, 0), (3, 0)),
        ((1, 1), (-2, -1), (1, 0)),
        ((1, 0), (0, -1), (0, 0)),
        ((1, 0), (3, 0), (-3, 0)),
        ((1, 1), (2, 0), (-2, -1)),
        ((1, 0), (0, 0), (0, -1)),
    ]
    anims["run"] = {"fps": 12, "loop": True, "frames": [compose(base, u, l, r) for (u, l, r) in run_poses]}

    # --- jump (2): subida con piernas recogidas / caida con piernas abiertas ---
    jump_up = compose(base, upper=(0, 0), legL=(-1, -2), legR=(1, -2))
    jump_fall = compose(base, upper=(0, 0), legL=(-2, 0), legR=(2, 0))
    anims["jump"] = {"fps": 8, "loop": False, "frames": [jump_up, jump_fall]}

    # --- attack_left (4): combo paso 1, garrazo de mano izquierda (arco ascendente) ---
    b = base.copy(); move_left_arm(b, -2, -1)
    al0 = compose(b, upper=(-1, 0))
    glow(al0, [(13, 18), (14, 17), (15, 19), (12, 19)])
    b = base.copy(); move_left_arm(b, 11, -2)
    al1 = compose(b, upper=(1, 0))
    glow(al1, [(29, 17), (31, 18), (28, 18), (30, 19), (32, 17)], IDX_RED_HI, IDX_WHITE)
    b = base.copy(); move_left_arm(b, 10, 1)
    al2 = compose(b, upper=(1, 1))
    glow(al2, [(28, 21), (30, 22), (27, 22), (29, 23)])
    al3 = compose(base, upper=(0, 1))
    anims["attack_left"] = {"fps": 16, "loop": False, "frames": [al0, al1, al2, al3]}

    # --- attack_right (4): combo paso 2, garrazo de mano derecha (mismo pero opuesto) ---
    b = base.copy(); move_arm(b, -2, -1)
    ar0 = compose(b, upper=(-1, 0))
    glow(ar0, [(34, 17), (35, 16), (33, 19), (36, 18)])
    b = base.copy(); move_arm(b, 3, -1)
    ar1 = compose(b, upper=(1, 0))
    glow(ar1, [(39, 14), (41, 15), (40, 16), (42, 17), (38, 16), (43, 16)], IDX_RED_HI, IDX_WHITE)
    b = base.copy(); move_arm(b, 2, 1)
    ar2 = compose(b, upper=(1, 1))
    glow(ar2, [(40, 21), (42, 22), (39, 22)])
    ar3 = compose(base, upper=(0, 1))
    anims["attack_right"] = {"fps": 16, "loop": False, "frames": [ar0, ar1, ar2, ar3]}

    # --- attack_heavy (5): combo paso 3, garrazo pesado de mano izquierda ---
    b = base.copy(); move_left_arm(b, -3, -3)
    ah0 = compose(b, upper=(-1, 0))
    glow(ah0, [(12, 16), (14, 15), (13, 18)])
    b = base.copy(); move_left_arm(b, -3, -6)
    ah1 = compose(b, upper=(-2, 0))
    glow(ah1, [(10, 13), (12, 11), (14, 12), (13, 14), (15, 13), (11, 15)], IDX_RED_HI, IDX_WHITE)
    b = base.copy(); move_left_arm(b, 11, -1); move_arm(b, -2, 2)
    ah2 = compose(b, upper=(2, 1))
    glow(ah2, [(30, 17), (32, 16), (33, 18), (34, 17), (31, 19), (35, 18)], IDX_RED_HI, IDX_WHITE)
    b = base.copy(); move_left_arm(b, 9, 3); move_arm(b, -2, 2)
    ah3 = compose(b, upper=(2, 2))
    glow(ah3, [(29, 23), (31, 24), (28, 24), (32, 23), (30, 25)], IDX_RED_HI, IDX_WHITE)
    b = base.copy(); move_left_arm(b, 0, 1)
    ah4 = compose(b, upper=(0, 1))
    anims["attack_heavy"] = {"fps": 12, "loop": False, "frames": [ah0, ah1, ah2, ah3, ah4]}

    # --- roll (6): hecho bolita girando (rodada en suelo y doble salto en el aire) ---
    anims["roll"] = {"fps": 24, "loop": True, "frames": make_roll_frames(6)}

    # --- getup (3): se desenrosca tras la rodada y vuelve a estar de pie ---
    getup = [
        squash_frame(base, 0.58, 1.10),
        squash_frame(base, 0.78, 1.04),
        compose(base),
    ]
    anims["getup"] = {"fps": 24, "loop": False, "frames": getup}

    # --- parry (2): antebrazo/garras alzados delante ---
    parry0 = compose(base)
    move_arm(parry0, 0, -4)
    for (x, y) in [(37, 12), (36, 14), (38, 13)]:
        set_px(parry0, x, y, IDX_ICE)
    parry1 = compose(base)
    move_arm(parry1, 1, -5)
    for (x, y) in [(37, 10), (38, 11), (36, 12), (39, 13)]:
        set_px(parry1, x, y, IDX_WHITE)
    anims["parry"] = {"fps": 14, "loop": False, "frames": [parry0, parry1]}

    # --- hurt (2): retroceso ---
    anims["hurt"] = {"fps": 12, "loop": False, "frames": [compose(base, upper=(-2, 0)), compose(base, upper=(-1, 0))]}

    # --- death (5): colapso y desvanecimiento ---
    death = []
    for i, sy in enumerate((0.86, 0.70, 0.52, 0.36, 0.20)):
        fr = squash_frame(base, sy, 1.0 + i * 0.06)
        if i >= 3:
            # chispas/ascuas rojas al desvanecerse
            for k in range(2 + i):
                x = 22 + ((k * 5 + i * 3) % 9) - 4
                y = 30 - (k * 3 + i) % 8
                set_px(fr, x, y, IDX_RED_LIT if k % 2 else IDX_RED_HI)
        death.append(fr)
    anims["death"] = {"fps": 10, "loop": False, "frames": death}

    # --- cast_howl (3): melena/cola se encienden y la boca exhala energia ---
    howl0 = compose(base)
    brighten_reds(howl0, 16, 36, 1, 10, 1)

    howl1 = compose(base)
    brighten_reds(howl1, 16, 36, 1, 10, 2)
    brighten_reds(howl1, 8, 21, 17, 25, 1)
    # soplo/energia saliendo del hocico (hacia la derecha)
    for (x, y, c) in [(35, 13, IDX_RED_HI), (36, 12, IDX_WHITE), (36, 14, IDX_RED_HI),
                      (37, 12, IDX_RED_LIT), (37, 14, IDX_RED_LIT), (38, 11, IDX_RED),
                      (38, 15, IDX_RED), (39, 13, IDX_RED_LIT)]:
        set_px(howl1, x, y, c)

    howl2 = compose(base)
    brighten_reds(howl2, 16, 36, 1, 10, 1)
    for (x, y, c) in [(36, 13, IDX_RED_LIT), (37, 12, IDX_RED_HI), (37, 14, IDX_RED_HI),
                      (39, 11, IDX_RED_LIT), (39, 15, IDX_RED_LIT), (41, 13, IDX_RED)]:
        set_px(howl2, x, y, c)
    anims["cast_howl"] = {"fps": 10, "loop": False, "frames": [howl0, howl1, howl2]}

    # --- cast_ward (2): agacharse y encender pecho/escudo ---
    ward0 = compose(base, upper=(0, 1))
    for (x, y) in [(24, 16), (25, 17), (26, 16), (24, 18), (25, 19), (27, 17)]:
        if get_px(ward0, x, y) != 0:
            set_px(ward0, x, y, IDX_ICE)
    ward1 = compose(base, upper=(0, 1))
    for (x, y) in [(23, 14), (24, 15), (25, 16), (24, 17), (26, 16), (25, 18), (27, 17), (24, 19), (26, 19)]:
        if get_px(ward1, x, y) != 0:
            set_px(ward1, x, y, IDX_WHITE)
    anims["cast_ward"] = {"fps": 10, "loop": False, "frames": [ward0, ward1]}

    return anims


def validate(anims):
    for name, a in anims.items():
        assert len(a["frames"]) > 0, name
        for f in a["frames"]:
            assert f.shape == (H, W), (name, f.shape)
            assert f.max() < len(WB.PALETTE), name
            assert f.min() >= 0, name
    return True


def export(anims):
    FRAMES_DIR.mkdir(parents=True, exist_ok=True)
    # Orden y layout de la hoja: filas de 8 columnas
    names = list(anims.keys())
    order = ["idle", "run", "jump", "attack_left", "attack_right", "attack_heavy", "roll", "getup", "parry", "hurt", "death", "cast_howl", "cast_ward"]
    assert set(order) == set(names), (order, names)
    flat = []
    index = {}
    for name in order:
        a = anims[name]
        index[name] = []
        for fr in a["frames"]:
            index[name].append(len(flat))
            flat.append(fr)
    cols = 8
    rows = (len(flat) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * W, rows * H), (0, 0, 0, 0))
    for i, fr in enumerate(flat):
        tile = Image.fromarray(WB.idx_to_rgba(fr), "RGBA")
        sheet.paste(tile, ((i % cols) * W, (i // cols) * H))
    sheet.save(OUT / "werewolf_sheet.png")
    GAME_ASSETS.mkdir(parents=True, exist_ok=True)
    sheet.save(GAME_ASSETS / "werewolf.png")

    # frames individuales
    for name in order:
        for i, fi in enumerate(index[name]):
            Image.fromarray(WB.idx_to_rgba(flat[fi]), "RGBA").save(FRAMES_DIR / f"{name}_{i}.png")

    # metadatos Lua (1-based para Lua)
    lua = []
    lua.append("-- Generado por tools/art/build_werewolf.py. No editar a mano.")
    lua.append("-- Hoja de frames del hombre lobo: 48x32 por celda, pivote en los pies.")
    lua.append("return {")
    lua.append(f"  image = \"assets/werewolf.png\",")
    lua.append(f"  cell_w = {W}, cell_h = {H}, cols = {cols}, rows = {rows},")
    lua.append(f"  origin_x = {WB.PIVOT_X}, origin_y = {H},")
    lua.append("  animations = {")
    for name in order:
        a = anims[name]
        nums = ", ".join(str(v + 1) for v in index[name])
        lua.append(f"    {name} = {{ fps = {a['fps']}, loop = {'true' if a['loop'] else 'false'}, frames = {{ {nums} }} }},")
    lua.append("  },")
    lua.append("}")
    lua.append("")
    (GAME_SRC / "werewolf_frames.lua").write_text("\n".join(lua), encoding="utf-8", newline="\n")
    (OUT / "werewolf_frames.lua").write_text("\n".join(lua), encoding="utf-8", newline="\n")

    # paleta GPL para LibreSprite/Aseprite
    gpl = ["GIMP Palette", "Name: Counter Souls - Werewolf", "Columns: 8", "#"]
    for i, (name, col) in enumerate(WB.PALETTE[1:], start=1):
        gpl.append(f"{col[0]:3d} {col[1]:3d} {col[2]:3d}\t{name}")
    (OUT / "werewolf.gpl").write_text("\n".join(gpl) + "\n", encoding="utf-8", newline="\n")

    # paleta JSON (indice estable -> nombre / rgb / hex)
    pal_json = {
        "name": "Counter Souls - Werewolf",
        "colors": [
            {"index": i, "name": name, "rgb": [col[0], col[1], col[2], col[3]],
             "hex": "#{:02x}{:02x}{:02x}".format(col[0], col[1], col[2])}
            for i, (name, col) in enumerate(WB.PALETTE)
        ],
    }
    (OUT / "palette_index.json").write_text(json.dumps(pal_json, indent=2) + "\n", encoding="utf-8", newline="\n")

    # previews: hoja de contacto 6x sobre fondo del juego + GIFs por animacion
    scale = 6
    cell_w, cell_h = W * scale, H * scale
    max_frames = max(len(anims[n]["frames"]) for n in order)
    pad_l = 78
    head_h = 18
    sheet_prev = Image.new("RGB", (pad_l + max_frames * (cell_w + 4), head_h + len(order) * (cell_h + 6)), (12, 11, 22))
    dr = ImageDraw.Draw(sheet_prev)
    for r, name in enumerate(order):
        y = head_h + r * (cell_h + 6)
        dr.text((4, y + 4), name, fill=(255, 255, 255))
        dr.text((4, y + 18), f"{anims[name]['fps']} fps", fill=(170, 170, 190))
        for c, fi in enumerate(index[name]):
            tile = Image.fromarray(WB.idx_to_rgba(flat[fi]), "RGBA").resize((cell_w, cell_h), Image.NEAREST)
            bg = Image.new("RGB", (cell_w, cell_h), (20, 18, 36))
            # suelo de referencia
            ImageDraw.Draw(bg).rectangle([0, cell_h - 3 * scale, cell_w, cell_h], fill=(34, 28, 48))
            bg.paste(tile, (0, 0), tile)
            x = pad_l + c * (cell_w + 4)
            sheet_prev.paste(bg, (x, y))
            dr.rectangle([x, y, x + cell_w - 1, y + cell_h - 1], outline=(45, 40, 66))
    sheet_prev.save(OUT / "preview_sheet.png")

    # GIF 1x con transparencia real (todos los frames en orden) para abrir/convertir en LibreSprite
    pal = []
    for _, col in WB.PALETTE:
        pal += [col[0], col[1], col[2]]
    pal += [0, 0, 0] * (256 - len(pal) // 3)
    pframes = []
    for fr in flat:
        pim = Image.fromarray(fr.astype(np.uint8), mode="P")
        pim.putpalette(pal)
        pframes.append(pim)
    pframes[0].save(OUT / "werewolf_frames.gif", save_all=True, append_images=pframes[1:],
                    duration=80, loop=0, transparency=0, disposal=2, optimize=False)

    # GIFs de cada animacion a 6x
    for name in order:
        a = anims[name]
        frames = []
        for fi in index[name]:
            tile = Image.fromarray(WB.idx_to_rgba(flat[fi]), "RGBA").resize((cell_w, cell_h), Image.NEAREST)
            bg = Image.new("RGB", (cell_w, cell_h), (20, 18, 36))
            ImageDraw.Draw(bg).rectangle([0, cell_h - 3 * scale, cell_w, cell_h], fill=(34, 28, 48))
            bg.paste(tile, (0, 0), tile)
            frames.append(bg.convert("P", palette=Image.ADAPTIVE, colors=32))
        dur = int(round(1000 / a["fps"]))
        if a["loop"]:
            frames[0].save(OUT / f"preview_{name}.gif", save_all=True, append_images=frames[1:], duration=dur, loop=0)
        else:
            # no-loop: hold + pingpong visual en el GIF para ver ida y vuelta
            seq = frames + frames[-2::-1] if len(frames) > 1 else frames
            frames[0].save(OUT / f"preview_{name}.gif", save_all=True, append_images=seq[1:], duration=dur, loop=0)
    print("frames:", len(flat), "hoja:", sheet.size, "preview:", sheet_prev.size)
    return order, index


if __name__ == "__main__":
    anims = build_animations()
    validate(anims)
    order, index = export(anims)
    for name in order:
        print(f"  {name}: {len(anims[name]['frames'])} frames @ {anims[name]['fps']} fps loop={anims[name]['loop']}")
