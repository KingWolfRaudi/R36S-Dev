-- Generado por tools/art/build_claw_vfx.py. No editar a mano.
-- VFX de zarpazos (ligero desde la variante izquierda del pack, pesado desde la derecha).
return {
  image = "assets/claw_vfx.png",
  sheet_w = 324, sheet_h = 40,
  animations = {
    light_up = { fps = 20, offset_x = 18, offset_y = -1, frames = { { 0, 0, 36, 25 }, { 37, 0, 36, 25 } } },
    light_down = { fps = 20, offset_x = 18, offset_y = -1, frames = { { 74, 0, 36, 25 }, { 111, 0, 36, 25 } } },
    heavy = { fps = 14, offset_x = 27, offset_y = -2, frames = { { 148, 0, 58, 40 }, { 207, 0, 58, 40 }, { 266, 0, 58, 40 } } },
  },
}
