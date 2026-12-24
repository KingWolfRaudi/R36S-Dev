-- Generado por tools/art/build_werewolf.py. No editar a mano.
-- Hoja de frames del hombre lobo: 48x32 por celda, pivote en los pies.
return {
  image = "assets/werewolf.png",
  cell_w = 48, cell_h = 32, cols = 8, rows = 5,
  origin_x = 24, origin_y = 32,
  animations = {
    idle = { fps = 4, loop = true, frames = { 1, 2, 3, 4 } },
    run = { fps = 12, loop = true, frames = { 5, 6, 7, 8, 9, 10 } },
    jump = { fps = 8, loop = false, frames = { 11, 12 } },
    attack = { fps = 20, loop = false, frames = { 13, 14, 15, 16 } },
    dash = { fps = 16, loop = false, frames = { 17, 18, 19, 20 } },
    parry = { fps = 14, loop = false, frames = { 21, 22 } },
    hurt = { fps = 12, loop = false, frames = { 23, 24 } },
    death = { fps = 10, loop = false, frames = { 25, 26, 27, 28, 29 } },
    cast_howl = { fps = 10, loop = false, frames = { 30, 31, 32 } },
    cast_ward = { fps = 10, loop = false, frames = { 33, 34 } },
  },
}
