-- Poblacion de salas por reglas: enemigos, cofre, altar, meta y antorchas a
-- partir de las anclas de la pieza. Determinista por semilla + nodo. Puro.
local Populate = {}

local Rng = require("src.rng")
local Enemies = require("src.enemies")

local TS = 16
local FLOOR_ROW = 13

local function hash_seed(seed, text)
  return (tonumber(seed) or 1) + Rng.hash_string(text) * 7919
end

-- Devuelve el numero de enemigos normales de una sala de combate.
function Populate.enemy_count(node_kind)
  if node_kind == "combat" then return 3 end
  return 0
end

-- Construye la poblacion de un nodo.
-- node_id: id del grafo; node: definicion; piece: pieza de la biblioteca;
-- seed: semilla del nivel.
function Populate.room(node_id, node, piece, seed)
  local rng = Rng.new(hash_seed(seed, node_id))
  local room = {
    node = node_id,
    kind = node.kind,
    enemies = {},
    torches = {},
    chest = nil,
    altar = nil,
    goal = nil,
  }

  local a = piece.anchors or {}

  -- Meta / salida
  if a.goal then
    local col = a.goal
    room.goal = {
      col = col,
      x = col * TS - 8, y = (FLOOR_ROW - 2.5) * TS,
      w = 32, h = 40,
      cx = col * TS + 8, cy = (FLOOR_ROW - 1) * TS,
    }
  end

  -- Cofre de tesoro
  if a.chest then
    local col = a.chest
    room.chest = {
      col = col,
      x = col * TS - 4, y = FLOOR_ROW * TS - 20,
      w = 24, h = 20,
      cx = col * TS + 8, cy = FLOOR_ROW * TS - 10,
    }
  end

  -- Altar de forja
  if a.altar then
    local col = a.altar
    room.altar = {
      col = col,
      x = col * TS - 6, y = FLOOR_ROW * TS - 30,
      w = 28, h = 30,
      cx = col * TS + 8, cy = FLOOR_ROW * TS - 14,
    }
  end

  -- Antorchas solo visuales
  for _, col in ipairs(piece.torches or {}) do
    if col >= 1 and col <= piece.w - 2 then
      room.torches[#room.torches + 1] = {
        col = col,
        x = col * TS + 8,
        y = (2 + (col % 2) * 2) * TS,
        phase = rng:float() * 6.28,
      }
    end
  end

  -- Enemigos
  if node.kind == "combat" then
    local anchors = {}
    for _, col in ipairs(a.enemy or {}) do anchors[#anchors + 1] = col end
    rng:shuffle(anchors)
    local want = Populate.enemy_count(node.kind)
    local entry_x = TS
    local placed = {}
    for _, col in ipairs(anchors) do
      if #room.enemies >= want then break end
      local cx = col * TS + TS / 2
      local ok = true
      if cx - entry_x < 48 then ok = false end -- lejos de la puerta de entrada
      -- lejos de objetos interactivos
      for _, obj in ipairs({ room.chest, room.altar, room.goal }) do
        if obj and math.abs(obj.cx - cx) < 26 then ok = false end
      end
      -- separacion minima entre enemigos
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
          y = FLOOR_ROW * TS - spec.h,
        }
      end
    end
  elseif node.kind == "elite" then
    local spec = Enemies.spec("fantasma")
    room.enemies[#room.enemies + 1] = {
      kind = "fantasma",
      x = (piece.w * TS) / 2 - spec.w / 2,
      y = 4 * TS,
      elite = true,
    }
  end

  return room
end

return Populate
