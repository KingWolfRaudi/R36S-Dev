-- Ensamblador de salas: encaja una pieza de la biblioteca en cada nodo del
-- grafo conceptual segun su firma de puertas, con RNG determinista y
-- backtracking. Sin dependencias de LOVE.
local Assembler = {}

local Rng = require("src.rng")
local Graph = require("src.graph")
local Pieces = require("src.pieces")

Assembler.MAX_ATTEMPTS = 16

-- Cuenta puertas W/E de una pieza.
function Assembler.signature(piece)
  local w, e = 0, 0
  for _, door in ipairs(piece.doors) do
    if door.side == "W" then w = w + 1 elseif door.side == "E" then e = e + 1 end
  end
  return w, e
end

function Assembler.fits(piece, req)
  if not piece or not req then return false end
  local w, e = Assembler.signature(piece)
  return w == req.w and e == req.e
end

-- Piezas candidatas para un nodo, en orden de biblioteca.
function Assembler.candidates(node_id)
  local node = Graph.nodes[node_id]
  local req = Graph.requirements(node_id)
  local out = {}
  if not node or not req then return out end
  for _, piece in ipairs(Pieces.list) do
    if piece.kind == node.kind and Assembler.fits(piece, req) then
      out[#out + 1] = piece
    end
  end
  return out
end

local function validate_level(level)
  for _, id in ipairs(Graph.order) do
    local entry = level.nodes[id]
    if not entry then return false end
    local node = Graph.nodes[id]
    local piece = Pieces.get(entry.piece)
    if not piece or piece.kind ~= node.kind or not Assembler.fits(piece, Graph.requirements(id)) then
      return false
    end
    if #entry.edges ~= #node.out then return false end
  end
  return true
end

-- Intenta ensamblar con una semilla concreta. Devuelve level o nil, motivo.
local function attempt(seed)
  local rng = Rng.new(seed)
  local level = { seed = seed, nodes = {} }
  local used = {}
  local assigned = {}
  local attempts = 0

  local function place(index)
    if index > #Graph.order then return true end
    local id = Graph.order[index]
    local candidates = Assembler.candidates(id)
    rng:shuffle(candidates)
    -- Preferir piezas no usadas aun; si no queda, se permite repetir.
    local ordered = {}
    for _, p in ipairs(candidates) do
      if not used[p.id] then ordered[#ordered + 1] = p end
    end
    for _, p in ipairs(candidates) do
      if used[p.id] then ordered[#ordered + 1] = p end
    end
    for _, piece in ipairs(ordered) do
      attempts = attempts + 1
      if attempts > 2000 then return false end
      local prior = used[piece.id]
      used[piece.id] = true
      assigned[id] = piece
      if place(index + 1) then return true end
      -- Backtrack
      if prior then used[piece.id] = prior else used[piece.id] = nil end
      assigned[id] = nil
    end
    return false
  end

  if not place(1) then return nil, "sin combinacion valida" end

  for _, id in ipairs(Graph.order) do
    local piece = assigned[id]
    local node = Graph.nodes[id]
    local edges = {}
    local e_idx = 0
    for _, door in ipairs(piece.doors) do
      if door.side == "E" then
        if node.out[e_idx + 1] then
          edges[#edges + 1] = {
            target = node.out[e_idx + 1],
            door = e_idx,
            at = door.at,
          }
        end
        e_idx = e_idx + 1
      end
    end
    level.nodes[id] = {
      piece = piece.id,
      edges = edges,
    }
  end

  if not validate_level(level) then return nil, "validacion fallida" end
  return level
end

-- Ensambla intentando varias semillas derivadas (seed, seed+1, ...).
function Assembler.assemble(seed)
  local base = math.floor(tonumber(seed) or 1)
  if base ~= base or base == math.huge or base == -math.huge then base = 1 end
  if base < 0 then base = -base end
  local last_err = "sin intentos"
  for offset = 0, Assembler.MAX_ATTEMPTS - 1 do
    local try_seed = (base + offset) % 2147483646 + 1
    local level, err = attempt(try_seed)
    if level then return level end
    last_err = err or last_err
  end
  return nil, last_err
end

return Assembler
