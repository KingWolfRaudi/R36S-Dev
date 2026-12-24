-- Generado por tools/art/build_werewolf_sprint.py. No editar a mano.
-- Galope a cuatro patas (correr con doble toque + mantener). El lobo de pie sigue en werewolf.png.
return {
  image = "assets/werewolf_sprint.png",
  cell_w = 64, cell_h = 36, cols = 8, rows = 1,
  origin_x = 32, origin_y = 34,
  animations = {
    sprint = { fps = 18, loop = true, frames = { 1, 2, 3, 4, 5, 6, 7, 8 } },
  },
}
