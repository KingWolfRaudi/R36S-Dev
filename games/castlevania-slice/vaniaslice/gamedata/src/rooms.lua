-- Salas del vertical slice (datos puros, sin LÖVE; testeables con Lua a secas).
-- Formato metroidvania-ready: salas con id, spawns de enemigos, salidas hacia
-- otras salas y meta opcional. El modo lineal es un caso particular.
-- Tiles: '#' sólido, '=' plataforma one-way, '^' pinchos, '.' vacío.
local Rooms = {}

Rooms.order = { "entrance", "chapel" }

Rooms.rooms = {
  entrance = {
    name = "Entrada",
    width = 32,
    height = 15,
    tile = 16,
    rows = {
      "################################",
      "#..............................#",
      "#..............................#",
      "#..............................#",
      "#..............................#",
      "#.....................====.....#",
      "#..............................#",
      "#................====..........#",
      "#..............................#",
      "#.........====.................#",
      "#..............................#",
      "#....====..............====....#",
      "#..............................#",
      "################################",
      "################################",
    },
    left_spawn = { x = 32, y = 194 },
    right_spawn = { x = 432, y = 194 },
    spawns = {
      { kind = "walker", x = 12 * 16, y = 196 },
      { kind = "walker", x = 25 * 16, y = 196 },
      { kind = "bat", x = 18 * 16, y = 4 * 16 },
      { kind = "bat", x = 27 * 16, y = 6 * 16 },
    },
    exits = {
      { x = 29 * 16, y = 10 * 16, w = 2 * 16, h = 4 * 16, to = "chapel" },
    },
  },
  chapel = {
    name = "Capilla",
    width = 32,
    height = 15,
    tile = 16,
    rows = {
      "################################",
      "#..............................#",
      "#..............................#",
      "#..............................#",
      "#..............................#",
      "#..............................#",
      "#..............................#",
      "#..............................#",
      "#.......................===....#",
      "#..........===.................#",
      "#..............................#",
      "#.....====....==....==.........#",
      "#...............^^^............#",
      "################################",
      "################################",
    },
    left_spawn = { x = 32, y = 194 },
    right_spawn = { x = 432, y = 194 },
    spawns = {
      { kind = "walker", x = 9 * 16, y = 196 },
      { kind = "walker", x = 24 * 16, y = 196 },
      { kind = "bat", x = 12 * 16, y = 3 * 16 },
      { kind = "bat", x = 22 * 16, y = 4 * 16 },
    },
    exits = {
      { x = 16, y = 10 * 16, w = 16, h = 4 * 16, to = "entrance" },
    },
    goal = { x = 27 * 16, y = 11 * 16, w = 2 * 16, h = 2 * 16 },
  },
}

-- Tile en coordenadas de rejilla (fuera del mapa = sólido).
function Rooms.tile(room, tx, ty)
  if tx < 0 or tx >= room.width or ty < 0 or ty >= room.height then
    return "#"
  end
  local row = room.rows[ty + 1]
  return row:sub(tx + 1, tx + 1)
end

-- Valida las salas. Devuelve lista de errores (vacía si todo OK).
function Rooms.validate()
  local errors = {}
  local ids = {}
  for _, id in ipairs(Rooms.order) do ids[id] = true end
  for _, id in ipairs(Rooms.order) do
    local room = Rooms.rooms[id]
    if not room then
      errors[#errors + 1] = id .. ": falta definición"
    else
      if #room.rows ~= room.height then
        errors[#errors + 1] = id .. ": filas=" .. #room.rows .. " esperado=" .. room.height
      end
      for y = 1, math.min(#room.rows, room.height) do
        if #room.rows[y] ~= room.width then
          errors[#errors + 1] = id .. ": fila " .. y .. " longitud=" .. #room.rows[y] .. " esperado=" .. room.width
        end
      end
      for _, side in ipairs({ "left_spawn", "right_spawn" }) do
        local s = room[side]
        if not s or type(s.x) ~= "number" or type(s.y) ~= "number" then
          errors[#errors + 1] = id .. ": falta " .. side
        elseif Rooms.tile(room, math.floor(s.x / room.tile), math.floor(s.y / room.tile)) == "#" then
          errors[#errors + 1] = id .. ": " .. side .. " dentro de sólido"
        end
      end
      for i, sp in ipairs(room.spawns or {}) do
        if sp.kind ~= "walker" and sp.kind ~= "bat" then
          errors[#errors + 1] = id .. ": spawn " .. i .. " kind inválido: " .. tostring(sp.kind)
        end
        if Rooms.tile(room, math.floor(sp.x / room.tile), math.floor(sp.y / room.tile)) == "#" then
          errors[#errors + 1] = id .. ": spawn " .. i .. " dentro de sólido"
        end
      end
      for i, ex in ipairs(room.exits or {}) do
        if not ids[ex.to] then
          errors[#errors + 1] = id .. ": salida " .. i .. " a sala desconocida: " .. tostring(ex.to)
        end
        if ex.x < 0 or ex.y < 0 or ex.x + ex.w > room.width * room.tile
          or ex.y + ex.h > room.height * room.tile then
          errors[#errors + 1] = id .. ": salida " .. i .. " fuera de límites"
        end
      end
      if room.goal then
        local g = room.goal
        if g.x < 0 or g.y < 0 or g.x + g.w > room.width * room.tile
          or g.y + g.h > room.height * room.tile then
          errors[#errors + 1] = id .. ": goal fuera de límites"
        end
      end
    end
  end
  return errors
end

return Rooms
