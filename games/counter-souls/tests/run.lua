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
local valid_chars = { ["#"] = true, ["="] = true, ["^"] = true, ["."] = true }
local ids = {}
local count_kind_sig = {}
for _, p in ipairs(Pieces.list) do
  local tag = p.id
  check(not ids[p.id], "pieza id unico: " .. tag)
  ids[p.id] = true
  check(p.w == 20 and p.h == 15, tag .. ": 20x15")
  check(#p.rows == p.h, tag .. ": 15 filas")
  local rows_ok = true
  for y = 1, #p.rows do
    if #p.rows[y] ~= p.w then rows_ok = false end
    for x = 1, #p.rows[y] do
      if not valid_chars[p.rows[y]:sub(x, x)] then rows_ok = false end
    end
  end
  check(rows_ok, tag .. ": filas de 20 con caracteres validos")
  -- Techo y suelo
  check(p.rows[1] == string.rep("#", p.w), tag .. ": techo solido")
  check(p.rows[14] == string.rep("#", p.w) and p.rows[15] == string.rep("#", p.w), tag .. ": suelo solido")
  -- Puertas: hueco de 2 tiles de ancho en el muro y fila de suelo bajo la puerta
  local w_doors, e_doors = 0, 0
  for _, door in ipairs(p.doors) do
    check((door.side == "W" or door.side == "E") and door.at >= 7 and door.at <= 11, tag .. ": puerta valida")
    if door.side == "W" then w_doors = w_doors + 1 else e_doors = e_doors + 1 end
    local c1 = (door.side == "W") and 1 or p.w - 1
    local c2 = c1 + 1
    for row = door.at + 1, door.at + 2 do
      check(p.rows[row]:sub(c1, c2) == "..", tag .. ": hueco de puerta abierto (2 tiles)")
    end
    local floor_col = (door.side == "W") and 1 or p.w
    if door.at == 7 then
      check(p.rows[door.at + 3]:sub(c1, c2) == "==", tag .. ": plataforma bajo puerta alta")
      check(p.rows[10]:sub(p.w - 1, p.w) == "==", tag .. ": plataforma alcanza el muro")
    else
      check(p.rows[door.at + 3]:sub(floor_col, floor_col) == "#", tag .. ": suelo bajo puerta")
    end
  end
  check(w_doors <= 1 and e_doors <= 2, tag .. ": maximo de puertas por lado")
  -- Muros exteriores cerrados fuera de las puertas; el segundo tile del hueco debe estar abierto.
  local wall_ok = true
  for y = 1, p.h do
    local left_open, right_open, right_ledge = false, false, false
    for _, door in ipairs(p.doors) do
      if y == door.at + 1 or y == door.at + 2 then
        if door.side == "W" then left_open = true else right_open = true end
      elseif door.side == "E" and door.at == 7 and y == door.at + 3 then
        right_ledge = true
      end
    end
    local lc = p.rows[y]:sub(1, 1)
    local l2 = p.rows[y]:sub(2, 2)
    local rc = p.rows[y]:sub(p.w, p.w)
    local r2 = p.rows[y]:sub(p.w - 1, p.w - 1)
    if (not left_open and lc ~= "#") or (left_open and (lc ~= "." or l2 ~= ".")) then wall_ok = false end
    if right_ledge then
      if rc ~= "=" then wall_ok = false end
    elseif (not right_open and rc ~= "#") or (right_open and (rc ~= "." or r2 ~= ".")) then
      wall_ok = false
    end
  end
  check(wall_ok, tag .. ": muros coherentes con puertas")
  -- Anclas
  local function anchor_ok(col)
    if type(col) ~= "number" or col < 1 or col > p.w then return false end
    local x = col + 1 -- columna en fila (1-based)
    return p.rows[14]:sub(x, x) == "#" and p.rows[13]:sub(x, x) ~= "#" and p.rows[15]:sub(x, x) == "#"
  end
  local a = p.anchors or {}
  for _, col in ipairs(a.enemy or {}) do
    check(anchor_ok(col), tag .. ": ancla enemigo valida col " .. tostring(col))
  end
  if a.altar then check(anchor_ok(a.altar), tag .. ": ancla altar valida") end
  if a.chest then check(anchor_ok(a.chest), tag .. ": ancla cofre valida") end
  if a.goal then check(anchor_ok(a.goal), tag .. ": ancla meta valida") end
  if p.kind == "forge_start" or p.kind == "forge_mid" then check(a.altar ~= nil, tag .. ": forja con altar") end
  if p.kind == "treasure" then check(a.chest ~= nil, tag .. ": tesoro con cofre") end
  if p.kind == "exit" then check(a.goal ~= nil, tag .. ": salida con meta") end
  if p.kind == "combat" then check(#(a.enemy or {}) >= 4, tag .. ": >=4 anclas de enemigo") end
  for _, col in ipairs(p.torches or {}) do
    check(col >= 1 and col <= p.w - 2, tag .. ": antorcha en rango")
  end
  local key = p.kind .. ":" .. w_doors .. ":" .. e_doors
  count_kind_sig[key] = (count_kind_sig[key] or 0) + 1
end
check(#Pieces.list >= 16, "biblioteca >= 16 piezas")
check((count_kind_sig["forge_start:0:1"] or 0) >= 2, "2+ piezas forja inicial")
check((count_kind_sig["combat:1:1"] or 0) >= 3, "3+ piezas combate W+E")
check((count_kind_sig["combat:1:2"] or 0) >= 3, "3+ piezas combate W+2E")
check((count_kind_sig["elite:1:1"] or 0) >= 2, "2+ piezas elite")
check((count_kind_sig["treasure:1:0"] or 0) >= 2, "2+ piezas tesoro")
check((count_kind_sig["forge_mid:1:1"] or 0) >= 2, "2+ piezas forja media")
check((count_kind_sig["exit:1:0"] or 0) >= 2, "2+ piezas salida")

-- ===== Graph =====
check(#Graph.validate() == 0, "grafo valido")
check(#Graph.order == 9, "grafo 9 nodos")
local r_start = Graph.requirements(Graph.START)
check(r_start.w == 0 and r_start.e == 1 and r_start.incoming == 0, "requisitos forja inicial")
local r_a = Graph.requirements("combate_a")
check(r_a.w == 1 and r_a.e == 2 and r_a.incoming == 1, "requisitos combate_a")
check(Graph.requirements("tesoro").w == 1 and Graph.requirements("tesoro").e == 0, "requisitos tesoro")
check(Graph.requirements("salida").e == 0, "requisitos salida")
check(Graph.nodes.tesoro.dead_end == true, "tesoro dead_end")
check(Graph.nodes.salida.final == true, "salida final")
check(#Graph.parents("forja_media") == 2, "forja media con 2 padres")
local edges = Graph.edges()
check(#edges == 9, "9 aristas")
for _, id in ipairs(Graph.order) do
  check(#Assembler.candidates(id) >= 2, "2+ candidatas para " .. id)
end

-- ===== Assembler =====
local function level_signature(level)
  local parts = {}
  for _, id in ipairs(Graph.order) do parts[#parts + 1] = level.nodes[id].piece end
  return table.concat(parts, ",")
end
local seen_sigs = {}
local sig_count = 0
for seed = 1, 200 do
  local level = Assembler.assemble(seed)
  check(level ~= nil, "ensambla seed " .. seed)
  if level then
    local sig = level_signature(level)
    if not seen_sigs[sig] then seen_sigs[sig] = true; sig_count = sig_count + 1 end
    if seed <= 10 then
      local again = Assembler.assemble(seed)
      check(again and level_signature(again) == sig and again.seed == level.seed, "determinismo seed " .. seed)
    end
    local used, unique = {}, true
    local shape_ok = true
    for _, id in ipairs(Graph.order) do
      local entry = level.nodes[id]
      local node = Graph.nodes[id]
      local piece = entry and Pieces.get(entry.piece)
      if not piece or piece.kind ~= node.kind or not Assembler.fits(piece, Graph.requirements(id)) then
        shape_ok = false
      else
        if used[piece.id] then unique = false end
        used[piece.id] = true
        local e_count, w_count = 0, 0
        for _, d in ipairs(piece.doors) do
          if d.side == "E" then e_count = e_count + 1 else w_count = w_count + 1 end
        end
        local req = Graph.requirements(id)
        if e_count ~= req.e or w_count ~= req.w or #entry.edges ~= #node.out then shape_ok = false end
        for i, edge in ipairs(entry.edges) do
          if edge.target ~= node.out[i] or edge.door ~= i - 1 then shape_ok = false end
        end
      end
    end
    check(shape_ok, "firma y aristas correctas seed " .. seed)
    check(unique, "piezas sin repetir seed " .. seed)
  end
end
check(sig_count >= 10, "variedad de mapas en 20 semillas (" .. sig_count .. ")")
check(Assembler.assemble(2147483646) ~= nil, "semilla grande")
check(Assembler.assemble(0) ~= nil, "semilla cero")

-- ===== Populate / Run =====
for seed = 1, 30 do
  local run = Run.new(seed)
  check(run ~= nil, "run nueva seed " .. seed)
  if run then
    local total_enemies = 0
    for _, id in ipairs(Graph.order) do
      local node = Graph.nodes[id]
      local room = run.rooms[id]
      check(room ~= nil, "poblacion de " .. id)
      if room then
        local fn = room.enemies
        total_enemies = total_enemies + #fn
        if node.kind == "combat" then
          check(#fn == 3, id .. ": 3 enemigos")
          local min_sep = true
          for i = 1, #fn do
            local e = fn[i]
            local spec = Enemies.spec(e.kind)
            check(e.kind == "aldeano" or e.kind == "mastin", id .. ": tipo de enemigo")
            check(e.x >= 16 and e.x + spec.w <= 20 * 16 - 16, id .. ": enemigo en limites")
            check(e.y == 13 * 16 - spec.h, id .. ": enemigo sobre el suelo")
            check((e.x + spec.w / 2) - 16 >= 48, id .. ": enemigo lejos de la entrada")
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
        else
          check(#fn == 0, id .. ": sin enemigos")
        end
        if node.kind == "treasure" then
          check(room.chest ~= nil and room.chest.w == 24, id .. ": cofre presente")
        else
          check(room.chest == nil, id .. ": sin cofre")
        end
        if node.kind == "forge_start" or node.kind == "forge_mid" then
          check(room.altar ~= nil and room.altar.w == 28, id .. ": altar presente")
        else
          check(room.altar == nil, id .. ": sin altar")
        end
        if node.kind == "exit" then
          check(room.goal ~= nil and room.goal.w == 32, id .. ": meta presente")
        else
          check(room.goal == nil, id .. ": sin meta")
        end
        local torch_ok = true
        for _, t in ipairs(room.torches) do
          if t.x < 16 or t.x > 20 * 16 - 16 then torch_ok = false end
        end
        check(torch_ok, id .. ": antorchas dentro")
      end
    end
    check(total_enemies <= 16, "presupuesto de enemigos por run")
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
    -- estado de run
    check(not Run.is_cleared(run, "combate_a"), "run: sala no limpia al inicio")
    Run.mark_cleared(run, "combate_a")
    check(Run.is_cleared(run, "combate_a"), "run: marcar limpia")
    Run.mark_looted(run, "tesoro")
    check(Run.is_looted(run, "tesoro"), "run: marcar saqueada")
    check(Run.add_fragments(run, 5) == 5, "run: suma fragmentos")
    check(Run.player_damage({ dmg = 2 }, run) == 2, "run: dano base")
    run.mods.dmg_mult = 1.25
    check(approx(Run.player_damage({ dmg = 2 }, run), 2.5), "run: multiplicador de dano")
  end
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

-- ===== Hoja aparte del galope a cuatro patas =====
local WSF = require("src.werewolf_sprint_frames")
check(WSF.image == "assets/werewolf_sprint.png", "sprint: imagen en assets aparte")
check(WSF.cell_w == 64 and WSF.cell_h == 36, "sprint: celda 64x36")
check(WSF.cols == 8 and WSF.rows == 1, "sprint: 8 frames en fila")
check(WSF.origin_x == 32 and WSF.origin_y == 34, "sprint: pivote pies (32,34)")
local sp_anim = WSF.animations.sprint
check(sp_anim ~= nil and #sp_anim.frames == 8, "sprint: animacion sprint con 8 frames")
check(sp_anim and sp_anim.fps == 18 and sp_anim.loop == true, "sprint: 18 fps en bucle")
check(sp_anim and sp_anim.frames[1] == 1 and sp_anim.frames[8] == 8, "sprint: frames 1..8")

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
