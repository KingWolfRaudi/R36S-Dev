-- Tests de lógica pura del vertical slice (Lua 5.1+/LuaJIT/Lua 5.4, sin LÖVE).
-- Ejecutar desde games/castlevania-slice:  lua tests/run.lua
package.path = "./vaniaslice/gamedata/?.lua;" .. package.path

local Util = require("src.util")
local Scale = require("src.scale")
local Physics = require("src.physics")
local Rooms = require("src.rooms")

local passed, failed = 0, 0
local function check(condition, name)
  if condition then
    passed = passed + 1
  else
    failed = failed + 1
    io.stderr:write("FAIL: " .. name .. "\n")
  end
end
local function approx(a, b, eps)
  return math.abs(a - b) <= (eps or 1e-6)
end

-- Util
check(Util.clamp(5, 0, 3) == 3 and Util.clamp(-1, 0, 3) == 0 and Util.clamp(2, 0, 3) == 2, "clamp")
check(Util.normalize_axis(0, 0.04) == 0, "deadzone centro")
check(approx(Util.normalize_axis(0.52, 0.04), 0.5), "deadzone reescala")
check(Util.normalize_axis(0 / 0, 0.04) == 0, "eje NaN -> 0")
check(Util.normalize_axis(9, 0.04) == 1, "eje fuera de rango")

-- Scale
local s, ox, oy = Scale.compute(640, 480, 320, 240)
check(s == 2 and ox == 0 and oy == 0, "scale R36S 640x480 -> 2x")
s, ox, oy = Scale.compute(1280, 720, 320, 240)
check(s == 3 and ox == 160 and oy == 0, "scale 1280x720 -> 3x centrado")
s, ox, oy = Scale.compute(800, 600, 320, 240)
check(s == 2 and ox == 80 and oy == 60, "scale 800x600 -> 2x")
s, ox, oy = Scale.compute(1920, 1080, 320, 240)
check(s == 4 and ox == 320 and oy == 60, "scale 1920x1080 -> 4x")
s, ox, oy = Scale.compute(0, 0, 320, 240)
check(s == 1 and ox == 0 and oy == 0, "scale entrada inválida")
s, ox, oy = Scale.compute(300, 200, 320, 240)
check(approx(s, 200 / 240) and ox >= 0 and oy >= 0, "scale ventana pequeña fraccional")

-- Physics
check(Physics.overlaps(0, 0, 10, 10, 5, 5, 10, 10), "AABB solapa")
check(not Physics.overlaps(0, 0, 10, 10, 10, 0, 10, 10), "AABB borde no solapa")
check(not Physics.overlaps(0, 0, 10, 10, 20, 0, 10, 10), "AABB separado")

-- Caída sobre suelo sólido (ty >= 2)
local function floor_query(tx, ty)
  if ty >= 2 then return "#" end
  return "."
end
local body = { x = 10, y = 0, w = 10, h = 14, vx = 0, vy = 120, on_ground = false }
for _ = 1, 30 do
  body.vy = math.min(320, body.vy + 700 / 60)
  Physics.move(body, 1 / 60, 16, floor_query)
end
check(approx(body.y, 18) and body.vy == 0 and body.on_ground == true, "aterriza en suelo sólido")
check(approx(body.x, 10), "no se mueve en X sin velocidad")

-- Pared sólida a la derecha (tx >= 3): se detiene en x=48-10=38
local function wall_query(tx, ty)
  if tx >= 3 then return "#" end
  return "."
end
local runner = { x = 20, y = 0, w = 10, h = 14, vx = 100, vy = 0, on_ground = false }
for _ = 1, 20 do
  Physics.move(runner, 1 / 60, 16, wall_query)
end
check(approx(runner.x, 38) and runner.vx == 0, "choque contra pared derecha")

-- Pared sólida a la izquierda
local function wallleft_query(tx, ty)
  if tx <= 0 then return "#" end
  return "."
end
local runner2 = { x = 20, y = 0, w = 10, h = 14, vx = -100, vy = 0, on_ground = false }
for _ = 1, 20 do
  Physics.move(runner2, 1 / 60, 16, wallleft_query)
end
check(approx(runner2.x, 16) and runner2.vx == 0, "choque contra pared izquierda")

-- Plataforma one-way: cae desde arriba y aterriza en su superficie
local function platform_query(tx, ty)
  if ty == 2 then return "=" end
  return "."
end
local faller = { x = 10, y = 0, w = 10, h = 8, vx = 0, vy = 120, on_ground = false }
for _ = 1, 30 do
  faller.vy = math.min(320, faller.vy + 700 / 60)
  Physics.move(faller, 1 / 60, 16, platform_query)
end
check(approx(faller.y, 24) and faller.on_ground == true, "aterriza sobre plataforma one-way")

-- Plataforma one-way: saltando desde abajo la atraviesa
local jumper = { x = 10, y = 64, w = 10, h = 8, vx = 0, vy = -260, on_ground = false }
for _ = 1, 20 do
  Physics.move(jumper, 1 / 60, 16, platform_query)
end
check(jumper.y < 32, "atraviesa plataforma one-way desde abajo")

-- Pinchos
local function spike_query(tx, ty)
  if tx == 1 and ty == 1 then return "^" end
  return "."
end
check(Physics.touches_tile({ x = 16, y = 16, w = 8, h = 8 }, 16, spike_query, "^"), "detecta pinchos")
check(not Physics.touches_tile({ x = 40, y = 40, w = 8, h = 8 }, 16, spike_query, "^"), "sin pinchos fuera")

-- Salas
local errors = Rooms.validate()
check(#errors == 0, "salas válidas: " .. table.concat(errors, "; "))
check(Rooms.order[1] == "entrance" and #Rooms.order == 2, "orden de salas")
local entrance = Rooms.rooms.entrance
check(Rooms.tile(entrance, 0, 0) == "#", "borde sólido")
check(Rooms.tile(entrance, -1, 5) == "#", "fuera de mapa sólido")
check(Rooms.tile(entrance, 12, 12) == ".", "zona transitable")
check(Rooms.rooms.chapel.goal ~= nil and Rooms.rooms.chapel.goal.w > 0, "meta en capilla")

if failed > 0 then
  io.stderr:write(string.format("%d fallos, %d OK\n", failed, passed))
  os.exit(1)
end
print(string.format("OK: %d tests", passed))
