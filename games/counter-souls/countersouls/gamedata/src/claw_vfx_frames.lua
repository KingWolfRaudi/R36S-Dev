-- Generado por tools/art/build_claw_vfx.py. No editar a mano.
-- VFX de zarpazos (ligero desde la variante izquierda del pack, pesado desde la derecha).
return {
  image = "assets/claw_vfx.png",
  sheet_w = 264, sheet_h = 32,
  animations = {
    light_up = { fps = 20, offset_x = 15, offset_y = -1, frames = { { 0, 0, 30, 21 }, { 31, 0, 30, 21 } } },
    light_down = { fps = 20, offset_x = 15, offset_y = -1, frames = { { 62, 0, 30, 21 }, { 93, 0, 30, 21 } } },
    heavy = { fps = 14, offset_x = 22, offset_y = -2, frames = { { 124, 0, 46, 32 }, { 171, 0, 46, 32 }, { 218, 0, 46, 32 } } },
  },
}
