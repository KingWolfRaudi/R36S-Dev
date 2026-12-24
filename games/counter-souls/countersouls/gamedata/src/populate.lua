-- Poblacion de salas por reglas: enemigos, cofre, altar, meta, spawn y
-- antorchas a partir de las anclas de la pieza. Coordenadas en pixeles de
-- mundo (origen de sala ox, oy en tiles). Determinista por semilla + nodo.
local Populate = {}

local Rng = require("src.rng")
local Enemies = require("src.enemies")

local TS = 16

local function hash_seed(seed, text)
  return (tonumber(seed) or 1) + Rng.hash_string(text) * 7919
end

-- Numero de enemigos normales de una sala de combate.
function Populate.enemy_count(node_kind)
  if node_kind == "combat" then return 4 end
  return 0
end

-- Distancia (en columnas) a puertos para no colocar enemigos junto a puertas.
local function near_port(piece, col)
  for _, p in ipairs(piece.ports) do
    if p.side == "E" or p.side == "W" then
      if col <= 4 or col >= piece.w - 5 then return true end
    else
      if math.abs(col - (p.at + 0.5)) < 2.5 then return true end
    end
  end
  return false
end

-- Construye la poblacion de un nodo en coordenadas de mundo.
-- node_id: id del grafo; node: definicion; piece: pieza; seed: semilla del nivel;
-- ox, oy: origen de la sala en tiles dentro de la rejilla global.
function Populate.room(node_id, node, piece, seed, ox, oy)
  ox, oy = ox or 0, oy or 0
  local rng = Rng.new(hash_seed(seed, node_id))
  local room = {
    node = node_id,
    kind = node.kind,
    ox = ox, oy = oy, w = piece.w, h = piece.h,
    enemies = {},
    torches = {},
    chest = nil,
    altar = nil,
    goal = nil,
    spawn = nil,
  }
  local a = piece.anchors or {}

  local function anchor_x(a0) return (ox + a0.col) * TS + TS / 2 end
  local function anchor_y(a0) return (oy + a0.floor) * TS end

  if a.spawn then
    room.spawn = { x = anchor_x(a.spawn), y = anchor_y(a.spawn), cx = anchor_x(a.spawn), floor_y = anchor_y(a.spawn) }
  end

  if a.goal then
    local cx, fy = anchor_x(a.goal), anchor_y(a.goal)
    room.goal = {
      col = a.goal.col, floor_y = fy,
      x = cx - 16, y = fy - 40, w = 32, h = 40,
      cx = cx, cy = fy - 20,
    }
  end

  if a.chest then
    local cx, fy = anchor_x(a.chest), anchor_y(a.chest)
    room.chest = {
      col = a.chest.col, floor_y = fy,
      x = cx - 12, y = fy - 20, w = 24, h = 20,
      cx = cx, cy = fy - 10,
    }
  end

  if a.altar then
    local cx, fy = anchor_x(a.altar), anchor_y(a.altar)
    room.altar = {
      col = a.altar.col, floor_y = fy,
      x = cx - 14, y = fy - 30, w = 28, h = 30,
      cx = cx, cy = fy - 14,
    }
  end

  -- Antorchas solo visuales
  for _, t in ipairs(a.torch or {}) do
    if t.col >= 1 and t.col <= piece.w - 2 then
      room.torches[#room.torches + 1] = {
        col = t.col,
        x = (ox + t.col) * TS + TS / 2,
        y = (oy + t.row) * TS + 8,
        phase = rng:float() * 6.28,
      }
    end
  end

  -- Enemigos
  if node.kind == "combat" then
    local anchors = {}
    for _, e in ipairs(a.enemy or {}) do
      if not near_port(piece, e.col) then anchors[#anchors + 1] = e end
    end
    rng:shuffle(anchors)
    local want = Populate.enemy_count(node.kind)
    local placed = {}
    local wall_x0, wall_x1 = (ox + 1) * TS, (ox + piece.w - 1) * TS
    for _, e in ipairs(anchors) do
      if #room.enemies >= want then break end
      local cx = (ox + e.col) * TS + TS / 2
      local fy = (oy + e.floor) * TS
      local ok = true
      if cx - wall_x0 < 48 or wall_x1 - cx < 48 then ok = false end
      for _, obj in ipairs({ room.chest, room.altar, room.goal }) do
        if obj and math.abs(obj.cx - cx) < 26 then ok = false end
      end
      for _, other in ipairs(placed) do
        if math.abs(other - cx) < 24 then ok = false end
      end
      if ok then
        placed[#placed + 1] = cx
        local kind = rng:float() < 0.5 and "aldeano" or "mastin"
        local spec = Enemies.spec(kind)
        room.enemies[#room.enemies + 1] = {
          kind = kind,
          x = cx - spec.w / 2,
          y = fy - spec.h,
        }
      end
    end
  elseif node.kind == "elite" then
    local spec = Enemies.spec("fantasma")
    local fy = (oy + piece.h - 2) * TS
    room.enemies[#room.enemies + 1] = {
      kind = "fantasma",
      x = (ox + piece.w / 2) * TS - spec.w / 2,
      y = math.max((oy + 4) * TS, fy - 90),
      elite = true,
    }
  end

  return room
end

return Populate
