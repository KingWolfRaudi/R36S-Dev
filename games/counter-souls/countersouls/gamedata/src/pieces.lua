-- Biblioteca de salas grandes de Counter Souls (datos puros, sin LOVE).
-- Cada pieza es una sala hecha a mano de w x h tiles (16 px) con puertos en
-- cualquier lado:
--   E/W: hueco de 2 tiles de alto en la pared, al nivel del suelo (at = h-4).
--   N/S: hueco de 2 tiles de ancho con escalera 'H' (at = columna izquierda).
-- Caracteres: '#' solido, '.' aire, '=' plataforma one-way, '^' pinchos, 'H' escalera.
-- Convencion: fila de suelo superior = h-2 (0-based); las dos ultimas filas son
-- el suelo. En S la escalera ocupa solo las dos filas de suelo (boca);
-- en N la escalera cruza de techo a suelo.
-- Anclas: enemy = lista de { col, floor } (col es 0-based); torch = { col, row };
-- spawn/altar/chest/goal = { col, floor }.
local Pieces = {}

Pieces.TS = 16

local function parse_ports(def)
  local ports = {}
  local seen = {}
  for _, spec in ipairs(def.ports or {}) do
    local side, col = spec:match("^([ENWS])$"), nil
    if not side then
      side, col = spec:match("^([NS]):(%d+)$")
      col = tonumber(col)
    end
    assert(side, "puerto invalido en " .. tostring(def.id) .. ": " .. tostring(spec))
    local p
    if side == "E" or side == "W" then
      p = { side = side, at = def.h - 4 }
    else
      assert(col and col >= 2 and col <= def.w - 4,
        "columna N/S invalida en " .. tostring(def.id) .. ": " .. tostring(col))
      p = { side = side, at = col }
    end
    local key = p.side .. ":" .. p.at
    assert(not seen[key], "puerto duplicado en " .. tostring(def.id) .. ": " .. key)
    seen[key] = true
    ports[#ports + 1] = p
  end
  return ports
end

local function build(def)
  local w, h = def.w, def.h
  -- rejilla 1-based [y][x]
  local g = {}
  for y = 1, h do
    local row = {}
    for x = 1, w do row[x] = "." end
    g[y] = row
  end
  -- muros exteriores + suelo (dos filas)
  for y = 1, h do g[y][1] = "#"; g[y][w] = "#" end
  for x = 1, w do g[1][x] = "#"; g[h - 1][x] = "#"; g[h][x] = "#" end

  local ports = parse_ports(def)

  -- plataformas: p.x, p.w y altura sobre el suelo ciclada (2..4 tiles,
  -- alcanzables con salto / doble salto y visibles desde el suelo)
  local platform_ups = { 3, 2, 4, 2 }
  for i, p in ipairs(def.platforms or {}) do
    local up = platform_ups[(i - 1) % #platform_ups + 1]
    local row0 = (h - 2) - up
    local row = row0 + 1
    if row0 >= 2 and row0 <= h - 5 then
      for x = p.x + 1, math.min(w - 2, p.x + p.w) do
        if g[row][x] == "." then g[row][x] = "=" end
      end
    end
  end

  -- puertos
  for _, p in ipairs(ports) do
    if p.side == "E" then
      g[p.at + 1][w] = "."
      g[p.at + 2][w] = "."
    elseif p.side == "W" then
      g[p.at + 1][1] = "."
      g[p.at + 2][1] = "."
    elseif p.side == "N" then
      for r = 0, h - 3 do
        g[r + 1][p.at + 1] = "H"
        g[r + 1][p.at + 2] = "H"
      end
    elseif p.side == "S" then
      -- boca de escalera: solo las dos filas de suelo ('h' = trampilla: soporta
      -- al caminar y se atraviesa al trepar)
      for r = h - 2, h - 1 do
        g[r + 1][p.at + 1] = "h"
        g[r + 1][p.at + 2] = "h"
      end
      -- despejar plataformas sobre el hueco
      for r = 2, h - 3 do
        if g[r][p.at + 1] == "=" then g[r][p.at + 1] = "." end
        if g[r][p.at + 2] == "=" then g[r][p.at + 2] = "." end
      end
    end
  end

  local rows = {}
  for y = 1, h do rows[y] = table.concat(g[y]) end

  -- columnas reservadas (puertos + objetos) para anclas
  local floor_row = h - 2 -- 0-based
  local reserved = {}
  local function reserve(col, radius)
    radius = radius or 1
    for d = -radius, radius do reserved[col + d] = true end
  end
  for _, p in ipairs(ports) do
    if p.side == "E" then
      for c = 0, 3 do reserve(c, 0) end
    elseif p.side == "W" then
      for c = w - 4, w - 1 do reserve(c, 0) end
    else
      reserve(p.at, 1)
      reserve(p.at + 1, 1)
    end
  end

  local function tile_ok_for_floor(col)
    local x = col + 1
    if col < 1 or col > w - 2 then return false end
    local here = g[floor_row + 1][x]
    local above = g[floor_row][x]
    return here == "#" and (above == "." or above == "=")
  end
  local function find_col(want)
    want = math.max(2, math.min(w - 3, math.floor(want)))
    for d = 0, w do
      for _, c in ipairs({ want + d, want - d }) do
        if c >= 2 and c <= w - 3 and not reserved[c] and tile_ok_for_floor(c) then
          return c
        end
      end
    end
    return nil
  end

  local anchors = { enemy = {}, torch = {} }
  local obj_defs = {
    { key = "spawn", col = def.spawn_col },
    { key = "altar", col = def.altar_col },
    { key = "chest", col = def.chest_col },
    { key = "goal", col = def.goal_col },
  }
  for _, o in ipairs(obj_defs) do
    if o.col then
      local c = find_col(o.col)
      if c then
        anchors[o.key] = { col = c, floor = floor_row }
        reserve(c, 2)
      end
    end
  end

  -- anclas de enemigos
  local base_cols = def.enemy_cols
  if not base_cols or #base_cols == 0 then
    base_cols = {}
    for c = 4, w - 5, 2 do base_cols[#base_cols + 1] = c end
  end
  local used_cols = {}
  for _, col in ipairs(base_cols) do
    local c = math.max(3, math.min(w - 4, col))
    if not reserved[c] and not reserved[c - 1] and not reserved[c + 1]
      and not used_cols[c] and tile_ok_for_floor(c) then
      used_cols[c] = true
      anchors.enemy[#anchors.enemy + 1] = { col = c, floor = floor_row }
    end
  end

  -- antorchas (solo visuales)
  local torch_defs = def.torches
  if not torch_defs or #torch_defs == 0 then
    torch_defs = {
      { col = 4, row = 4 }, { col = math.floor(w / 3), row = 5 },
      { col = math.floor(2 * w / 3), row = 4 }, { col = w - 5, row = 5 },
    }
  end
  for _, t in ipairs(torch_defs) do
    local c = math.max(2, math.min(w - 3, t.col or t[1]))
    local r = math.max(2, math.min(h - 6, t.row or t[2]))
    anchors.torch[#anchors.torch + 1] = { col = c, row = r }
  end

  return {
    id = def.id, base_id = def.id, kind = def.kind, w = w, h = h,
    rows = rows, ports = ports, anchors = anchors,
    mirrorable = def.mirrorable ~= false,
  }
end

local defs = {
  -- ===== Forja inicial (raiz) =====
  { id = "forja_inicio_01", kind = "forge_start", w = 40, h = 22, ports = { "E", "N:14", "S:28" },
    platforms = { { x = 7, w = 6, y = 10 }, { x = 22, w = 6, y = 8 }, { x = 25, w = 5, y = 13 } },
    spawn_col = 4, altar_col = 8,
    torches = { { 3, 4 }, { 20, 5 }, { 35, 4 } } },
  { id = "forja_inicio_02", kind = "forge_start", w = 44, h = 22, ports = { "E", "S:30" },
    platforms = { { x = 7, w = 7, y = 9 }, { x = 22, w = 6, y = 11 }, { x = 32, w = 5, y = 6 } },
    spawn_col = 4, altar_col = 10,
    torches = { { 4, 4 }, { 22, 6 }, { 39, 4 } } },

  -- ===== Combates (4-5 puertos, varias formas) =====
  { id = "combate_01", kind = "combat", w = 44, h = 22, ports = { "E", "W", "N:10", "S:28", "N:36" },
    platforms = { { x = 6, w = 6, y = 10 }, { x = 16, w = 6, y = 8 }, { x = 28, w = 6, y = 11 }, { x = 35, w = 5, y = 6 } } },
  { id = "combate_02", kind = "combat", w = 48, h = 24, ports = { "E", "W", "N:16", "S:32", "S:8" },
    platforms = { { x = 8, w = 7, y = 11 }, { x = 20, w = 8, y = 9 }, { x = 34, w = 7, y = 12 }, { x = 39, w = 5, y = 7 } } },
  { id = "combate_03", kind = "combat", w = 40, h = 20, ports = { "E", "W", "S:18", "N:10", "S:30" },
    platforms = { { x = 5, w = 6, y = 8 }, { x = 18, w = 6, y = 6 }, { x = 28, w = 6, y = 9 } } },
  { id = "combate_04", kind = "combat", w = 52, h = 24, ports = { "E", "W", "S:12", "S:40" },
    platforms = { { x = 7, w = 8, y = 12 }, { x = 20, w = 7, y = 9 }, { x = 33, w = 7, y = 12 }, { x = 42, w = 6, y = 7 } } },
  { id = "combate_05", kind = "combat", w = 46, h = 22, ports = { "E", "W", "N:16", "S:22", "N:32" },
    platforms = { { x = 6, w = 7, y = 9 }, { x = 20, w = 6, y = 7 }, { x = 30, w = 7, y = 11 } } },
  { id = "combate_06", kind = "combat", w = 42, h = 22, ports = { "E", "W", "S:8", "N:20", "S:32" },
    platforms = { { x = 4, w = 6, y = 10 }, { x = 13, w = 6, y = 7 }, { x = 26, w = 7, y = 11 } } },
  { id = "combate_07", kind = "combat", w = 50, h = 24, ports = { "E", "W", "S:18", "N:24", "N:8" },
    platforms = { { x = 8, w = 8, y = 11 }, { x = 22, w = 7, y = 9 }, { x = 36, w = 7, y = 13 } } },
  { id = "combate_08", kind = "combat", w = 44, h = 22, ports = { "E", "N:8", "S:22" },
    platforms = { { x = 12, w = 7, y = 7 }, { x = 26, w = 6, y = 10 }, { x = 34, w = 6, y = 7 } } },

  -- ===== Elite (rama) =====
  { id = "elite_01", kind = "elite", w = 40, h = 22, ports = { "E", "W", "N:14", "S:28", "S:6" },
    platforms = { { x = 6, w = 6, y = 9 }, { x = 18, w = 6, y = 7 }, { x = 28, w = 6, y = 11 } } },
  { id = "elite_02", kind = "elite", w = 44, h = 24, ports = { "E", "W", "S:20", "N:30", "N:10" },
    platforms = { { x = 8, w = 7, y = 11 }, { x = 22, w = 7, y = 9 }, { x = 34, w = 5, y = 7 } } },

  -- ===== Encuentro especial (rama con cofre) =====
  { id = "especial_01", kind = "special", w = 40, h = 20, ports = { "E", "W", "S:22", "N:10" },
    platforms = { { x = 6, w = 7, y = 8 }, { x = 20, w = 7, y = 10 }, { x = 30, w = 5, y = 6 } },
    chest_col = 30 },
  { id = "especial_02", kind = "special", w = 42, h = 22, ports = { "E", "W", "N:12", "S:28" },
    platforms = { { x = 8, w = 7, y = 9 }, { x = 22, w = 7, y = 8 } },
    chest_col = 32 },

  -- ===== Forja media =====
  { id = "forja_media_01", kind = "forge_mid", w = 42, h = 22, ports = { "E", "W", "N:20", "S:32" },
    platforms = { { x = 6, w = 6, y = 9 }, { x = 16, w = 5, y = 7 }, { x = 28, w = 6, y = 11 } },
    altar_col = 12 },
  { id = "forja_media_02", kind = "forge_mid", w = 44, h = 22, ports = { "E", "W", "S:18", "N:30" },
    platforms = { { x = 7, w = 7, y = 10 }, { x = 22, w = 6, y = 7 }, { x = 32, w = 5, y = 8 } },
    altar_col = 10 },

  -- ===== Salida (meta) =====
  { id = "salida_01", kind = "exit", w = 40, h = 20, ports = { "E", "W", "N:10", "S:28" },
    platforms = { { x = 8, w = 7, y = 8 }, { x = 22, w = 6, y = 10 } },
    goal_col = 31 },
  { id = "salida_02", kind = "exit", w = 38, h = 20, ports = { "E", "W", "S:20", "N:10" },
    platforms = { { x = 6, w = 6, y = 8 }, { x = 20, w = 6, y = 11 } },
    goal_col = 28 },
}

Pieces.list = {}
Pieces.by_id = {}
for _, def in ipairs(defs) do
  local piece = build(def)
  Pieces.list[#Pieces.list + 1] = piece
  Pieces.by_id[piece.id] = piece
end

-- Variante espejada horizontalmente (mantiene la gravedad; W<->E, columnas N/S y anclas).
function Pieces.mirror(piece)
  if not piece or piece.mirrored or not piece.mirrorable then return nil end
  if Pieces.by_id[piece.id .. "|M"] then return Pieces.by_id[piece.id .. "|M"] end
  local rows = {}
  for y = 1, piece.h do rows[y] = piece.rows[y]:reverse() end
  local ports = {}
  for _, p in ipairs(piece.ports) do
    if p.side == "E" then ports[#ports + 1] = { side = "W", at = p.at }
    elseif p.side == "W" then ports[#ports + 1] = { side = "E", at = p.at }
    else ports[#ports + 1] = { side = p.side, at = piece.w - 2 - p.at } end
  end
  local function mirror_col(col) return piece.w - 1 - col end
  local anchors = { enemy = {}, torch = {} }
  for _, e in ipairs(piece.anchors.enemy or {}) do
    anchors.enemy[#anchors.enemy + 1] = { col = mirror_col(e.col), floor = e.floor }
  end
  for _, t in ipairs(piece.anchors.torch or {}) do
    anchors.torch[#anchors.torch + 1] = { col = mirror_col(t.col), row = t.row }
  end
  for _, key in ipairs({ "spawn", "altar", "chest", "goal" }) do
    local a = piece.anchors[key]
    if a then anchors[key] = { col = mirror_col(a.col), floor = a.floor } end
  end
  local m = {
    id = piece.id .. "|M", base_id = piece.base_id or piece.id, mirrored = true,
    kind = piece.kind, w = piece.w, h = piece.h, rows = rows, ports = ports,
    anchors = anchors, mirrorable = false,
  }
  Pieces.by_id[m.id] = m
  return m
end

function Pieces.get(id)
  return Pieces.by_id[id]
end

-- Validacion pura de una pieza (devuelve lista de errores).
function Pieces.validate(p)
  local errors = {}
  local function err(msg) errors[#errors + 1] = tostring(p.id) .. ": " .. msg end
  if not p or type(p.w) ~= "number" or type(p.h) ~= "number" then return { "pieza invalida" } end
  local w, h = p.w, p.h
  local valid = { ["#"] = true, ["="] = true, ["^"] = true, ["."] = true, ["H"] = true, ["h"] = true }
  if #p.rows ~= h then err("numero de filas") end
  for y = 1, h do
    local row = p.rows[y]
    if type(row) ~= "string" or #row ~= w then err("ancho fila " .. y) end
    for x = 1, #row do
      if not valid[row:sub(x, x)] then err("caracter invalido en " .. x .. "," .. y) end
    end
  end
  local floor_row = h - 2
  -- puertos
  local port_keys = {}
  for _, pdef in ipairs(p.ports or {}) do
    local key = pdef.side .. ":" .. pdef.at
    if port_keys[key] then err("puerto duplicado " .. key) end
    port_keys[key] = true
    if pdef.side == "E" or pdef.side == "W" then
      if pdef.at ~= h - 4 then err("puerto E/W fuera de altura de suelo") end
      local c = (pdef.side == "E") and w or 1
      local r1 = pdef.at + 1
      if p.rows[r1]:sub(c, c) ~= "." or p.rows[r1 + 1]:sub(c, c) ~= "." then
        err("hueco de puerta E/W no abierto")
      end
      if p.rows[r1 + 2]:sub(c, c) ~= "#" then err("falta suelo bajo puerta E/W") end
    elseif pdef.side == "N" or pdef.side == "S" then
      local c = pdef.at
      if c < 2 or c > w - 4 then err("columna N/S fuera de rango") end
      if pdef.side == "N" then
        for r = 1, h - 2 do
          if p.rows[r]:sub(c + 1, c + 2) ~= "HH" then err("escalera N incompleta en fila " .. r) break end
        end
        if p.rows[h - 1]:sub(c + 1, c + 2) ~= "##" or p.rows[h]:sub(c + 1, c + 2) ~= "##" then
          err("suelo solido bajo escalera N")
        end
      else
        if p.rows[h - 1]:sub(c + 1, c + 2) ~= "hh" or p.rows[h]:sub(c + 1, c + 2) ~= "hh" then
          err("boca de escalera S incompleta")
        end
        for r = 2, h - 2 do
          local seg = p.rows[r]:sub(c + 1, c + 2)
          if seg:find("#") or seg:find("H") or seg:find("h") or seg:find("=") then
            err("columna S obstruida en fila " .. r) break
          end
        end
      end
    else
      err("lado de puerto invalido")
    end
  end
  -- muros: columnas 1 y w solidas salvo puertas E/W
  for y = 1, h do
    local left_open, right_open = false, false
    for _, pdef in ipairs(p.ports or {}) do
      if (pdef.side == "W" or pdef.side == "E") and (y == pdef.at + 1 or y == pdef.at + 2) then
        if pdef.side == "W" then left_open = true else right_open = true end
      end
    end
    local lc, rc = p.rows[y]:sub(1, 1), p.rows[y]:sub(w, w)
    if left_open then
      if lc ~= "." then err("muro W no abierto en fila " .. y) end
    elseif lc ~= "#" then err("muro W roto en fila " .. y) end
    if right_open then
      if rc ~= "." then err("muro E no abierto en fila " .. y) end
    elseif rc ~= "#" then err("muro E roto en fila " .. y) end
  end
  -- techo: '#' salvo columnas N (H); fila inferior siempre '#'
  for x = 1, w do
    local c = p.rows[1]:sub(x, x)
    if c ~= "#" and c ~= "H" then err("techo roto en col " .. x) end
    local last = p.rows[h]:sub(x, x)
    if last ~= "#" and last ~= "h" then err("ultima fila no solida col " .. x) end
    local fl = p.rows[h - 1]:sub(x, x)
    if fl ~= "#" and fl ~= "h" then err("penultima fila no solida col " .. x) end
  end
  -- anclas sobre suelo alcanzable
  local function anchor_ok(a)
    if type(a) ~= "table" or type(a.col) ~= "number" or type(a.floor) ~= "number" then return false end
    local c = a.col + 1
    local r = a.floor + 1
    if c < 2 or c > w - 1 or r < 2 or r > h - 1 then return false end
    return p.rows[r]:sub(c, c) == "#" and p.rows[r - 1]:sub(c, c) == "."
  end
  local an = p.anchors or {}
  for _, e in ipairs(an.enemy or {}) do
    if not anchor_ok(e) then err("ancla enemigo invalida") end
  end
  for _, key in ipairs({ "spawn", "altar", "chest", "goal" }) do
    if an[key] and not anchor_ok(an[key]) then err("ancla " .. key .. " invalida") end
  end
  for _, t in ipairs(an.torch or {}) do
    if type(t.col) ~= "number" or type(t.row) ~= "number" or t.col < 1 or t.col > w - 2 or t.row < 1 or t.row > h - 4 then
      err("antorcha fuera de rango")
    end
  end
  if p.kind == "combat" and #(an.enemy or {}) < 6 then err("combate con menos de 6 anclas de enemigo") end
  if (p.kind == "forge_start" or p.kind == "forge_mid") and not an.altar then err("forja sin altar") end
  if p.kind == "special" and not an.chest then err("especial sin cofre") end
  if p.kind == "exit" and not an.goal then err("salida sin meta") end
  if p.kind == "forge_start" and not an.spawn then err("forja inicial sin spawn") end
  return errors
end

return Pieces
