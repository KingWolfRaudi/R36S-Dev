-- Tests de logica pura de Counter Souls (Lua 5.1+/LuaJIT/Lua 5.4, sin LOVE).
-- Ejecutar desde games/counter-souls:  lua tests/run.lua
package.path = "./countersouls/gamedata/?.lua;" .. package.path

local Rng = require("src.rng")
local Pieces = require("src.pieces")
local Graph = require("src.graph")
local Assembler = require("src.assembler")
local Populate = require("src.populate")
local Economy = require("src.economy")
local Run = require("src.run")
local Enemies = require("src.enemies")
local Physics = require("src.physics")
local Scale = require("src.scale")
local Util = require("src.util")
local Camera = require("src.camera")
local Climb = require("src.climb")
local Nav = require("src.nav")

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
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-6)
end
local function eq_list(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end
local function floor_query(tx, ty)
  if ty >= 13 then return "#" end
  return "."
end
local function stub_save(values)
  local s = { values = values or {} }
  function s:get(key, default)
    local v = self.values[key]
    if v == nil then return default end
    return v
  end
  function s:set(key, value) self.values[key] = value; return true end
  return s
end

-- ===== Util / Scale / RNG =====
check(Util.clamp(5, 0, 3) == 3 and Util.clamp(-1, 0, 3) == 0 and Util.clamp(2, 0, 3) == 2, "util clamp")
check(Util.normalize_axis(0, 0.04) == 0, "util deadzone")
check(approx(Util.normalize_axis(0.52, 0.04), 0.5), "util normaliza eje")
check(Util.normalize_axis(0 / 0, 0.04) == 0, "util NaN -> 0")

local s, ox, oy = Scale.compute(640, 480, 320, 240)
check(s == 2 and ox == 0 and oy == 0, "scale 640x480 -> 2x")
s, ox, oy = Scale.compute(1280, 720, 320, 240)
check(s == 3 and ox == 160 and oy == 0, "scale 1280x720 -> 3x centrado")

local r1 = Rng.new(12345)
local r2 = Rng.new(12345)
local v1, v2 = {}, {}
for i = 1, 20 do v1[i] = r1:next(); v2[i] = r2:next() end
check(eq_list(v1, v2), "rng determinista")
check(r1:next() ~= v1[20], "rng avanza")
local in_range = true
for i = 1, 500 do
  local value = r1:int(3, 7)
  if value < 3 or value > 7 then in_range = false end
end
check(in_range, "rng int en rango")
local shuffled = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }
r2:shuffle(shuffled)
local seen_shuffle = {}
local perm = true
for _, v in ipairs(shuffled) do
  if seen_shuffle[v] then perm = false end
  seen_shuffle[v] = true
end
check(perm and #shuffled == 10, "rng shuffle es permutacion")
check(Rng.hash_string("combate_a") == Rng.hash_string("combate_a"), "hash estable")

-- ===== Physics =====
check(Physics.overlaps(0, 0, 10, 10, 5, 5, 10, 10), "AABB solapa")
check(not Physics.overlaps(0, 0, 10, 10, 10, 0, 10, 10), "AABB borde no solapa")
local body = { x = 10, y = 0, w = 10, h = 14, vx = 0, vy = 120, on_ground = false }
for _ = 1, 60 do
  body.vy = math.min(320, body.vy + 700 / 60)
  Physics.move(body, 1 / 60, 16, floor_query)
end
check(approx(body.y, 13 * 16 - 14) and body.vy == 0 and body.on_ground == true, "aterriza en suelo")
local plat_query = function(tx, ty) if ty == 10 then return "=" end return "." end
local jumper = { x = 10, y = 0, w = 10, h = 14, vx = 0, vy = 80, on_ground = false }
for _ = 1, 60 do
  jumper.vy = math.min(320, jumper.vy + 700 / 60)
  Physics.move(jumper, 1 / 60, 16, plat_query)
end
check(approx(jumper.y, 10 * 16 - 14), "aterriza en plataforma one-way")
local spike = { x = 16, y = 16, w = 10, h = 14 }
local spike_query = function(tx, ty) if ty == 1 then return "^" end return "." end
check(Physics.touches_tile(spike, 16, spike_query, "^"), "detecta pinchos")

-- ===== Pieces =====
local valid_chars = { ["#"] = true, ["="] = true, ["^"] = true, ["."] = true, ["H"] = true, ["h"] = true }
local ids = {}
local kind_count = {}
local vertical_ports, horizontal_ports = 0, 0
for _, p in ipairs(Pieces.list) do
  local tag = p.id
  check(not ids[p.id], "pieza id unico: " .. tag)
  ids[p.id] = true
  kind_count[p.kind] = (kind_count[p.kind] or 0) + 1
  local errs = Pieces.validate(p)
  check(#errs == 0, tag .. ": valida (" .. tostring(errs[1]) .. ")")
  check(p.w >= 36 and p.w <= 56, tag .. ": ancho grande 36..56")
  check(p.h >= 20 and p.h <= 26, tag .. ": alto 20..26")
  check(#p.rows == p.h, tag .. ": filas = alto")
  local rows_ok = true
  for y = 1, #p.rows do
    if #p.rows[y] ~= p.w then rows_ok = false end
    for x = 1, #p.rows[y] do
      if not valid_chars[p.rows[y]:sub(x, x)] then rows_ok = false end
    end
  end
  check(rows_ok, tag .. ": filas de ancho w con caracteres validos")
  check(#p.ports >= 1, tag .. ": al menos 1 puerto")
  local port_ok = true
  for _, pd in ipairs(p.ports) do
    if pd.side == "E" or pd.side == "W" then
      horizontal_ports = horizontal_ports + 1
      if pd.at ~= p.h - 4 then port_ok = false end
      local col = (pd.side == "E") and p.w or 1
      if p.rows[pd.at + 1]:sub(col, col) ~= "." or p.rows[pd.at + 2]:sub(col, col) ~= "." then port_ok = false end
      if p.rows[pd.at + 3]:sub(col, col) ~= "#" then port_ok = false end
    elseif pd.side == "N" or pd.side == "S" then
      vertical_ports = vertical_ports + 1
      if pd.at < 2 or pd.at > p.w - 4 then port_ok = false end
      if pd.side == "N" then
        for r = 1, p.h - 2 do
          if p.rows[r]:sub(pd.at + 1, pd.at + 2) ~= "HH" then port_ok = false end
        end
      else
        if p.rows[p.h - 1]:sub(pd.at + 1, pd.at + 2) ~= "hh"
          or p.rows[p.h]:sub(pd.at + 1, pd.at + 2) ~= "hh" then
          port_ok = false
        end
      end
    else
      port_ok = false
    end
  end
  check(port_ok, tag .. ": puertos con hueco/escalera reales")
  local function anchor_ok(a)
    if type(a) ~= "table" or type(a.col) ~= "number" or type(a.floor) ~= "number" then return false end
    local x = a.col + 1
    local r = a.floor + 1
    if x < 2 or x > p.w - 1 or r < 2 or r > p.h - 1 then return false end
    return p.rows[r]:sub(x, x) == "#" and p.rows[r - 1]:sub(x, x) == "."
  end
  local a = p.anchors or {}
  for _, e in ipairs(a.enemy or {}) do
    check(anchor_ok(e), tag .. ": ancla enemigo valida")
  end
  if a.spawn then check(anchor_ok(a.spawn), tag .. ": ancla spawn valida") end
  if a.altar then check(anchor_ok(a.altar), tag .. ": ancla altar valida") end
  if a.chest then check(anchor_ok(a.chest), tag .. ": ancla cofre valida") end
  if a.goal then check(anchor_ok(a.goal), tag .. ": ancla meta valida") end
  if p.kind == "combat" then check(#(a.enemy or {}) >= 6, tag .. ": >=6 anclas de enemigo") end
  if p.kind == "forge_start" or p.kind == "forge_mid" then check(a.altar ~= nil, tag .. ": forja con altar") end
  if p.kind == "forge_start" then check(a.spawn ~= nil, tag .. ": forja inicial con spawn") end
  if p.kind == "special" then check(a.chest ~= nil, tag .. ": especial con cofre") end
  if p.kind == "exit" then check(a.goal ~= nil, tag .. ": salida con meta") end
  for _, t in ipairs(a.torch or {}) do
    check(t.col >= 1 and t.col <= p.w - 2 and t.row >= 1 and t.row <= p.h - 4, tag .. ": antorcha en rango")
  end
  local m = Pieces.mirror(p)
  check(m ~= nil and m.id == p.id .. "|M" and m.base_id == p.id and m.mirrored == true, tag .. ": espejo disponible")
  if m then
    check(#Pieces.validate(m) == 0, tag .. ": espejo valido")
    check(m.w == p.w and m.h == p.h, tag .. ": espejo mantiene medidas")
    check(Pieces.get(m.id) == m, tag .. ": espejo registrado")
    local rows_rev = true
    for y = 1, p.h do
      if m.rows[y] ~= p.rows[y]:reverse() then rows_rev = false end
    end
    check(rows_rev, tag .. ": espejo invierte filas")
    local ports_ok = #m.ports == #p.ports
    for i, pd in ipairs(p.ports) do
      local md = m.ports[i]
      if pd.side == "E" then ports_ok = ports_ok and md.side == "W" and md.at == pd.at
      elseif pd.side == "W" then ports_ok = ports_ok and md.side == "E" and md.at == pd.at
      else ports_ok = ports_ok and md.side == pd.side and md.at == p.w - 2 - pd.at end
    end
    check(ports_ok, tag .. ": espejo invierte puertos")
    check(Pieces.mirror(m) == nil, tag .. ": espejo de espejo no")
  end
end
check(#Pieces.list >= 18, "biblioteca >= 18 piezas")
check((kind_count.forge_start or 0) >= 2, "2+ piezas forja inicial")
check((kind_count.combat or 0) >= 8, "8+ piezas combate")
check((kind_count.elite or 0) >= 2, "2+ piezas elite")
check((kind_count.special or 0) >= 2, "2+ piezas especial")
check((kind_count.forge_mid or 0) >= 2, "2+ piezas forja media")
check((kind_count.exit or 0) >= 2, "2+ piezas salida")
check(vertical_ports >= 10 and horizontal_ports >= 10, "puertos en ambos ejes")

-- ===== Graph =====
check(#Graph.validate() == 0, "grafo valido")
check(#Graph.order == 9, "grafo 9 nodos")
local r_start = Graph.requirements(Graph.START)
check(r_start.parent == nil and r_start.children == 1, "raiz con 1 hijo")
check(Graph.requirements("combate_a").parent == "forja_inicial"
  and Graph.requirements("combate_a").children == 2, "combate_a bifurca")
check(Graph.requirements("especial").parent == "combate_a"
  and Graph.nodes.especial.dead_end == true and Graph.nodes.especial.kind == "special", "especial rama con cofre")
check(Graph.requirements("combate_b").parent == "combate_a"
  and Graph.requirements("combate_b").children == 2, "combate_b bifurca")
check(Graph.requirements("elite").parent == "combate_b" and #Graph.nodes.elite.out == 0
  and Graph.nodes.elite.kind == "elite", "elite rama")
check(Graph.requirements("combate_c").parent == "combate_b"
  and Graph.requirements("combate_c").children == 1, "combate_c en tronco")
check(Graph.requirements("forja_media").parent == "combate_c", "forja media tras combate_c")
check(Graph.requirements("combate_d").parent == "forja_media"
  and Graph.requirements("combate_d").children == 1, "combate_d tras forja")
check(Graph.requirements("salida").parent == "combate_d" and Graph.nodes.salida.final == true, "salida final")
check(#Graph.parents("forja_media") == 1 and Graph.parents("forja_media")[1] == "combate_c", "forja media con 1 padre")
check(#Graph.edges() == 8, "8 aristas de arbol")
for _, id in ipairs(Graph.order) do
  check(#Assembler.candidates(id) >= 2, "2+ candidatas para " .. id)
end
check(#Assembler.candidates("combate_a") >= 8, "8+ candidatas para combate")

-- ===== Assembler 2D =====
local function level_signature(level)
  local parts = {}
  for _, id in ipairs(Graph.order) do
    local e = level.nodes[id]
    parts[#parts + 1] = e.piece .. "@" .. e.x .. "," .. e.y
  end
  for _, c in ipairs(level.connections) do
    parts[#parts + 1] = c.a .. ">" .. c.b .. ":" .. c.axis .. (c.tree and "T" or "X")
  end
  return table.concat(parts, "|")
end
local seen_sigs = {}
local sig_count = 0
local size_seen = {}
local size_count = 0
local start_seen = {}
local start_count = 0
local vert_tree, horiz_tree, extras_total, extra_seeds = 0, 0, 0, 0
local max_w, max_h, stacked_h = 0, 0, 0
for seed = 1, 200 do
  local level, err = Assembler.assemble(seed)
  check(level ~= nil, "ensambla seed " .. seed .. " " .. tostring(err))
  if level then
    check(#Assembler.validate(level) == 0, "nivel valido seed " .. seed)
    local sig = level_signature(level)
    if not seen_sigs[sig] then seen_sigs[sig] = true; sig_count = sig_count + 1 end
    if seed <= 10 then
      local again = Assembler.assemble(seed)
      check(again and level_signature(again) == sig and again.seed == level.seed, "determinismo seed " .. seed)
    end
    local size_key = level.w .. "x" .. level.h
    if not size_seen[size_key] then size_seen[size_key] = true; size_count = size_count + 1 end
    local sk = level.nodes[Graph.START].x .. "," .. level.nodes[Graph.START].y
    if not start_seen[sk] then start_seen[sk] = true; start_count = start_count + 1 end
    if level.h > 30 then stacked_h = stacked_h + 1 end
    if level.w > max_w then max_w = level.w end
    if level.h > max_h then max_h = level.h end
    local shape_ok = true
    local rooms_list = {}
    for _, id in ipairs(Graph.order) do
      local entry = level.nodes[id]
      local node = Graph.nodes[id]
      local piece = entry and Pieces.get(entry.piece)
      if not piece or piece.kind ~= node.kind then shape_ok = false end
      if entry then
        if entry.x < 0 or entry.y < 0 or entry.x + entry.w > level.w or entry.y + entry.h > level.h then
          shape_ok = false
        end
        rooms_list[#rooms_list + 1] = entry
      end
    end
    check(shape_ok, "nodos y piezas correctos seed " .. seed)
    local overlap = false
    for i = 1, #rooms_list do
      for j = i + 1, #rooms_list do
        local A, B = rooms_list[i], rooms_list[j]
        if A.x < B.x + B.w and B.x < A.x + A.w and A.y < B.y + B.h and B.y < A.y + A.h then
          overlap = true
        end
      end
    end
    check(not overlap, "salas sin solape seed " .. seed)
    local tree_n = 0
    local align_ok = true
    for _, c in ipairs(level.connections) do
      if c.tree then
        tree_n = tree_n + 1
        if c.axis == "v" then vert_tree = vert_tree + 1 else horiz_tree = horiz_tree + 1 end
      end
      local A, B = level.nodes[c.a], level.nodes[c.b]
      if not A or not B then align_ok = false
      elseif c.axis == "h" then
        if A.x + A.w ~= B.x or c.side_a ~= "E" or c.side_b ~= "W" then align_ok = false end
        if A.y + A.h - 2 ~= B.y + B.h - 2 then align_ok = false end -- suelos alineados
        if level.grid.rows[c.y0 + 1]:sub(c.x0 + 1, c.x0 + 2) ~= ".."
          or level.grid.rows[c.y0 + 2]:sub(c.x0 + 1, c.x0 + 2) ~= ".." then
          align_ok = false
        end
      elseif c.axis == "v" then
        if A.y + A.h ~= B.y or c.side_a ~= "S" or c.side_b ~= "N" then align_ok = false end
        local x = c.x0
        if level.grid.rows[c.y0 + 1]:sub(x + 1, x + 2) ~= "hh" then align_ok = false end
        if level.grid.rows[c.y0 + 2]:sub(x + 1, x + 2) ~= "HH" then align_ok = false end
      else
        align_ok = false
      end
    end
    check(tree_n == 8, "8 conexiones de arbol seed " .. seed)
    check(align_ok, "conexiones opuestas y alineadas seed " .. seed)
    if #level.extra_edges > 0 then
      extra_seeds = extra_seeds + 1
      extras_total = extras_total + #level.extra_edges
    end
    local seal_ok = true
    for _, id in ipairs(Graph.order) do
      local entry = level.nodes[id]
      local piece = Pieces.get(entry.piece)
      for i, pd in ipairs(piece.ports) do
        if not entry.used[i] then
          if pd.side == "E" or pd.side == "W" then
            local col = (pd.side == "E") and (entry.x + entry.w - 1) or entry.x
            local row1 = level.grid.rows[entry.y + pd.at + 1]
            local row2 = level.grid.rows[entry.y + pd.at + 2]
            if row1:sub(col + 1, col + 1) ~= "#" or row2:sub(col + 1, col + 1) ~= "#" then seal_ok = false end
          elseif pd.side == "N" then
            local col = entry.x + pd.at
            if level.grid.rows[entry.y + 1]:sub(col + 1, col + 2) ~= "##" then seal_ok = false end
            if level.grid.rows[entry.y + 2]:sub(col + 1, col + 2) ~= ".." then seal_ok = false end
          elseif pd.side == "S" then
            local col = entry.x + pd.at
            if level.grid.rows[entry.y + entry.h - 1]:sub(col + 1, col + 2) ~= "##" then seal_ok = false end
            if level.grid.rows[entry.y + entry.h]:sub(col + 1, col + 2) ~= "##" then seal_ok = false end
          end
        end
      end
    end
    check(seal_ok, "puertos sin conexion sellados seed " .. seed)
    check(Assembler.tile_at(level, -1, 0) == "#" and Assembler.tile_at(level, level.w, 0) == "#", "tile_at fuera de limites solido")
  end
end
check(sig_count >= 50, "variedad de mapas (>=50 firmas) (" .. sig_count .. ")")
check(size_count >= 30, "variedad de tamanios (" .. size_count .. ")")
check(start_count >= 10, "posicion inicial varia (" .. start_count .. ")")
check(vert_tree >= 100 and horiz_tree >= 100, "conexiones en ambos ejes (" .. horiz_tree .. "H/" .. vert_tree .. "V)")
check(stacked_h > 0 and max_h > 30, "mapas apilados en vertical (max h " .. max_h .. ")")
check(max_w > 60, "mapas mas anchos que una sala (max w " .. max_w .. ")")
check(extra_seeds >= 1 and extras_total >= 1, "algunos mapas con atajos extra (" .. extra_seeds .. " seeds, " .. extras_total .. " atajos)")
check(Assembler.assemble(2147483646) ~= nil, "semilla grande")
check(Assembler.assemble(0) ~= nil, "semilla cero")

-- ===== Populate / Run =====
for seed = 1, 30 do
  local run = Run.new(seed)
  check(run ~= nil and run.level ~= nil, "run nueva seed " .. seed)
  if run then
    local total_enemies = 0
    for _, id in ipairs(Graph.order) do
      local node = Graph.nodes[id]
      local entry = run.level.nodes[id]
      local room = run.rooms[id]
      check(room ~= nil, "poblacion de " .. id)
      if room and entry then
        local fn = room.enemies
        total_enemies = total_enemies + #fn
        local rx0, rx1 = entry.x * 16, (entry.x + entry.w) * 16
        local ry0, ry1 = entry.y * 16, (entry.y + entry.h) * 16
        local floor_y = (entry.y + entry.h - 2) * 16
        if node.kind == "combat" then
          check(#fn == 4, id .. ": 4 enemigos")
          local min_sep = true
          for i = 1, #fn do
            local e = fn[i]
            local spec = Enemies.spec(e.kind)
            check(e.kind == "aldeano" or e.kind == "mastin", id .. ": tipo de enemigo")
            check(e.x >= rx0 + 16 and e.x + spec.w <= rx1 - 16, id .. ": enemigo dentro de la sala")
            check(e.y == floor_y - spec.h, id .. ": enemigo sobre el suelo")
            check(e.y >= ry0 and e.y + spec.h <= ry1, id .. ": enemigo en limites verticales")
            for j = i + 1, #fn do
              local o = fn[j]
              local ospec = Enemies.spec(o.kind)
              if math.abs((e.x + spec.w / 2) - (o.x + ospec.w / 2)) < 24 then min_sep = false end
            end
          end
          check(min_sep, id .. ": enemigos separados")
          check(room.chest == nil and room.altar == nil and room.goal == nil, id .. ": sin objetos de otro tipo")
        elseif node.kind == "elite" then
          check(#fn == 1 and fn[1].kind == "fantasma" and fn[1].elite == true, id .. ": un fantasma elite")
          check(fn[1].x >= rx0 and fn[1].x + 14 <= rx1 and fn[1].y >= ry0 and fn[1].y + 18 <= ry1,
            id .. ": elite dentro de sala")
        else
          check(#fn == 0, id .. ": sin enemigos")
        end
        if node.kind == "special" then
          check(room.chest ~= nil and room.chest.w == 24, id .. ": cofre presente")
          check(room.chest.cx >= rx0 and room.chest.cx <= rx1, id .. ": cofre en sala")
        else
          check(room.chest == nil, id .. ": sin cofre")
        end
        if node.kind == "forge_start" or node.kind == "forge_mid" then
          check(room.altar ~= nil and room.altar.w == 28, id .. ": altar presente")
          check(room.altar.cx >= rx0 and room.altar.cx <= rx1, id .. ": altar en sala")
        else
          check(room.altar == nil, id .. ": sin altar")
        end
        if node.kind == "forge_start" then
          check(room.spawn ~= nil and room.spawn.floor_y == floor_y, id .. ": spawn en suelo")
        else
          check(room.spawn == nil, id .. ": sin spawn")
        end
        if node.kind == "exit" then
          check(room.goal ~= nil and room.goal.w == 32, id .. ": meta presente")
          check(room.goal.cx >= rx0 and room.goal.cx <= rx1, id .. ": meta en sala")
        else
          check(room.goal == nil, id .. ": sin meta")
        end
        local torch_ok = true
        for _, t in ipairs(room.torches) do
          if t.x < rx0 + 16 or t.x > rx1 - 16 or t.y < ry0 or t.y > ry1 then torch_ok = false end
        end
        check(torch_ok, id .. ": antorchas dentro de la sala")
      end
    end
    check(total_enemies >= 16 and total_enemies <= 20, "presupuesto de enemigos por run (" .. total_enemies .. ")")
    if seed <= 5 then
      local again = Run.new(seed)
      local same = true
      for _, id in ipairs(Graph.order) do
        local a, b = run.rooms[id].enemies, again.rooms[id].enemies
        if #a ~= #b then same = false end
        for i = 1, math.min(#a, #b) do
          if a[i].kind ~= b[i].kind or a[i].x ~= b[i].x or a[i].y ~= b[i].y then same = false end
        end
      end
      check(same, "poblacion determinista seed " .. seed)
    end
    check(not Run.is_cleared(run, "combate_a"), "run: sala no limpia al inicio")
    Run.mark_cleared(run, "combate_a")
    check(Run.is_cleared(run, "combate_a"), "run: marcar limpia")
    Run.mark_looted(run, "especial")
    check(Run.is_looted(run, "especial"), "run: marcar saqueada")
    check(Run.add_fragments(run, 5) == 5, "run: suma fragmentos")
    check(Run.player_damage({ dmg = 2 }, run) == 2, "run: dano base")
    run.mods.dmg_mult = 1.25
    check(approx(Run.player_damage({ dmg = 2 }, run), 2.5), "run: multiplicador de dano")
  end
end

-- ===== Escaleras: fisica H/h (trampilla one-way al caer, atravesable trepando) =====
local hquery = function(tx, ty)
  if ty == 5 and (tx == 2 or tx == 3) then return "h" end
  if ty >= 8 then return "#" end
  return "."
end
local hbody = { x = 2 * 16, y = 0, w = 10, h = 14, vx = 0, vy = 120, on_ground = false }
for i = 1, 60 do
  hbody.vy = math.min(320, hbody.vy + 700 / 60)
  Physics.move(hbody, 1 / 60, 16, hquery)
end
check(approx(hbody.y, 5 * 16 - 14) and hbody.on_ground == true, "escalera H sostiene al caer")
local hbody2 = { x = 2 * 16, y = 0, w = 10, h = 14, vx = 0, vy = 120, on_ground = false, climbing = true }
for i = 1, 60 do
  hbody2.vy = math.min(320, hbody2.vy + 700 / 60)
  Physics.move(hbody2, 1 / 60, 16, hquery)
end
check(approx(hbody2.y, 8 * 16 - 14), "escalera H atravesable al trepar")

-- ===== Camara 2D =====
local Camera = require("src.camera")
check(Camera.clamp_axis(-5, 320, 1000) == 0, "camara clamp izquierda")
check(Camera.clamp_axis(900, 320, 1000) == 680, "camara clamp derecha")
check(Camera.clamp_axis(10, 320, 200) == -60, "camara centra si mundo < vista")
local cm = Camera.new(320, 240, { smooth = 8, lookahead = 24 })
cm:snap(160, 120, 2000, 1000, 1)
check(approx(cm.x, 160 + 24 - 160) and approx(cm.y, 0), "camara snap con look-ahead")
local cm0 = Camera.new(320, 240, { lookahead = 24 })
cm0:snap(50, 120, 2000, 1000, -1)
check(cm0.x == 0, "camara clamp al borde izquierdo")
cm0:snap(1950, 1000, 2000, 1000, 1)
check(approx(cm0.x, 2000 - 320) and approx(cm0.y, 1000 - 240), "camara clamp derecha/inferior")
local c1 = Camera.new(320, 240, { lookahead = 24 })
c1:snap(1000, 500, 4000, 2000, 1)
local c2 = Camera.new(320, 240, { lookahead = 24 })
c2:snap(1000, 500, 4000, 2000, -1)
check(c1.x > c2.x, "camara look-ahead segun direccion")
local c3 = Camera.new(320, 240)
c3:snap(1000, 500, 4000, 2000, 1)
for i = 1, 120 do c3:update(1 / 60, 1600, 900, 1, 4000, 2000) end
check(math.abs(c3.x - (1600 + 24 - 160)) < 2 and math.abs(c3.y - (900 - 240 * 0.64)) < 2, "camara converge al objetivo")
check(c3.x >= 0 and c3.x <= 4000 - 320 and c3.y >= 0 and c3.y <= 2000 - 240, "camara dentro de limites")
local c4 = Camera.new(320, 240)
c4:snap(500, 400, 4000, 2000, 1)
local x4 = c4.x
c4:update(0, 2000, 1500, 1, 4000, 2000)
c4:update(-1, 2000, 1500, 1, 4000, 2000)
check(c4.x == x4, "camara ignora dt invalido")
local c5 = Camera.new(320, 240, { lookahead = 24, look_k = 4, smooth = 8 })
c5:snap(1000, 500, 4000, 2000, 1)
local xr = c5.x
for i = 1, 60 do c5:update(1 / 60, 1000, 500, -1, 4000, 2000) end
check(c5.x < xr, "camara gira look-ahead suavemente")

-- ===== Escaleras (logica pura + recorrido real por el mapa) =====
local Climb = require("src.climb")
local climb_rows = {
  "............",
  "....HH......",
  "....HH......",
  "....HH......",
  "....HH......",
  "....HH......",
  "....HH......",
  "....HH......",
  "....##......",
  "....##......",
}
local function climb_query(tx, ty)
  if ty < 0 or ty >= #climb_rows then return "#" end
  local row = climb_rows[ty + 1]
  if tx < 0 or tx >= #row then return "#" end
  return row:sub(tx + 1, tx + 1)
end
local cb = { x = 74, y = 8 * 16 - 18, w = 12, h = 18, vx = 0, vy = 0, on_ground = true }
check(Climb.overlaps(climb_query, cb, 16), "cuerpo en suelo solapa escalera N")
check(Climb.up_entry(climb_query, cb, 16), "up_entry en escalera N")
check(not Climb.down_entry(climb_query, cb, 16), "down_entry falso sobre suelo solido")
check(Climb.ladder_center(climb_query, cb, 16) == 80, "ladder_center en el centro del hueco")
local top_map = {
  "............",
  "............",
  "....hh......",
  "............",
}
local function top_query(tx, ty)
  if ty < 0 or ty >= #top_map then return "#" end
  local row = top_map[ty + 1]
  if tx < 0 or tx >= #row then return "#" end
  return row:sub(tx + 1, tx + 1)
end
local tb = { x = 74, y = 15, w = 12, h = 18 } -- pies en y=33, dentro de fila 2
check(Climb.top_of_ladder(top_query, tb, 16) == true and tb.y == 2 * 16 - 18, "top_of_ladder ajusta al borde superior")
local tb_mid = { x = 74, y = 2 * 16 - 18 + 20, w = 12, h = 18 }
check(Climb.top_of_ladder(climb_query, tb_mid, 16) == false, "top_of_ladder falso en medio del tramo")
local tb_air = { x = 74, y = 10, w = 12, h = 18 }
check(Climb.top_of_ladder(climb_query, tb_air, 16) == false, "top_of_ladder falso en el aire")
local s_map = {
  "............",
  "............",
  "....hh......",
  "....##......",
  "....##......",
}
local function s_query(tx, ty)
  if ty < 0 or ty >= #s_map then return "#" end
  local row = s_map[ty + 1]
  if tx < 0 or tx >= #row then return "#" end
  return row:sub(tx + 1, tx + 1)
end
local sb = { x = 74, y = 2 * 16 - 18, w = 12, h = 18, on_ground = true }
check(Climb.down_entry(s_query, sb, 16), "down_entry sobre boca S")
check(Climb.up_entry(s_query, sb, 16), "up_entry sobre boca S")

-- Recorrido vertical real sobre un nivel ensamblado
local vc_level, vc_conn = nil, nil
for seed = 1, 60 do
  local lv = Assembler.assemble(seed)
  for _, c in ipairs(lv.connections) do
    if c.axis == "v" then vc_level, vc_conn = lv, c break end
  end
  if vc_conn then break end
end
check(vc_conn ~= nil, "hay conexion vertical en alguna semilla")
if vc_conn then
  local top = vc_level.nodes[vc_conn.a]
  local bottom = vc_level.nodes[vc_conn.b]
  local function grid_query(tx, ty)
    if tx < 0 or ty < 0 or tx >= vc_level.w or ty >= vc_level.h then return "#" end
    return vc_level.grid.rows[ty + 1]:sub(tx + 1, tx + 1)
  end
  local center = vc_conn.x0 * 16 + 16
  local top_floor = (top.y + top.h - 2) * 16
  local bot_floor = (bottom.y + bottom.h - 2) * 16
  local body = { x = center - 6, y = top_floor - 18, w = 12, h = 18, vx = 0, vy = 0, on_ground = true }
  check(Climb.down_entry(grid_query, body, 16), "boca S del mapa permite bajar")
  check(math.abs(Climb.ladder_center(grid_query, body, 16) - center) < 0.01, "centro de escalera del mapa alineado")
  body.climbing = true
  body.on_ground = false
  local landed = false
  for i = 1, 900 do
    body.vy = Climb.SPEED
    body.vx = 0
    Physics.move(body, 1 / 60, 16, grid_query)
    if body.on_ground then body.climbing = false; landed = true; break end
  end
  check(landed and math.abs(body.y + body.h - bot_floor) < 0.05, "trepar hacia abajo aterriza en el suelo inferior")
  check(math.abs((body.x + body.w / 2) - center) <= 0.01, "trepar mantiene la columna")
  local body2 = { x = center - 6, y = bot_floor - 18, w = 12, h = 18, vx = 0, vy = 0, on_ground = true, climbing = false }
  check(Climb.up_entry(grid_query, body2, 16), "escalera N del mapa permite subir")
  body2.climbing = true
  body2.on_ground = false
  local arrived = false
  for i = 1, 900 do
    body2.vy = -Climb.SPEED
    body2.vx = 0
    Physics.move(body2, 1 / 60, 16, grid_query)
    if Climb.top_of_ladder(grid_query, body2, 16) then
      body2.climbing = false
      body2.on_ground = true
      body2.vy = 0
      arrived = true
      break
    end
  end
  check(arrived and math.abs(body2.y + body2.h - top_floor) < 0.05, "trepar hacia arriba sale al suelo superior")
  body2.climbing = false
  for i = 1, 20 do
    body2.vy = math.min(320, body2.vy + 700 / 60)
    Physics.move(body2, 1 / 60, 16, grid_query)
  end
  check(math.abs(body2.y + body2.h - top_floor) < 0.05 and body2.on_ground == true, "se sostiene en la boca S tras salir")
  -- No se puede salir de la sala superior por la boca si se sella: la celda H se vuelve solida
  local sealed = function(tx, ty)
    if ty == top.y + top.h - 1 and (tx == vc_conn.x0 or tx == vc_conn.x0 + 1) then return "#" end
    return grid_query(tx, ty)
  end
  local body3 = { x = center - 6, y = top_floor - 18, w = 12, h = 18, vx = 0, vy = 0, on_ground = true, climbing = true }
  local max_feet = 0
  for i = 1, 120 do
    body3.vy = Climb.SPEED
    Physics.move(body3, 1 / 60, 16, sealed)
    max_feet = math.max(max_feet, body3.y + body3.h)
  end
  check(max_feet <= top_floor + 16.01, "puerta sellada bloquea la escalera")
end

-- ===== Navegacion (rutas entre salas) =====
local Nav = require("src.nav")
for seed = 1, 20 do
  local lv = Assembler.assemble(seed)
  for _, id in ipairs(Graph.order) do
    local path = Nav.path(lv, Graph.START, id)
    check(path ~= nil, "ruta a " .. id .. " seed " .. seed)
    if path then
      if id == Graph.START then
        check(#path == 0, "ruta trivial start seed " .. seed)
      else
        local cur = Graph.START
        local visited = { [cur] = true }
        local ok = true
        for _, ci in ipairs(path) do
          local c = lv.connections[ci]
          local other = (c.a == cur) and c.b or c.a
          if other == cur or visited[other] then ok = false end
          visited[other] = true
          cur = other
        end
        check(ok and cur == id, "ruta valida a " .. id .. " seed " .. seed)
      end
    end
  end
  local trivial = Nav.path(lv, "salida", "salida")
  check(trivial ~= nil and #trivial == 0, "ruta trivial salida")
  check(Nav.path(lv, "salida", "inexistente") == nil, "ruta a sala inexistente nil")
  local done = {}
  local order = { "especial", "elite", "forja_media", "salida" }
  local target, ci = Nav.choose_target(lv, Graph.START, order, done)
  check(target == "especial" and ci ~= nil, "objetivo inicial especial")
  done.especial = true
  target, ci = Nav.choose_target(lv, Graph.START, order, done)
  check(target == "elite" and ci ~= nil, "objetivo siguiente elite")
  done.elite = true
  target = Nav.choose_target(lv, Graph.START, order, done)
  check(target == "forja_media", "objetivo siguiente forja media")
  done.forja_media = true
  target = Nav.choose_target(lv, Graph.START, order, done)
  check(target == "salida", "objetivo final salida")
  done.salida = true
  target = Nav.choose_target(lv, Graph.START, order, done)
  check(target == nil, "sin objetivos pendientes")
end

-- ===== Economy =====
local p = Economy.default_profile()
check(p.frag_banco == 0 and p.upg_vida == 0, "perfil por defecto")
local st = Economy.player_stats(p)
check(st.max_hp == 10 and st.dmg == 1 and not st.has_ability and not st.has_ward, "stats base")
p.upg_vida, p.upg_garras, p.upg_aullido, p.upg_amuleto = 2, 2, 1, 1
st = Economy.player_stats(p)
check(st.max_hp == 14 and st.dmg == 3 and st.has_ability and st.has_ward, "stats con mejoras")

local us = Economy.upgrade_status({ frag_banco = 0, upg_vida = 0 }, "vida")
check(us.cost == 10 and us.affordable == false and us.maxed == false, "estado mejora vida lvl 0")
local prof = { frag_banco = 35, upg_vida = 0, upg_garras = 0, upg_aullido = 0, upg_amuleto = 0 }
local ok, err = Economy.buy_upgrade(prof, "vida")
check(ok == true and prof.frag_banco == 25 and prof.upg_vida == 1, "compra mejora vida")
check(Economy.buy_upgrade(prof, "vida") == true and prof.frag_banco == 5 and prof.upg_vida == 2, "segunda mejora vida sube de precio")
ok, err = Economy.buy_upgrade(prof, "vida")
check(ok == false and err == "fragmentos insuficientes" and prof.upg_vida == 2, "mejora sin fragmentos")
local prof_max = { frag_banco = 1000, upg_vida = 5, upg_garras = 4, upg_aullido = 1, upg_amuleto = 1 }
check(Economy.buy_upgrade(prof_max, "vida") == false, "vida al maximo")
check(Economy.buy_upgrade(prof_max, "aullido") == false, "aullido al maximo")
check(Economy.upgrade_status(prof_max, "vida").maxed == true, "estado maxed")
check(Economy.buy_upgrade(prof, "inventada") == false, "mejora inexistente")

local function loss(n, frac) local lost, kept = Economy.loss_on_death(n, frac); return lost, kept end
check(select(1, loss(0)) == 0 and select(2, loss(0)) == 0, "muerte 0: 0/0")
check(select(1, loss(1)) == 0 and select(2, loss(1)) == 1, "muerte 1: 0/1 (redondeo a favor)")
check(select(1, loss(2)) == 1 and select(2, loss(2)) == 1, "muerte 2: 1/1")
check(select(1, loss(16)) == 8 and select(2, loss(16)) == 8, "muerte 16: 8/8")
check(select(1, loss(21)) == 10 and select(2, loss(21)) == 11, "muerte 21: 10/11")
check(select(1, loss(100)) == 50 and select(2, loss(100)) == 50, "muerte 100: 50/50")
check(select(1, loss(21, 0.25)) == 5 and select(2, loss(21, 0.25)) == 16, "muerte 25%: 5/16")
check(select(1, loss(21, 0)) == 0 and select(2, loss(21, 0)) == 21, "muerte fractional 0")
check(select(1, loss(21, 1)) == 21 and select(2, loss(21, 1)) == 0, "muerte fractional 1")
check(select(1, loss(-5)) == 0 and select(2, loss(-5)) == 0, "muerte negativo fail-closed")
check(select(1, loss(21, 0 / 0)) == 10, "muerte frac NaN usa 0.5")
check(approx(Economy.loss_fraction({ reduccion_perdida = 0.1 }), 0.4), "loss_fraction con reduccion")
check(Economy.loss_fraction({}) == 0.5, "loss_fraction base")
check(Economy.loss_fraction({ reduccion_perdida = 0.9 }) == 0, "loss_fraction clamp 0")

local run_e = { frag_run = 30 }
local okb, eff, amount = Economy.buy_run_item(run_e, "venda")
check(okb and eff == "heal" and run_e.frag_run == 22, "compra venda")
okb, eff, amount = Economy.buy_run_item(run_e, "unguento")
check(okb and eff == "dmg_mult" and approx(amount, 0.25) and run_e.frag_run == 12, "compra unguento")
okb, eff, amount = Economy.buy_run_item(run_e, "talisman")
check(okb and eff == "shield" and run_e.frag_run == 6, "compra talisman")
local fail_buy = Economy.buy_run_item(run_e, "venda")
check(fail_buy == false and run_e.frag_run == 6, "compra sin fragmentos")
check(Economy.buy_run_item(run_e, "inventado") == false and run_e.frag_run == 6, "objeto inexistente")

-- ===== Run: muerte / victoria =====
local profile = { frag_banco = 100, upg_vida = 0, upg_garras = 0, upg_aullido = 0, upg_amuleto = 0 }
local run = Run.new(7)
run.frag_run = 21
local lost, kept = Run.on_death(run, profile)
check(lost == 10 and kept == 11, "run muerte: pierde 10, conserva 11")
check(profile.frag_banco == 111 and run.frag_run == 0, "run muerte: banco previo intacto + 11")
run.frag_run = 21
Run.add_fragments(run, 0)
local banked = Run.on_victory(run, profile)
check(banked == 21 and profile.frag_banco == 132 and run.frag_run == 0, "run victoria: banca 100%")
-- Muerte con banco a 0 y fragmentos impares
local p2 = Economy.default_profile()
local run2 = Run.new(8)
run2.frag_run = 1
local lost2, kept2 = Run.on_death(run2, p2)
check(lost2 == 0 and kept2 == 1 and p2.frag_banco == 1, "run muerte 1 fragmento -> banco 1")

-- ===== Save de perfil =====
local stub = stub_save({
  frag_banco = 42.9, upg_vida = 9, upg_garras = -3, upg_aullido = 1, upg_amuleto = "x",
})
local loaded = Economy.profile_from_saved(stub)
check(loaded.frag_banco == 42, "carga banco entero")
check(loaded.upg_vida == 5, "carga vida clampeada al maximo")
check(loaded.upg_garras == 0, "carga garras negativa -> 0")
check(loaded.upg_aullido == 1 and loaded.upg_amuleto == 0, "carga desbloqueos")
local stub2 = stub_save({})
Economy.profile_to_saved(stub2, { frag_banco = 17, upg_vida = 3, upg_garras = 2, upg_aullido = 1, upg_amuleto = 0 })
local reloaded = Economy.profile_from_saved(stub2)
check(reloaded.frag_banco == 17 and reloaded.upg_vida == 3 and reloaded.upg_garras == 2
  and reloaded.upg_aullido == 1 and reloaded.upg_amuleto == 0, "roundtrip de perfil en save")
check(Economy.profile_from_saved(nil).frag_banco == 0, "perfil sin save")

-- ===== Enemies =====
check(Enemies.spec("aldeano").w == 12 and Enemies.spec("mastin").w == 14 and Enemies.spec("fantasma").w == 14, "specs de enemigos")
local function world(player, rng, width)
  local w = {
    player = player, ts = 16, query = floor_query, width = width or 20,
    floor_y = 13 * 16, rng = rng, orbs = {},
  }
  w.on_orb = function(x, y, vx, vy)
    w.orbs[#w.orbs + 1] = { x = x, y = y, vx = vx, vy = vy }
  end
  return w
end
local target = { x = 70, y = 194, w = 10, h = 14 }

-- Aldeano: idle -> windup -> attack con hitbox
local al = Enemies.new("aldeano", 44, 194)
local wr = world(target, Rng.new(1))
local saw_windup, saw_attack, saw_rect = false, false, false
for i = 1, 240 do
  Enemies.update(al, 1 / 60, wr)
  if al.state == "windup" then saw_windup = true end
  if al.state == "attack" then
    saw_attack = true
    if Enemies.attack_rect(al) then saw_rect = true end
  end
end
check(saw_windup, "aldeano entra en windup")
check(saw_attack and saw_rect, "aldeano ataca con hitbox")
check(Enemies.attack_rect(al) == nil or al.state == "attack", "aldeano hitbox solo al atacar")

-- Parry/aturdimiento cancela el ataque
local al2 = Enemies.new("aldeano", 44, 194)
al2.state = "windup"; al2.timer = 0.1
Enemies.stagger(al2, 0.9)
check(al2.state == "idle" and al2.stagger == 0.9 and al2.cooldown >= 0.35, "stagger cancela windup")
for i = 1, 20 do Enemies.update(al2, 1 / 60, wr) end
check(al2.state == "idle" and al2.stagger > 0.5, "aturdido no reanuda ataque")

-- Mastin: windup -> lunge a 150 px/s
local ma = Enemies.new("mastin", 20, 198)
local wp = { x = 70, y = 194, w = 10, h = 14 }
local wm = world(wp, Rng.new(2))
local saw_lunge, lunge_speed = false, 0
for i = 1, 120 do
  Enemies.update(ma, 1 / 60, wm)
  if ma.state == "lunge" then
    saw_lunge = true
    lunge_speed = math.abs(ma.vx)
    if not Enemies.attack_rect(ma) then saw_lunge = false end
    break
  end
end
check(saw_lunge and approx(lunge_speed, 150), "mastin embiste a 150 px/s")
check(ma.y == 13 * 16 - 10, "mastin sobre el suelo")

-- Fantasma: dispara orbes, fase 2 mas agresiva, aturdible
local fa = Enemies.new("fantasma", 100, 100)
local wf = world({ x = 150, y = 194, w = 10, h = 14 }, Rng.new(3))
for i = 1, 180 do Enemies.update(fa, 1 / 60, wf) end
check(#wf.orbs >= 1, "fantasma dispara orbes")
local orb_ok = true
for _, o in ipairs(wf.orbs) do
  local speed = math.sqrt(o.vx * o.vx + o.vy * o.vy)
  if not approx(speed, Enemies.spec("fantasma").orb_speed, 0.01) then orb_ok = false end
end
check(orb_ok, "orbes a velocidad de spec")
check(fa.x >= 8 and fa.x <= 20 * 16 - 14 - 8 and fa.y >= 24 and fa.y <= 208 - 18 - 2, "fantasma dentro de limites")

local fb = Enemies.new("fantasma", 100, 100)
check(Enemies.damage(fb, 1, 0) == false and fb.enraged == false, "fantasma no se enfurece a hp alto")
Enemies.damage(fb, 1, 0)
Enemies.damage(fb, 1, 0)
check(fb.hp == 5 and fb.enraged == false, "fantasma hp 5 sigue en fase 1")
check(Enemies.damage(fb, 1, 0) == false and fb.enraged == true and fb.phase == 2, "fantasma fase 2 al 50%")
check(fb.hp == 4 and fb.hurt == 0.12, "dano y flash")
local wf2 = world({ x = 150, y = 194, w = 10, h = 14 }, Rng.new(4))
local max_per_frame = 0
for i = 1, 240 do
  local before = #wf2.orbs
  Enemies.update(fb, 1 / 60, wf2)
  local spawned = #wf2.orbs - before
  if spawned > max_per_frame then max_per_frame = spawned end
end
check(max_per_frame >= 3, "fantasma fase 2 dispara 3 orbes")
for i = 1, 12 do
  if fb.hp > 0 then Enemies.damage(fb, 1, 0) end
end
check(fb.hp <= 0, "fantasma muere a 0 hp")
check(Enemies.damage(fb, 1, 0) == true, "dano a muerto devuelve true")

local fc = Enemies.new("fantasma", 100, 100)
Enemies.stagger(fc, 0.5)
local fx, fy = fc.x, fc.y
local wf3 = world({ x = 150, y = 194, w = 10, h = 14 }, Rng.new(5))
Enemies.update(fc, 0.2, wf3)
check(fc.x == fx and fc.y == fy and fc.stagger < 0.5, "fantasma aturdido no se mueve")

-- ===== Sprint (doble pulsacion + mantener) y doble salto =====
local Sprint = require("src.sprint")
local Jump = require("src.jump")
local sp = Sprint.new(0.28)
local dt = 1 / 60
local function feed(move, frames, new_press)
  local run = false
  for i = 1, frames do
    run = sp:update(move, dt, i == 1 and new_press or false)
  end
  return run
end
check(feed(1, 1, true) == false, "sprint: una pulsacion camina")
check(feed(1, 10, false) == false, "sprint: mantener una vez camina")
check(feed(0, 2, false) == false, "sprint: soltar cancela")
-- segunda pulsacion dentro de la ventana (0.28s): 1+10+2 frames = ~0.22s
check(feed(1, 1, true) == true, "sprint: doble pulsacion dentro de ventana corre")
local held = true
for i = 1, 60 do
  if not sp:update(1, dt, false) then held = false end
end
check(held, "sprint: mantener tras doble pulsacion sigue corriendo")
check(sp:update(-1, dt, true) == false, "sprint: cambiar de direccion vuelve a caminar")
check(sp:update(0, dt, false) == false, "sprint: soltar detiene la carrera")
-- doble pulsacion demasiado lenta (0.4s > 0.28s)
local sp2 = Sprint.new(0.28)
check(sp2:update(1, dt, true) == false, "sprint2: primera pulsacion")
for i = 1, 24 do sp2:update(0, dt, false) end
check(sp2:update(1, dt, true) == false, "sprint2: segunda pulsacion tardia no corre")
-- doble pulsacion en direcciones distintas no corre
local sp3 = Sprint.new(0.28)
check(sp3:update(1, dt, true) == false, "sprint3: derecha")
check(sp3:update(0, dt, false) == false, "sprint3: suelta")
check(sp3:update(-1, dt, true) == false, "sprint3: izquierda distinta no corre")
-- mantener sin nueva pulsacion mantiene la carrera; cancelar la corta
local sp4 = Sprint.new(0.28)
sp4:update(1, dt, true)
sp4:update(0, dt, false)
check(sp4:update(1, dt, true) == true, "sprint4: doble pulsacion")
for i = 1, 120 do sp4:update(1, dt, false) end
check(sp4.running == true, "sprint4: sigue corriendo mientras mantiene")
sp4:cancel()
check(sp4.running == false, "sprint4: cancelar corta la carrera")
check(sp4:update(1, dt, false) == false, "sprint4: tras cancelar no reanuda sin doble pulsacion")
-- reset limpia todo
sp4:reset()
check(sp4.running == false and sp4.last_dir == 0 and sp4.last_tap == -100, "sprint: reset completo")

-- Doble salto
local pj = { vy = 0, jumps_used = 0 }
check(Jump.try(pj, true, -250) == "jump" and pj.jumps_used == 1 and pj.vy == -250, "salto: primer salto desde suelo")
check(Jump.try(pj, false, -250) == "double" and pj.jumps_used == 2 and approx(pj.vy, -230), "salto: doble salto en el aire")
check(Jump.try(pj, false, -250) == nil and pj.jumps_used == 2, "salto: sin tercer salto")
Jump.reset_on_ground(pj)
check(pj.jumps_used == 0, "salto: tocar suelo recupera saltos")
check(Jump.try(pj, true, -250) == "jump" and pj.jumps_used == 1, "salto: vuelve a saltar tras aterrizar")
-- caer de una plataforma sin haber saltado: se permite un salto en el aire
local pj2 = { vy = 0, jumps_used = 0 }
check(Jump.try(pj2, false, -250) == "double" and pj2.jumps_used == 2, "salto: salto aereo tras caer de borde")
check(Jump.try(pj2, false, -250) == nil, "salto: tras salto aereo no hay otro")
-- doble salto encadenado a los 2 frames de nuevo reset
local pj3 = { vy = 100, jumps_used = 0 }
pj3.jumps_used = 1
check(Jump.try(pj3, false, -250) == "double", "salto: doble salto con jumps_used=1")

-- ===== Combo de 3 garrazos =====
local Combo = require("src.combo")
check(#Combo.STEPS == 3, "combo: 3 pasos")
check(Combo.STEPS[1].id == "left" and Combo.STEPS[2].id == "right" and Combo.STEPS[3].id == "heavy", "combo: orden izq/der/pesado")
check(Combo.STEPS[1].damage_mult == 1 and Combo.STEPS[2].damage_mult == 1 and Combo.STEPS[3].damage_mult == 2, "combo: dano 1/1/2")
check(approx(Combo.STEPS[1].duration, 0.24) and approx(Combo.STEPS[2].duration, 0.24) and approx(Combo.STEPS[3].duration, 0.46), "combo: duraciones 0.24/0.24/0.46")
check(Combo.STEPS[3].reach > Combo.STEPS[1].reach and Combo.STEPS[3].lunge > Combo.STEPS[1].lunge, "combo: pesado con mas alcance y avance")
check(Combo.STEPS[3].stagger > 0 and Combo.STEPS[1].stagger == 0, "combo: pesado aturde")
check(Combo.STEPS[1].reach == 24 and Combo.STEPS[1].height == 10 and Combo.STEPS[1].lunge == 5, "combo: hitbox ligero 24x10, avance 5")
check(Combo.STEPS[2].reach == 24 and Combo.STEPS[2].height == 10 and Combo.STEPS[2].lunge == 5, "combo: hitbox ligero opuesto 24x10")
check(Combo.STEPS[3].reach == 30 and Combo.STEPS[3].height == 13 and Combo.STEPS[3].lunge == 11, "combo: hitbox pesado 30x13, avance 11")
check(Combo.STEPS[1].vfx == "light_up" and Combo.STEPS[2].vfx == "light_down" and Combo.STEPS[3].vfx == "heavy", "combo: vfx por paso")

local cdt = 1 / 60
-- Toque unico: paso 1, termina, entra en gracia y el siguiente toque enlaza al 2
local cb = Combo.new()
check(cb:update(cdt, true) == 1 and cb.step == 1, "combo: primer toque arranca paso 1")
local started_steps = {}
for i = 1, 16 do
  local s = cb:update(cdt, false)
  if s then started_steps[#started_steps + 1] = s end
end
check(cb.step == 0 and cb.grace > 0 and cb.next_step == 2, "combo: toque unico termina y abre gracia hacia paso 2")
check(#started_steps == 0, "combo: sin mantener no encadena solo")
check(cb:update(cdt, true) == 2 and cb.step == 2, "combo: toque dentro de gracia enlaza paso 2")
-- Dejar expirar la gracia tras un ligero: vuelve al paso 1
cb:reset()
cb:update(cdt, true)
for i = 1, 16 do cb:update(cdt, false) end
check(cb.grace > 0, "combo: gracia abierta tras ligero")
for i = 1, 24 do cb:update(cdt, false) end
check(cb.grace == 0 and cb.next_step == 0, "combo: gracia expira")
check(cb:update(cdt, true) == 1, "combo: tras expirar vuelve al paso 1")

-- Mantener X: encadena 1 -> 2 -> 3 -> 1 automaticamente
local ch = Combo.new()
local seq = {}
local log = {}
for i = 1, 130 do
  local s = ch:update(cdt, true)
  if s then log[#log + 1] = { frame = i, step = s } end
end
check(#log >= 4, "combo: mantener encadena varios pasos (" .. #log .. ")")
check(log[1].step == 1 and log[1].frame == 1, "combo: mantener arranca en paso 1 frame 1")
check(log[2].step == 2, "combo: mantener sigue con paso 2")
check(log[3].step == 3, "combo: mantener sigue con paso 3")
check(log[4].step == 1, "combo: tras pesado reinicia a paso 1")
check(log[2].frame - log[1].frame == 14 or log[2].frame - log[1].frame == 15, "combo: paso 1 dura ~0.24s (" .. (log[2].frame - log[1].frame) .. " frames)")
check(log[3].frame - log[2].frame == 14 or log[3].frame - log[2].frame == 15, "combo: paso 2 dura ~0.24s")
check(log[4].frame - log[3].frame == 27 or log[4].frame - log[3].frame == 28, "combo: pesado dura ~0.46s (" .. (log[4].frame - log[3].frame) .. " frames)")

-- Pulsar durante un ataque queda en buffer y enlaza al terminar
local cbuf = Combo.new()
cbuf:update(cdt, true)
for i = 1, 5 do cbuf:update(cdt, false) end
check(cbuf.buffered == false, "combo: sin pulsar no hay buffer")
cbuf:update(cdt, true)
check(cbuf.buffered == true, "combo: pulsar durante ataque llena buffer")
local buf_step = nil
for i = 1, 20 do
  local s = cbuf:update(cdt, false)
  if s then buf_step = s break end
end
check(buf_step == 2 and cbuf.step == 2, "combo: buffer enlaza al paso 2 al terminar")

-- Ventana activa del paso 1: 0.05..0.13
local ca = Combo.new()
ca:update(0.001, true)
local act_ok = true
for i = 1, 20 do
  ca:update(cdt, false)
  if ca.elapsed >= 0.05 and ca.elapsed < 0.13 then
    if not ca:is_active() then act_ok = false end
  else
    if ca:is_active() then act_ok = false end
  end
end
check(act_ok, "combo: ventana activa coherente")

-- Pesado sin buffer: no deja gracia; el siguiente toque empieza en 1
local cheavy = Combo.new()
cheavy:update(cdt, true)
for i = 1, 13 do cheavy:update(cdt, false) end
cheavy:update(cdt, true) -- buffer durante el paso 1
for i = 1, 12 do cheavy:update(cdt, false) end
-- ya deberia estar en paso 2; forzar paso 3 con dos toques en gracia seria largo:
cheavy:start(3)
for i = 1, 30 do cheavy:update(cdt, false) end
check(cheavy.step == 0 and cheavy.grace == 0, "combo: pesado sin buffer no deja gracia")
check(cheavy:update(cdt, true) == 1, "combo: tras pesado el toque reinicia en paso 1")

-- Giro: bloqueado en viento+activo, permitido en recuperacion y en reposo
local cf = Combo.new()
check(cf:allows_turn() == true and cf:locks_facing() == false, "giro: en reposo se puede girar")
cf:update(cdt, true)
check(cf:locks_facing() == true and cf:allows_turn() == false, "giro: viento bloquea el giro")
for i = 1, 5 do cf:update(cdt, false) end
check(approx(cf.elapsed, 5 / 60, 1e-6) and cf:is_active(), "giro: dentro de ventana activa")
check(cf:locks_facing() == true and cf:allows_turn() == false, "giro: activo bloquea el giro")
for i = 1, 4 do cf:update(cdt, false) end
check(approx(cf.elapsed, 9 / 60, 1e-6) and not cf:is_active(), "giro: dentro de recuperacion")
check(cf:locks_facing() == false and cf:allows_turn() == true, "giro: recuperacion permite girar")
-- pesado: bloqueado hasta 0.26s (viento 0.14 + activo 0.12), recuperacion despues
local cfh = Combo.new()
cfh:start(3)
for i = 1, 12 do cfh:update(cdt, false) end
check(cfh:locks_facing() == true, "giro: pesado bloquea en viento")
for i = 1, 12 do cfh:update(cdt, false) end
check(cfh.elapsed > 0.26 and cfh:locks_facing() == false and cfh:allows_turn() == true, "giro: pesado permite girar en recuperacion")

-- cancel/reset
local cc = Combo.new()
cc:update(cdt, true)
for i = 1, 5 do cc:update(cdt, false) end
cc:cancel()
check(cc.step == 0 and cc.grace == 0 and cc.buffered == false, "combo: cancel limpia estado")

-- ===== Hoja de VFX de zarpazos =====
local CV = require("src.claw_vfx_frames")
check(CV.image == "assets/claw_vfx.png", "claw vfx: imagen en assets")
local cv_ok = true
local cv_rects = {}
for _, name in ipairs({ "light_up", "light_down", "heavy" }) do
  local a = CV.animations[name]
  if not a or type(a.offset_x) ~= "number" or type(a.offset_y) ~= "number" then cv_ok = false end
  if a then
    for _, fr in ipairs(a.frames) do
      if fr[1] < 0 or fr[2] < 0 or fr[3] <= 0 or fr[4] <= 0
        or fr[1] + fr[3] > CV.sheet_w or fr[2] + fr[4] > CV.sheet_h then cv_ok = false end
      local key = table.concat(fr, ",")
      if cv_rects[key] then cv_ok = false end
      cv_rects[key] = true
    end
  end
end
check(cv_ok, "claw vfx: animaciones, offsets y rects dentro de la hoja")
check(#CV.animations.light_up.frames == 2 and #CV.animations.light_down.frames == 2, "claw vfx: ligeros con 2 frames")
check(#CV.animations.heavy.frames == 3, "claw vfx: pesado con 3 frames")
check(CV.animations.light_up.frames[1][3] == 30 and CV.animations.light_up.frames[1][4] == 21, "claw vfx: ligero 30x21")
check(CV.animations.heavy.frames[1][3] == 46 and CV.animations.heavy.frames[1][4] == 32, "claw vfx: pesado 46x32")
check(CV.animations.light_up.frames[1][3] < CV.animations.heavy.frames[1][3], "claw vfx: pesado mas grande que ligero")
check(CV.sheet_w == 264 and CV.sheet_h == 32, "claw vfx: hoja 264x32")

-- ===== Hoja de sprites del hombre lobo =====
local WF = require("src.werewolf_frames")
check(WF.image == "assets/werewolf.png", "werewolf: imagen en assets")
check(WF.cell_w == 48 and WF.cell_h == 32, "werewolf: celda 48x32")
check(WF.origin_x == 24 and WF.origin_y == 32, "werewolf: pivote pies (24,32)")
check(WF.cols * WF.rows >= 48, "werewolf: hoja con sitio para 48 frames")
local expected_frames = {
  idle = 4, run = 6, jump = 2, attack_left = 4, attack_right = 4, attack_heavy = 5,
  roll = 6, getup = 3, parry = 2, hurt = 2, death = 5, cast_howl = 3, cast_ward = 2,
}
local seen_frames, total_frames = {}, 0
local wf_ok = true
for name, count in pairs(expected_frames) do
  local a = WF.animations[name]
  if not a then
    wf_ok = false
  else
    check(#a.frames == count, "werewolf: " .. name .. " con " .. count .. " frames")
    check(type(a.fps) == "number" and a.fps > 0, "werewolf: fps de " .. name)
    check(type(a.loop) == "boolean", "werewolf: loop de " .. name)
    for _, fi in ipairs(a.frames) do
      if fi < 1 or fi > WF.cols * WF.rows then wf_ok = false end
      seen_frames[fi] = true
    end
  end
end
check(wf_ok, "werewolf: animaciones requeridas presentes")
for fi in pairs(seen_frames) do total_frames = total_frames + 1 end
check(total_frames == 48, "werewolf: 48 frames unicos en la hoja (" .. total_frames .. ")")
for _, name in ipairs({ "idle", "run", "roll" }) do
  check(WF.animations[name].loop == true, "werewolf: " .. name .. " en bucle")
end
for _, name in ipairs({ "getup", "attack_left", "attack_right", "attack_heavy", "parry", "hurt", "death", "cast_howl", "cast_ward" }) do
  check(WF.animations[name].loop == false, "werewolf: " .. name .. " no en bucle")
end

print(string.format("Counter Souls: %d tests OK, %d fallos", passed, failed))
if failed > 0 then os.exit(1) end
