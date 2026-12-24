-- Ensamblador 2D de salas: coloca las 9 salas del arbol en un plano continuo
-- (en X y en Y) alineando puertos opuestos en cualquiera de los cuatro lados,
-- con backtracking y RNG determinista. Compone una rejilla global de tiles,
-- conecta automaticamente puertos libres que queden enfrentados (atajos) y
-- sella el resto. Sin dependencias de LOVE.
local Assembler = {}

local Rng = require("src.rng")
local Graph = require("src.graph")
local Pieces = require("src.pieces")

Assembler.MAX_ATTEMPTS = 16
Assembler.MAX_STEPS = 4000
Assembler.MAX_COORD = 400

local OPPOSITE = { E = "W", W = "E", N = "S", S = "N" }
Assembler.OPPOSITE = OPPOSITE

-- Piezas candidatas para un nodo del grafo, en orden de biblioteca.
function Assembler.candidates(node_id)
  local node = Graph.nodes[node_id]
  local out = {}
  if not node then return out end
  for _, piece in ipairs(Pieces.list) do
    if piece.kind == node.kind then out[#out + 1] = piece end
  end
  return out
end

local function out_of_bounds(x, y, w, h)
  local lim = Assembler.MAX_COORD
  return x < -lim or y < -lim or x + w > lim or y + h > lim
end

local function rooms_overlap(x, y, w, h, placed_list)
  for _, e in ipairs(placed_list) do
    if x < e.x + e.piece.w and e.x < x + w and y < e.y + e.piece.h and e.y < y + h then
      return true
    end
  end
  return false
end

-- Intenta ensamblar con una semilla derivada concreta. Devuelve level o nil, motivo.
local function attempt(seed)
  local rng = Rng.new(seed)
  local placed = {}
  local placed_list = {}
  local steps = 0
  local exhausted = false

  local function place(idx)
    if idx > #Graph.order then return true end
    if steps > Assembler.MAX_STEPS then exhausted = true; return false end
    local id = Graph.order[idx]
    local node = Graph.nodes[id]
    local parent_id = Graph.parents(id)[1]
    local parent = parent_id and placed[parent_id] or nil

    -- Opciones: pieza + espejo; primero las no usadas aun (variedad).
    local opts = {}
    for _, p in ipairs(Assembler.candidates(id)) do
      local base = p.base_id or p.id
      local used_base = false
      for _, e in ipairs(placed_list) do
        if (e.piece.base_id or e.piece.id) == base then used_base = true; break end
      end
      opts[#opts + 1] = { piece = p, used_base = used_base }
      local m = Pieces.mirror(p)
      if m then opts[#opts + 1] = { piece = m, used_base = used_base } end
    end
    rng:shuffle(opts)
    local ordered = {}
    for _, o in ipairs(opts) do if not o.used_base then ordered[#ordered + 1] = o end end
    for _, o in ipairs(opts) do if o.used_base then ordered[#ordered + 1] = o end end

    for _, opt in ipairs(ordered) do
      local piece = opt.piece
      if not parent then
        -- Raiz en (0,0)
        steps = steps + 1
        if steps > Assembler.MAX_STEPS then exhausted = true; return false end
        local entry = { id = id, piece = piece, x = 0, y = 0, used = {} }
        placed[id] = entry
        placed_list[#placed_list + 1] = entry
        if place(idx + 1) then return true end
        placed_list[#placed_list] = nil
        placed[id] = nil
      else
        -- Puertos libres del padre (barajados)
        local p_idxs = {}
        for i = 1, #parent.piece.ports do
          if not parent.used[i] then p_idxs[#p_idxs + 1] = i end
        end
        rng:shuffle(p_idxs)
        for _, pi in ipairs(p_idxs) do
          local pp = parent.piece.ports[pi]
          local need = OPPOSITE[pp.side]
          local c_idxs = {}
          for ci = 1, #piece.ports do
            if piece.ports[ci].side == need then c_idxs[#c_idxs + 1] = ci end
          end
          rng:shuffle(c_idxs)
          for _, ci in ipairs(c_idxs) do
            steps = steps + 1
            if steps > Assembler.MAX_STEPS then exhausted = true; return false end
            local cp = piece.ports[ci]
            local cx, cy
            if pp.side == "E" then
              cx = parent.x + parent.piece.w
              cy = parent.y + pp.at - cp.at
            elseif pp.side == "W" then
              cx = parent.x - piece.w
              cy = parent.y + pp.at - cp.at
            elseif pp.side == "S" then
              cy = parent.y + parent.piece.h
              cx = parent.x + pp.at - cp.at
            else -- parent N, child S
              cy = parent.y - piece.h
              cx = parent.x + pp.at - cp.at
            end
            if not out_of_bounds(cx, cy, piece.w, piece.h)
              and not rooms_overlap(cx, cy, piece.w, piece.h, placed_list) then
              parent.used[pi] = true
              local entry = {
                id = id, piece = piece, x = cx, y = cy, used = {},
                parent = parent_id, parent_port = pi, child_port = ci,
              }
              entry.used[ci] = true
              placed[id] = entry
              placed_list[#placed_list + 1] = entry
              if place(idx + 1) then return true end
              placed_list[#placed_list] = nil
              placed[id] = nil
              parent.used[pi] = nil
            end
          end
        end
      end
    end
    if exhausted then return false end
    return false
  end

  if not place(1) then
    return nil, exhausted and "limite de intentos" or "sin combinacion valida"
  end

  -- Normalizar coordenadas a >= 0
  local minx, miny = math.huge, math.huge
  for _, e in ipairs(placed_list) do
    if e.x < minx then minx = e.x end
    if e.y < miny then miny = e.y end
  end
  for _, e in ipairs(placed_list) do
    e.x = e.x - minx
    e.y = e.y - miny
  end

  -- Construir conexiones (arbol + atajos)
  local connections = {}
  local function add_conn(a, b, pa_idx, pb_idx, is_tree, from_id, to_id)
    local A, B = placed[a], placed[b]
    local PA, PB = A.piece.ports[pa_idx], B.piece.ports[pb_idx]
    local conn = {
      index = #connections + 1,
      a = a, b = b, tree = is_tree ~= false,
      from = from_id, to = to_id,
      side_a = PA.side, side_b = PB.side,
    }
    if PA.side == "E" and PB.side == "W" then
      conn.axis = "h"
      conn.x0 = A.x + A.piece.w - 1
      conn.y0 = A.y + PA.at
      conn.cells_a = { { conn.x0, conn.y0 }, { conn.x0, conn.y0 + 1 } }
      conn.cells_b = { { conn.x0 + 1, conn.y0 }, { conn.x0 + 1, conn.y0 + 1 } }
    elseif PA.side == "S" and PB.side == "N" then
      conn.axis = "v"
      conn.x0 = A.x + PA.at
      conn.y0 = A.y + A.piece.h - 1
      conn.cells_a = { { conn.x0, conn.y0 }, { conn.x0 + 1, conn.y0 } }
      conn.cells_b = { { conn.x0, conn.y0 + 1 }, { conn.x0 + 1, conn.y0 + 1 } }
    else
      return nil
    end
    conn.px = conn.x0 * 16
    conn.py = conn.y0 * 16
    connections[#connections + 1] = conn
    return conn
  end

  -- Arbol: cada nodo con su padre (la orientacion se deduce del lado del puerto)
  for _, id in ipairs(Graph.order) do
    local e = placed[id]
    if e and e.parent then
      local pe = placed[e.parent]
      local pp = pe.piece.ports[e.parent_port]
      local a, b, pai, pbi
      if pp.side == "E" then a, b, pai, pbi = pe.id, e.id, e.parent_port, e.child_port
      elseif pp.side == "W" then a, b, pai, pbi = e.id, pe.id, e.child_port, e.parent_port
      elseif pp.side == "S" then a, b, pai, pbi = pe.id, e.id, e.parent_port, e.child_port
      else a, b, pai, pbi = e.id, pe.id, e.child_port, e.parent_port end
      local conn = add_conn(a, b, pai, pbi, true, e.parent, id)
      if not conn then return nil, "arista de arbol invalida" end
      -- marcar ambos puertos usados
      pe.used[e.parent_port] = true
      e.used[e.child_port] = true
    end
  end

  -- Puertos libres enfrentados y alineados -> atajos/bucles
  for _, id in ipairs(Graph.order) do
    local A = placed[id]
    for i, pa in ipairs(A.piece.ports) do
      if not A.used[i] then
        if pa.side == "E" then
          for _, jid in ipairs(Graph.order) do
            if jid ~= id then
              local B = placed[jid]
              if B.x == A.x + A.piece.w then
                for j, pb in ipairs(B.piece.ports) do
                  if not B.used[j] and pb.side == "W" and B.y + pb.at == A.y + pa.at then
                    if add_conn(id, jid, i, j, false) then
                      A.used[i] = true
                      B.used[j] = true
                      break
                    end
                  end
                end
              end
            end
          end
        elseif pa.side == "S" then
          for _, jid in ipairs(Graph.order) do
            if jid ~= id then
              local B = placed[jid]
              if B.y == A.y + A.piece.h then
                for j, pb in ipairs(B.piece.ports) do
                  if not B.used[j] and pb.side == "N" and B.x + pb.at == A.x + pa.at then
                    if add_conn(id, jid, i, j, false) then
                      A.used[i] = true
                      B.used[j] = true
                      break
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  -- Componer rejilla global sellando puertos sin conexion
  local W, H = 0, 0
  for _, e in ipairs(placed_list) do
    if e.x + e.piece.w > W then W = e.x + e.piece.w end
    if e.y + e.piece.h > H then H = e.y + e.piece.h end
  end
  local cells = {}
  for y = 1, H do
    local row = {}
    for x = 1, W do row[x] = "#" end
    cells[y] = row
  end
  for _, e in ipairs(placed_list) do
    local piece = e.piece
    -- copia local de filas como matriz 1-based
    local loc = {}
    for y = 1, piece.h do
      local r = {}
      local srow = piece.rows[y]
      for x = 1, piece.w do r[x] = srow:sub(x, x) end
      loc[y] = r
    end
    for i, pdef in ipairs(piece.ports) do
      if not e.used[i] then
        if pdef.side == "E" then
          loc[pdef.at + 1][piece.w] = "#"
          loc[pdef.at + 2][piece.w] = "#"
        elseif pdef.side == "W" then
          loc[pdef.at + 1][1] = "#"
          loc[pdef.at + 2][1] = "#"
        elseif pdef.side == "N" then
          loc[1][pdef.at + 1] = "#"
          loc[1][pdef.at + 2] = "#"
          for r = 2, piece.h - 2 do
            loc[r][pdef.at + 1] = "."
            loc[r][pdef.at + 2] = "."
          end
        elseif pdef.side == "S" then
          loc[piece.h - 1][pdef.at + 1] = "#"
          loc[piece.h - 1][pdef.at + 2] = "#"
          loc[piece.h][pdef.at + 1] = "#"
          loc[piece.h][pdef.at + 2] = "#"
        end
      end
    end
    for y = 1, piece.h do
      for x = 1, piece.w do
        cells[e.y + y][e.x + x] = loc[y][x]
      end
    end
  end
  local rows = {}
  for y = 1, H do rows[y] = table.concat(cells[y]) end
  -- mascara de celdas cubiertas por alguna sala (el resto es vacio solido)
  local covered = {}
  for y = 1, H do
    local r = {}
    for x = 1, W do r[x] = false end
    covered[y] = r
  end
  for _, e in ipairs(placed_list) do
    for y = 1, e.piece.h do
      local r = covered[e.y + y]
      for x = 1, e.piece.w do r[e.x + x] = true end
    end
  end

  local level = {
    seed = seed,
    order = Graph.order,
    w = W, h = H,
    grid = { w = W, h = H, rows = rows, cells = cells },
    covered = covered,
    nodes = {},
    connections = connections,
    edges = {},
    extra_edges = {},
  }
  for _, id in ipairs(Graph.order) do
    local e = placed[id]
    local kids = 0
    for _, c in ipairs(connections) do
      if c.a == id then kids = kids + 1 end
      if c.b == id then kids = kids + 1 end
    end
    level.nodes[id] = {
      id = id,
      kind = Graph.nodes[id].kind,
      piece = e.piece.id,
      base_piece = e.piece.base_id or e.piece.id,
      mirror = e.piece.mirrored == true,
      x = e.x, y = e.y, w = e.piece.w, h = e.piece.h,
      parent = e.parent,
      used = e.used,
      conns = {},
      port_count = #e.piece.ports,
    }
  end
  for _, c in ipairs(connections) do
    level.nodes[c.a].conns[#level.nodes[c.a].conns + 1] = c.index
    level.nodes[c.b].conns[#level.nodes[c.b].conns + 1] = c.index
    if c.tree then
      level.edges[#level.edges + 1] = c
    else
      level.extra_edges[#level.extra_edges + 1] = c
    end
  end

  local errs = Assembler.validate(level)
  if #errs > 0 then return nil, "validacion: " .. errs[1] end
  return level
end

-- Valida un nivel ensamblado. Devuelve lista de errores (vacia si OK).
function Assembler.validate(level)
  local errors = {}
  local function err(msg) errors[#errors + 1] = msg end
  if not level or type(level.nodes) ~= "table" then return { "nivel invalido" } end
  local placed_list = {}
  for _, id in ipairs(Graph.order) do
    local e = level.nodes[id]
    local node = Graph.nodes[id]
    if not e then
      err("falta nodo " .. id)
    else
      local piece = Pieces.get(e.piece)
      if not piece then
        err("pieza desconocida en " .. id)
      else
        if piece.kind ~= node.kind then err("tipo de pieza incorrecto en " .. id) end
        if e.w ~= piece.w or e.h ~= piece.h then err("medidas incorrectas en " .. id) end
        if e.x < 0 or e.y < 0 or e.x + e.w > level.w or e.y + e.h > level.h then
          err("sala fuera de limites: " .. id)
        end
        placed_list[#placed_list + 1] = e
      end
    end
  end
  -- Sin solapes de interior entre salas
  for i = 1, #placed_list do
    for j = i + 1, #placed_list do
      local a, b = placed_list[i], placed_list[j]
      if a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h then
        err("salas solapadas: " .. a.id .. " y " .. b.id)
      end
    end
  end
  -- Conexiones: arbol completo + puertos opuestos alineados
  local tree_count = 0
  for _, c in ipairs(level.connections or {}) do
    if c.tree then tree_count = tree_count + 1 end
    local A, B = level.nodes[c.a], level.nodes[c.b]
    if not A or not B then
      err("conexion a nodo inexistente")
    else
      if c.axis == "h" then
        if A.x + A.w ~= B.x then err("conexion horizontal no adyacente") end
        if c.side_a ~= "E" or c.side_b ~= "W" then err("lados horizontales incorrectos") end
        -- ambos huecos deben estar abiertos en la rejilla
        for _, cell in ipairs(c.cells_a) do
          if level.grid.rows[cell[2] + 1]:sub(cell[1] + 1, cell[1] + 1) ~= "." then
            err("hueco A cerrado en conexion " .. c.index)
          end
        end
        for _, cell in ipairs(c.cells_b) do
          if level.grid.rows[cell[2] + 1]:sub(cell[1] + 1, cell[1] + 1) ~= "." then
            err("hueco B cerrado en conexion " .. c.index)
          end
        end
      elseif c.axis == "v" then
        if A.y + A.h ~= B.y then err("conexion vertical no adyacente") end
        if c.side_a ~= "S" or c.side_b ~= "N" then err("lados verticales incorrectos") end
        for _, cell in ipairs(c.cells_a) do
          if level.grid.rows[cell[2] + 1]:sub(cell[1] + 1, cell[1] + 1) ~= "h" then
            err("trampilla A no continua en conexion " .. c.index)
          end
        end
        for _, cell in ipairs(c.cells_b) do
          if level.grid.rows[cell[2] + 1]:sub(cell[1] + 1, cell[1] + 1) ~= "H" then
            err("escalera B no continua en conexion " .. c.index)
          end
        end
      else
        err("eje de conexion invalido")
      end
    end
  end
  if tree_count ~= #Graph.order - 1 then
    err("aristas de arbol: " .. tree_count .. " (esperadas " .. (#Graph.order - 1) .. ")")
  end
  -- Conectividad: todas las salas alcanzables desde START
  local reach = { [Graph.START] = true }
  local q = { Graph.START }
  local h = 1
  while h <= #q do
    local id = q[h]; h = h + 1
    local e = level.nodes[id]
    for _, ci in ipairs((e and e.conns) or {}) do
      local c = level.connections[ci]
      local other = (c.a == id) and c.b or c.a
      if not reach[other] then reach[other] = true; q[#q + 1] = other end
    end
  end
  for _, id in ipairs(Graph.order) do
    if not reach[id] then err("sala inalcanzable: " .. id) end
  end
  -- Rejilla
  if not level.grid or #level.grid.rows ~= level.h then err("rejilla con alto incorrecto") end
  for y = 1, level.h do
    if #level.grid.rows[y] ~= level.w then err("rejilla con ancho incorrecto fila " .. y) break end
  end
  return errors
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

-- Reconvierte una fila de rejilla en caracter en (tx, ty) 0-based.
function Assembler.tile_at(level, tx, ty)
  if not level or tx < 0 or ty < 0 or tx >= level.w or ty >= level.h then return "#" end
  return level.grid.rows[ty + 1]:sub(tx + 1, tx + 1)
end

return Assembler
