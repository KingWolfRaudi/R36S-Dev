-- Generado por tools/art/build_werewolf.py. No editar a mano.
-- Hoja de frames del hombre lobo: 48x32 por celda, pivote en los pies.
return {
  image = "assets/werewolf.png",
  cell_w = 48, cell_h = 32, cols = 8, rows = 6,
  origin_x = 24, origin_y = 32,
  animations = {
    idle = { fps = 4, loop = true, frames = { 1, 2, 3, 4 } },
    run = { fps = 12, loop = true, frames = { 5, 6, 7, 8, 9, 10 } },
    jump = { fps = 8, loop = false, frames = { 11, 12 } },
    attack_left = { fps = 16, loop = false, frames = { 13, 14, 15, 16 } },
    attack_right = { fps = 16, loop = false, frames = { 17, 18, 19, 20 } },
    attack_heavy = { fps = 12, loop = false, frames = { 21, 22, 23, 24, 25 } },
    roll = { fps = 24, loop = true, frames = { 26, 27, 28, 29, 30, 31 } },
    getup = { fps = 24, loop = false, frames = { 32, 33, 34 } },
    parry = { fps = 14, loop = false, frames = { 35, 36 } },
    hurt = { fps = 12, loop = false, frames = { 37, 38 } },
    death = { fps = 10, loop = false, frames = { 39, 40, 41, 42, 43 } },
    cast_howl = { fps = 10, loop = false, frames = { 44, 45, 46 } },
    cast_ward = { fps = 10, loop = false, frames = { 47, 48 } },
  },
}
