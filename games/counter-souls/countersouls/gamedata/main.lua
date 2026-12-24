-- Counter Souls - roguelike de accion 2D (Dead Cells-like) sobre S1 LOVE 11.5. Bioma 1: Nueva Tarsia.
-- Lienzo interno 320x240 (4:3, pixel-perfect x2 en R36S) escalado entero.
-- Controles: A saltar/confirmar, X garra, B rodada/cerrar, Y parry,
-- RB aullido, LB amuleto, Up interactuar (forja), Start pausa, Select atras;
-- Fn+Start (Guide+Start) o Ctrl+Q salen. Teclado: ver src/input.lua.
local Physics = require("src.physics")
local Save = require("src.save")
local Scale = require("src.scale")
local Input = require("src.input")
local Audio = require("src.audio")
local Util = require("src.util")
local Rng = require("src.rng")
local Graph = require("src.graph")
local Pieces = require("src.pieces")
local Economy = require("src.economy")
local Run = require("src.run")
local Enemies = require("src.enemies")
local WerewolfFrames = require("src.werewolf_frames")
local ClawVFX = require("src.claw_vfx_frames")
local Combo = require("src.combo")
local Sprint = require("src.sprint")
local Jump = require("src.jump")
local Camera = require("src.camera")
local Climb = require("src.climb")
local Nav = require("src.nav")

local BASE_W, BASE_H = 320, 240
local TS = 16
local FLOOR_Y = 13 * TS
local GRAVITY = 700
local MAX_FALL = 320
local WALK_SPEED = 82
local SPRINT_SPEED = 135
local SPRINT_WINDOW = 0.28
local JUMP_V = -250
local PLAYER_W, PLAYER_H = 12, 18
local HURT_ANIM_TIME = 0.20
local DASH_TIME = 0.32
local DASH_ROLL_TIME = 0.24
local GETUP_TIME = DASH_TIME - DASH_ROLL_TIME
local DASH_CD = 0.60
local DASH_SPEED = 175
local AIR_ROLL_TIME = 0.24
local PARRY_TIME = 0.16
local PARRY_CD = 0.55
local ABILITY_CD = 2.5
local WARD_TIME = 3.0
local WARD_CD = 8.0
local INVULN_TIME = 1.0
-- Constantes de juego agrupadas: update_play las lee via TUNE para no superar
-- el limite de 60 upvalues por funcion de LuaJIT.
local TUNE = {
  WALK_SPEED = WALK_SPEED, SPRINT_SPEED = SPRINT_SPEED,
  JUMP_V = JUMP_V,
  DASH_TIME = DASH_TIME, DASH_CD = DASH_CD, DASH_SPEED = DASH_SPEED,
  AIR_ROLL_TIME = AIR_ROLL_TIME,
  PARRY_TIME = PARRY_TIME, PARRY_CD = PARRY_CD,
  ABILITY_CD = ABILITY_CD, WARD_TIME = WARD_TIME, WARD_CD = WARD_CD,
  GRAVITY = GRAVITY, MAX_FALL = MAX_FALL,
}
local FRAME_CAP = 1 / 60
local ELITE_DMG = 2
local CHEST_FRAGS = 12

local SPARK_COLORS = {
  red = { 1.0, 0.32, 0.26 },
  gold = { 1.0, 0.82, 0.36 },
  cyan = { 0.45, 0.9, 1.0 },
  white = { 1.0, 1.0, 1.0 },
  purple = { 0.78, 0.55, 1.0 },
}

-- ===== Estado global =====
local canvas, hud_font, title_font
local werewolf = nil
local claw_vfx = nil
local input, audio = { play = function() end, stop_all = function() end }, nil
local saved, profile, stats
local counters = { runs = 0, muertes = 0, victorias = 0, best_time = nil }
local run, run_rng, node_id, node, piece, room_data, room_entry
local level, tile_grid, tile_covered, locked_cells, locked_room, pending_lock_cells
local cam, banner
local enemies, projectiles, pickups, sparks = {}, {}, {}, {}
local player
local state = "play"
local state_timer = 0
local elapsed = 0 -- reloj visual (animaciones)
local forge = { kind = "forge_start", items = {}, sel = 1, msg = "", last_v = 0, bot_t = 0, bot_bought = false }
local last_death, last_victory
local interact_lock = 0
local autoplay = false
local seed_base = nil
local run_index = 0
local bot = { jump_timer = 0, stuck_t = 0, last_x = 0, forge_done = {}, climb_dir = 0, climb_to = nil }
local sprint = Sprint.new(SPRINT_WINDOW)
local combo = Combo.new()
local manual_prev_move = 0
local frame_started_at = 0
local intent = { move = 0, run = false, jump = false, attack = false, dash = false, parry = false, ability = false, ward = false, interact = false }
local world = {}
local probe = { enabled = false, elapsed = 0, duration = 5, lines = {}, written = false, shot = false, quit = false, shot_every = 0, next_shot = 0 }
local stars, skyline = {}, {}
local trace_enabled = false
local trace_next = 0

-- ===== Helpers =====
local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function to_num(v, default)
  local n = tonumber(v)
  if not n or n ~= n or n == math.huge or n == -math.huge then return default end
  return n
end

local function format_time(t)
  t = t or 0
  return string.format("%d:%05.2f", math.floor(t / 60), t % 60)
end

local function tile_query(tx, ty)
  if not level or tx < 0 or ty < 0 or tx >= level.w or ty >= level.h then return "#" end
  if locked_cells[ty * level.w + tx] then return "#" end
  return tile_grid[ty + 1][tx + 1]
end

local function tile_solid_px(px, py)
  return tile_query(math.floor(px / TS), math.floor(py / TS)) == "#"
end

local function rebuild_tile_cache()
  tile_grid = {}
  tile_covered = level.covered
  locked_cells = {}
  locked_room = nil
  pending_lock_cells = nil
  for y = 1, level.h do
    local row = level.grid.rows[y]
    local t = {}
    for x = 1, level.w do t[x] = row:sub(x, x) end
    tile_grid[y] = t
  end
end

local function room_at_px(px, py)
  if not level then return nil end
  local tx, ty = math.floor(px / TS), math.floor(py / TS)
  for _, id in ipairs(level.order) do
    local e = level.nodes[id]
    if tx >= e.x and tx < e.x + e.w and ty >= e.y and ty < e.y + e.h then
      return id
    end
  end
  return nil
end

-- ===== Perfil / guardado =====
local function persist()
  if not saved then return end
  Economy.profile_to_saved(saved, profile)
  saved:set("runs", counters.runs)
  saved:set("muertes", counters.muertes)
  saved:set("victorias", counters.victorias)
  if counters.best_time then saved:set("best_time", counters.best_time) end
  saved:set("version", 1)
  local ok, err = saved:flush()
  if not ok then print("aviso: no se pudo guardar: " .. tostring(err)) end
end

local function apply_upgrades()
  if not player then return end
  local old_max = player.max_hp
  stats = Economy.player_stats(profile)
  player.max_hp = stats.max_hp
  player.base_dmg = stats.dmg
  player.has_ability = stats.has_ability
  player.has_ward = stats.has_ward
  if player.max_hp > old_max then
    player.hp = player.hp + (player.max_hp - old_max)
  end
  if player.hp > player.max_hp then player.hp = player.max_hp end
end

local function player_damage()
  return Run.player_damage({ dmg = player.base_dmg }, run)
end

-- ===== Particulas y recogibles =====
local function add_sparks(x, y, count, color, speed)
  speed = speed or 60
  for _ = 1, count do
    if #sparks >= 64 then break end
    local ang = run_rng:float() * 6.283185
    local sp = speed * (0.35 + run_rng:float() * 0.9)
    local life = 0.22 + run_rng:float() * 0.2
    sparks[#sparks + 1] = {
      x = x, y = y, vx = math.cos(ang) * sp, vy = math.sin(ang) * sp - 18,
      life = life, max = life, c = color or "white",
    }
  end
end

local function spawn_fragments(x, y, count)
  for _ = 1, count do
    if #pickups < 60 then
      local ang = run_rng:float() * 6.283185
      local sp = 28 + run_rng:float() * 52
      pickups[#pickups + 1] = {
        x = x, y = y, vx = math.cos(ang) * sp, vy = math.sin(ang) * sp - 26,
        age = 0, value = 1,
      }
    else
      Run.add_fragments(run, 1)
    end
  end
end

local function collect_leftover_pickups()
  for _, pk in ipairs(pickups) do
    Run.add_fragments(run, pk.value or 1)
  end
  pickups = {}
end

-- ===== Salas y puertas (mundo continuo) =====
local function lock_room(id)
  if locked_room then return end
  locked_room = id
  locked_cells = {}
  pending_lock_cells = {}
  for _, ci in ipairs(level.nodes[id].conns) do
    local c = level.connections[ci]
    c.locked = true
    -- Bloquear la pared de la sala vecina (el jugador ya esta dentro de id).
    local other = (c.a == id) and c.b or c.a
    local cells = (other == c.a) and c.cells_a or c.cells_b
    for _, cell in ipairs(cells) do
      pending_lock_cells[#pending_lock_cells + 1] = { tx = cell[1], ty = cell[2] }
    end
  end
end

local function activate_pending_lock()
  if not pending_lock_cells or #pending_lock_cells == 0 then
    pending_lock_cells = nil
    return
  end
  local p = player
  for _, cell in ipairs(pending_lock_cells) do
    if Physics.overlaps(p.x, p.y, p.w, p.h, cell.tx * TS, cell.ty * TS, TS, TS) then
      return
    end
  end
  for _, cell in ipairs(pending_lock_cells) do
    locked_cells[cell.ty * level.w + cell.tx] = true
  end
  pending_lock_cells = nil
end

local function unlock_room()
  if not locked_room then return end
  local id = locked_room
  for _, ci in ipairs(level.nodes[id].conns) do
    level.connections[ci].locked = false
  end
  locked_cells = {}
  pending_lock_cells = nil
  locked_room = nil
end

local function enter_room(id, prev_id)
  node_id = id
  node = Graph.nodes[id]
  room_entry = level.nodes[id]
  piece = Pieces.get(room_entry.piece)
  room_data = run.rooms[id]

  if prev_id then
    collect_leftover_pickups()
    pickups = {}
  end
  projectiles = {}
  enemies = {}
  Run.mark_visited(run, id)

  if locked_room and locked_room ~= id then unlock_room() end
  if #room_data.enemies == 0 then
    Run.mark_cleared(run, id)
  elseif not Run.is_cleared(run, id) then
    for _, spec in ipairs(room_data.enemies) do
      local e = Enemies.new(spec.kind, spec.x, spec.y, {})
      e.elite = spec.elite or false
      e.home_x, e.home_y = spec.x, spec.y
      enemies[#enemies + 1] = e
    end
    lock_room(id)
    interact_lock = 0.2
  end
  bot.stuck_t = 0
  if prev_id and player then
    bot.last_x = player.x
    banner = { text = node.name, t = 1.6 }
  end
end

-- ===== Forja =====
local function rebuild_forge_items()
  local items = {}
  if forge.kind == "forge_start" then
    for _, item in ipairs(Economy.UPGRADES) do
      local st = Economy.upgrade_status(profile, item.id)
      items[#items + 1] = {
        id = item.id, label = item.label, desc = item.desc, cost = st.cost,
        level = st.level, max = st.max, maxed = st.maxed, affordable = st.affordable,
      }
    end
  else
    for _, item in ipairs(Economy.RUN_ITEMS) do
      local st = Economy.run_item_status(run.frag_run, item.id)
      items[#items + 1] = {
        id = item.id, label = item.label, desc = item.desc, cost = st.cost,
        affordable = st.affordable,
      }
    end
  end
  forge.items = items
  if forge.sel > #items then forge.sel = #items end
  if forge.sel < 1 then forge.sel = 1 end
end

local function open_forge(kind)
  forge.kind = kind
  forge.sel = 1
  forge.msg = ""
  forge.last_v = 0
  forge.bot_t = 0
  forge.bot_bought = false
  rebuild_forge_items()
  state = "forge"
  audio:play("open")
end

local function close_forge()
  state = "play"
  interact_lock = 0.3
  if autoplay then bot.forge_done[node_id] = true end
end

local function try_buy_item(id)
  if forge.kind == "forge_start" then
    local ok, err = Economy.buy_upgrade(profile, id)
    if ok then
      apply_upgrades()
      forge.msg = "Comprado"
      audio:play("buy")
    else
      forge.msg = err or "no se puede"
    end
    rebuild_forge_items()
    return ok
  else
    local ok, effect, amount, err = Economy.buy_run_item(run, id)
    if ok then
      if effect == "heal" then
        player.hp = math.min(player.max_hp, player.hp + math.ceil(player.max_hp * 0.5))
      elseif effect == "dmg_mult" then
        run.mods.dmg_mult = run.mods.dmg_mult + (amount or 0)
      elseif effect == "shield" then
        player.shield_charges = player.shield_charges + 1
      end
      forge.msg = "Comprado"
      audio:play("buy")
    else
      forge.msg = err or "no se puede"
    end
    rebuild_forge_items()
    return ok
  end
end

-- ===== Jugador =====
local function new_player()
  stats = Economy.player_stats(profile)
  return {
    x = 32, y = FLOOR_Y - PLAYER_H, w = PLAYER_W, h = PLAYER_H,
    vx = 0, vy = 0, on_ground = false, facing = 1,
    hp = stats.max_hp, max_hp = stats.max_hp, base_dmg = stats.dmg,
    invuln = 0.8, knock = 0, hurt_anim = 0,
    running = false, climbing = false, jumps_used = 0, air_roll_timer = 0,
    attack_id = 0, attack_dir = 1,
    dash_timer = 0, dash_cd = 0, dash_dir = 1,
    parry_timer = 0, parry_cd = 0, parry_flash = 0,
    ability_cd = 0, ward_cd = 0, ward_timer = 0, shield_charges = 0,
    has_ability = stats.has_ability, has_ward = stats.has_ward,
  }
end

local function next_run_seed()
  run_index = run_index + 1
  if seed_base then return seed_base + (run_index - 1) * 7919 end
  return (os.time() % 2147483000) + run_index * 104729
end

local function new_run()
  local seed = next_run_seed()
  local r, err
  for i = 0, 4 do
    r, err = Run.new(seed + i * 101)
    if r then break end
  end
  if not r then
    error("no se pudo ensamblar la run: " .. tostring(err))
  end
  run = r
  level = run.level
  rebuild_tile_cache()
  run_rng = Rng.new((run.seed or seed) * 31 + 7)
  enemies, projectiles, pickups, sparks = {}, {}, {}, {}
  player = new_player()
  bot.jump_timer, bot.stuck_t, bot.last_x, bot.forge_done = 0, 0, 0, {}
  bot.climb_dir, bot.climb_to = 0, nil
  sprint:reset()
  combo:reset()
  manual_prev_move = 0
  counters.runs = counters.runs + 1
  last_death, last_victory = nil, nil
  state = "play"
  state_timer = 0
  elapsed = 0
  banner = nil
  -- Spawn en el ancla de la forja inicial
  local start_room = run.rooms[Graph.START]
  if start_room.spawn then
    player.x = start_room.spawn.cx - player.w / 2
    player.y = start_room.spawn.floor_y - player.h
  end
  enter_room(Graph.START, nil)
  if not cam then cam = Camera.new(BASE_W, BASE_H) end
  cam:snap(player.x + player.w / 2, player.y + player.h / 2,
    level.w * TS, level.h * TS, player.facing)
  persist()
end

local function kill_player()
  local unspent = run.frag_run
  local lost, kept = Run.on_death(run, profile)
  counters.muertes = counters.muertes + 1
  last_death = { unspent = unspent, lost = lost, kept = kept }
  state = "dead"
  state_timer = 0
  audio:play("death")
  persist()
end

local function win_run()
  local banked = Run.on_victory(run, profile)
  counters.victorias = counters.victorias + 1
  if not counters.best_time or run.time < counters.best_time then
    counters.best_time = run.time
  end
  last_victory = { banked = banked, time = run.time, kills = run.kills }
  state = "goal"
  state_timer = 0
  audio:play("goal")
  persist()
end

local function hurt_player(dmg, from_x)
  local p = player
  if state ~= "play" then return end
  if p.invuln > 0 or p.dash_timer > 0 then return end
  if p.shield_charges > 0 then
    p.shield_charges = p.shield_charges - 1
    p.invuln = 0.7
    p.parry_flash = 0.2
    add_sparks(p.x + p.w / 2, p.y + p.h / 2, 8, "cyan", 70)
    audio:play("parry")
    return
  end
  if p.ward_timer > 0 then
    p.ward_timer = 0
    p.invuln = 0.6
    p.parry_flash = 0.2
    add_sparks(p.x + p.w / 2, p.y + p.h / 2, 8, "cyan", 70)
    audio:play("parry")
    return
  end
  p.hp = p.hp - dmg
  p.invuln = INVULN_TIME
  p.hurt_anim = HURT_ANIM_TIME
  p.running = false
  p.climbing = false
  p.air_roll_timer = 0
  sprint:cancel()
  manual_prev_move = 0
  local dir = (from_x and (p.x + p.w / 2) < from_x) and -1 or 1
  if from_x == nil then dir = -p.facing end
  p.vx = dir * 135
  p.knock = 0.18
  combo:reset()
  p.dash_timer = 0
  if p.hp > 0 then
    p.vy = -150
    audio:play("hurt")
    add_sparks(p.x + p.w / 2, p.y + p.h / 2, 6, "red", 70)
  else
    p.hp = 0
    add_sparks(p.x + p.w / 2, p.y + p.h / 2, 16, "red", 90)
    kill_player()
  end
end

local function enemy_attack_damage(e)
  if e.kind == "fantasma" then return 1 end
  return ELITE_DMG
end

local function spawn_enemy_orb(ox, oy, vx, vy)
  projectiles[#projectiles + 1] = {
    owner = "enemy", kind = "orb", x = ox - 3, y = oy - 3, w = 6, h = 6,
    vx = vx, vy = vy, life = 3.4, damage = 1,
  }
end

local function kill_enemy(index)
  local e = enemies[index]
  if not e then return end
  local spec = Enemies.spec(e.kind)
  run.kills = run.kills + 1
  add_sparks(e.x + e.w / 2, e.y + e.h / 2, e.kind == "fantasma" and 16 or 8,
    e.kind == "fantasma" and "purple" or "red", 95)
  spawn_fragments(e.x + e.w / 2, e.y + e.h / 2, spec.frags or 1)
  table.remove(enemies, index)
  audio:play("hit")
end

local function apply_attack_hits()
  local p = player
  local s = combo:current()
  if not s or not combo:is_active() then return end
  local dir = p.attack_dir or p.facing
  local wx = (dir > 0) and (p.x + p.w - 2) or (p.x - s.reach + 2)
  local wy = p.y + s.y_offset
  local dmg = player_damage() * s.damage_mult
  local heavy = s.stagger > 0
  for i = #enemies, 1, -1 do
    local e = enemies[i]
    if e.last_hit_id ~= p.attack_id
      and Physics.overlaps(wx, wy, s.reach, s.height, e.x, e.y, e.w, e.h) then
      e.last_hit_id = p.attack_id
      local dead = Enemies.damage(e, dmg, p.x + p.w / 2)
      if not dead and heavy then
        Enemies.stagger(e, s.stagger)
      end
      add_sparks(e.x + e.w / 2, e.y + e.h / 2,
        heavy and 8 or 4, heavy and "gold" or "white", heavy and 105 or 80)
      if dead then
        kill_enemy(i)
      else
        audio:play("hit")
      end
    end
  end
end

local function reserve_intent()
  intent.move, intent.run, intent.jump, intent.attack = 0, false, false, false
  intent.dash = false
  intent.parry, intent.ability, intent.ward, intent.interact = false, false, false, false
  intent.up, intent.down = false, false
end

local function manual_intent(dt)
  reserve_intent()
  local move = input:move_x()
  local new_press = (move ~= 0 and move ~= manual_prev_move)
  manual_prev_move = move
  intent.run = sprint:update(move, dt, new_press)
  intent.move = move
  intent.jump = input:pressed("jump")
  intent.attack = input:down("attack")
  intent.dash = input:pressed("dash")
  intent.parry = input:pressed("parry")
  intent.ability = input:pressed("ability")
  intent.ward = input:pressed("ward")
  intent.interact = input:pressed("interact")
  local v = input:vertical()
  intent.up = v < 0
  intent.down = v > 0
end

local BOT_OBJECTIVES = { "especial", "elite", "forja_media", "salida" }

local function bot_done_map()
  return {
    forja_inicial = bot.forge_done["forja_inicial"] == true,
    especial = Run.is_looted(run, "especial"),
    elite = Run.is_cleared(run, "elite"),
    forja_media = bot.forge_done["forja_media"] == true,
    salida = false,
  }
end

-- Bot de autoplay: juega solo (movimiento, escaleras, parry reactivo, ataques, forjas).
local function bot_intent(dt)
  reserve_intent()
  local p = player
  if bot.jump_timer > 0 then bot.jump_timer = math.max(0, bot.jump_timer - dt) end
  local pcx, pcy = p.x + p.w / 2, p.y + p.h / 2

  local nearest, best = nil, math.huge
  local threat_parry = false
  for _, e in ipairs(enemies) do
    local ex, ey = e.x + e.w / 2, e.y + e.h / 2
    local dx, dy = ex - pcx, ey - pcy
    local d2 = dx * dx + dy * dy
    if d2 < best then best = d2; nearest = e end
    if (e.kind == "aldeano" or e.kind == "mastin") and e.state == "windup"
      and (e.timer or 9) <= 0.14 and math.abs(dx) < 42 and math.abs(dy) < 28 then
      threat_parry = true
    end
  end
  for _, pr in ipairs(projectiles) do
    if pr.owner == "enemy" then
      local dx, dy = pcx - (pr.x + pr.w / 2), pcy - (pr.y + pr.h / 2)
      local dist = math.sqrt(dx * dx + dy * dy)
      local approaching = (dx * pr.vx + dy * pr.vy) > 0
      if approaching and dist < 14 then threat_parry = true end
    end
  end
  if threat_parry and p.parry_cd <= 0 then intent.parry = true end
  if p.has_ward and p.ward_cd <= 0 and p.ward_timer <= 0 and p.hp <= p.max_hp * 0.65
    and (nearest or threat_parry) then
    intent.ward = true
  end

  -- Escaleras: continuar hasta la sala destino y salir al suelo antes de actuar
  if p.climbing then
    local dir = bot.climb_dir
    if dir == 0 then
      local fy = (room_entry.y + room_entry.h - 2) * TS
      if p.y + p.h < fy - 0.5 then intent.down = true else intent.up = true end
      return
    end
    if bot.climb_to and node_id ~= bot.climb_to then
      intent.up = dir < 0
      intent.down = dir > 0
    else
      local fy = (room_entry.y + room_entry.h - 2) * TS
      if p.y + p.h < fy - 0.5 then
        intent.down = true
      elseif p.y + p.h > fy + 1.5 then
        intent.up = true
      else
        local cx = (room_entry.x + room_entry.w / 2) * TS
        intent.move = (cx >= p.x + p.w / 2) and 1 or -1
        bot.climb_dir, bot.climb_to = 0, nil
      end
    end
    return
  else
    bot.climb_dir, bot.climb_to = 0, nil
  end

  if nearest then
    local e = nearest
    local ex, ey = e.x + e.w / 2, e.y + e.h / 2
    local dx, dy = ex - pcx, ey - pcy
    local adx, ady = math.abs(dx), math.abs(dy)
    if adx > 16 then intent.move = (dx > 0) and 1 or -1 end
    if adx <= 30 then p.facing = (dx >= 0) and 1 or -1 end
    if p.on_ground and dy < -22 and adx < 48 and bot.jump_timer <= 0 then
      intent.jump = true
      bot.jump_timer = 0.5
    end
    if adx <= 24 and ady <= 22 then intent.attack = true end
    if p.has_ability and p.ability_cd <= 0 and adx > 12 and adx < 130 and ady < 40 then
      p.facing = (dx >= 0) and 1 or -1
      intent.ability = true
    end
    return
  end

  -- Sala sin enemigos: forja, cofre, meta y navegacion a la siguiente sala.
  local altar = room_data.altar
  if altar and not bot.forge_done[node_id] then
    local dx = altar.cx - pcx
    if math.abs(dx) > 8 then
      intent.move = (dx > 0) and 1 or -1
    elseif p.on_ground and interact_lock <= 0 then
      intent.interact = true
    end
    return
  end
  local chest = room_data.chest
  if chest and not Run.is_looted(run, node_id) then
    local dx = chest.cx - pcx
    if math.abs(dx) > 6 then intent.move = (dx > 0) and 1 or -1 end
    return
  end
  local goal = room_data.goal
  if goal then
    local dx = goal.cx - pcx
    if math.abs(dx) > 6 then intent.move = (dx > 0) and 1 or -1 end
    return
  end

  local target, ci = Nav.choose_target(level, node_id, BOT_OBJECTIVES, bot_done_map())
  if not ci then
    intent.move = 0
    return
  end
  local conn = level.connections[ci]
  local other = (conn.a == node_id) and conn.b or conn.a
  if conn.axis == "h" then
    intent.move = (conn.a == node_id) and 1 or -1
    if p.on_ground and bot.stuck_t > 0.15 then intent.jump = true end
  else
    local cx = conn.x0 * TS + TS
    local dx = cx - pcx
    if math.abs(dx) > 3 then
      intent.move = (dx > 0) and 1 or -1
      if p.on_ground and bot.stuck_t > 0.15 then intent.jump = true end
    elseif p.on_ground then
      if conn.a == node_id then
        intent.down = true
        bot.climb_dir, bot.climb_to = 1, other
      else
        intent.up = true
        bot.climb_dir, bot.climb_to = -1, other
      end
    end
  end
end

local function update_projectiles(dt)
  local p = player
  for i = #projectiles, 1, -1 do
    local pr = projectiles[i]
    pr.life = pr.life - dt
    pr.x = pr.x + pr.vx * dt
    pr.y = pr.y + pr.vy * dt
    local cx, cy = pr.x + pr.w / 2, pr.y + pr.h / 2
    local remove = pr.life <= 0 or cx < 0 or cx > level.w * TS or cy < 0 or cy > level.h * TS
      or tile_solid_px(cx, cy)
    if not remove then
      if pr.owner == "enemy" then
        if Physics.overlaps(p.x, p.y, p.w, p.h, pr.x, pr.y, pr.w, pr.h) then
          if p.dash_timer > 0 then
            -- la rodada atraviesa el proyectil
          elseif p.parry_timer > 0 then
            pr.owner = "player"
            pr.kind = "orb_reflected"
            pr.vx = -pr.vx * 1.25
            pr.vy = -pr.vy * 1.25
            pr.damage = 2
            pr.life = 1.8
            p.parry_flash = 0.2
            add_sparks(cx, cy, 8, "cyan", 80)
            audio:play("parry")
          else
            hurt_player(pr.damage, pr.x + pr.w / 2)
            remove = true
          end
        end
      else
        for j = #enemies, 1, -1 do
          local e = enemies[j]
          if Physics.overlaps(pr.x, pr.y, pr.w, pr.h, e.x, e.y, e.w, e.h) then
            local dead = Enemies.damage(e, pr.damage, pr.x)
            add_sparks(cx, cy, 5, "gold", 85)
            if dead then kill_enemy(j) else audio:play("hit") end
            remove = true
            break
          end
        end
      end
    end
    if remove then table.remove(projectiles, i) end
    if state ~= "play" then return end
  end
end

local function update_pickups(dt)
  local p = player
  local pcx, pcy = p.x + p.w / 2, p.y + p.h / 2
  for i = #pickups, 1, -1 do
    local pk = pickups[i]
    pk.age = pk.age + dt
    if pk.age < 0.12 then
      pk.x = pk.x + pk.vx * dt
      pk.y = pk.y + pk.vy * dt
    else
      local dx, dy = pcx - pk.x, pcy - pk.y
      local dist = math.sqrt(dx * dx + dy * dy)
      local speed = math.min(230, 95 + (pk.age - 0.12) * 480)
      if dist > 0.01 then
        local step = math.min(dist, speed * dt)
        pk.x = pk.x + dx / dist * step
        pk.y = pk.y + dy / dist * step
      end
      if dist < 9 or pk.age > 12 then
        Run.add_fragments(run, pk.value or 1)
        audio:play("pickup")
        table.remove(pickups, i)
      end
    end
  end
end

local function update_sparks(dt)
  for i = #sparks, 1, -1 do
    local sp = sparks[i]
    sp.life = sp.life - dt
    if sp.life <= 0 then
      table.remove(sparks, i)
    else
      sp.vy = sp.vy + 260 * dt
      sp.x = sp.x + sp.vx * dt
      sp.y = sp.y + sp.vy * dt
    end
  end
end

local function update_play(dt)
  local p = player
  if not autoplay and input:pressed("pause") then
    state = "pause"
    audio:play("blip")
    return
  end
  run.time = run.time + dt
  interact_lock = math.max(0, interact_lock - dt)

  if autoplay then bot_intent(dt) else manual_intent(dt) end

  -- Timers
  p.invuln = math.max(0, p.invuln - dt)
  p.hurt_anim = math.max(0, p.hurt_anim - dt)
  p.knock = math.max(0, p.knock - dt)
  p.dash_timer = math.max(0, p.dash_timer - dt)
  p.dash_cd = math.max(0, p.dash_cd - dt)
  p.parry_timer = math.max(0, p.parry_timer - dt)
  p.parry_cd = math.max(0, p.parry_cd - dt)
  p.parry_flash = math.max(0, p.parry_flash - dt)
  p.ability_cd = math.max(0, p.ability_cd - dt)
  p.ward_cd = math.max(0, p.ward_cd - dt)
  p.ward_timer = math.max(0, p.ward_timer - dt)
  p.air_roll_timer = math.max(0, p.air_roll_timer - dt)

  -- Acciones
  if intent.dash and p.dash_cd <= 0 and p.dash_timer <= 0 then
    p.climbing = false
    p.dash_dir = (intent.move ~= 0) and intent.move or p.facing
    p.facing = p.dash_dir
    p.dash_timer = TUNE.DASH_TIME
    p.dash_cd = TUNE.DASH_CD
    p.facing = p.dash_dir
    combo:reset()
    audio:play("dash")
  end
  if intent.parry and p.parry_cd <= 0 then
    p.parry_timer = TUNE.PARRY_TIME
    p.parry_cd = TUNE.PARRY_CD
    audio:play("blip")
  end
  if intent.ability and p.has_ability and p.ability_cd <= 0 then
    p.ability_cd = TUNE.ABILITY_CD
    projectiles[#projectiles + 1] = {
      owner = "player", kind = "howl",
      x = p.x + p.w / 2 + p.facing * 7 - 6, y = p.y + 4, w = 12, h = 6,
      vx = p.facing * 200, vy = 0, life = 0.85, damage = player_damage(),
    }
    audio:play("howl")
  end
  if intent.ward and p.has_ward and p.ward_cd <= 0 and p.ward_timer <= 0 then
    p.ward_timer = TUNE.WARD_TIME
    p.ward_cd = TUNE.WARD_CD
    audio:play("open")
  end

  -- Giro: permitido en reposo, gracia y recuperacion; bloqueado en viento+activo.
  -- El bot ya fija p.facing hacia el enemigo en bot_intent; el jugador gira con
  -- la direccion pulsada sin caminar mientras esta en recuperacion.
  local prev_locked = combo:locks_facing()
  if prev_locked then
    p.facing = p.attack_dir or p.facing
  elseif intent.move ~= 0 then
    p.facing = intent.move
  end

  -- Combo de garrazos (izquierda -> derecha -> pesado). Mantener X encadena.
  local started_step = combo:update(dt, intent.attack and p.dash_timer <= 0 and not p.climbing)
  if started_step then
    p.attack_id = p.attack_id + 1
    p.attack_dir = p.facing
    audio:play(started_step == 3 and "slash_heavy" or "slash")
  end
  if combo:locks_facing() then
    p.facing = p.attack_dir
  end

  -- Movimiento: escaleras / horizontal / salto / doble salto
  if p.on_ground then
    Jump.reset_on_ground(p)
    p.air_roll_timer = 0
  end
  local cstep = combo:current()
  local attacking = cstep ~= nil

  -- Agarrarse a una escalera desde el suelo (Arriba/Abajo)
  if not p.climbing and p.on_ground and p.dash_timer <= 0 and not attacking then
    local start_up = intent.up and Climb.up_entry(tile_query, p, TS)
    local start_down = intent.down and Climb.down_entry(tile_query, p, TS)
    if start_up or start_down then
      local cen = Climb.ladder_center(tile_query, p, TS)
      if cen then
        p.x = cen - p.w / 2
        p.climbing = true
        p.vx, p.vy = 0, 0
        p.on_ground = false
        p.jumps_used = 0
        combo:reset()
      end
    end
  end

  local climb_jumped = false
  if p.climbing then
    p.running = false
    if intent.jump then
      p.climbing = false
      p.vy = TUNE.JUMP_V * 0.9
      p.jumps_used = math.max(p.jumps_used, 1)
      climb_jumped = true
      audio:play("jump")
    elseif intent.move ~= 0 then
      p.climbing = false
      p.vy = 0
    else
      local vdir = 0
      if intent.up then vdir = vdir - 1 end
      if intent.down then vdir = vdir + 1 end
      p.vy = vdir * Climb.SPEED
      p.vx = 0
      Physics.move(p, dt, TS, tile_query)
      if p.on_ground then
        p.climbing = false
        p.vy = 0
      elseif p.vy < 0 and Climb.top_of_ladder(tile_query, p, TS) then
        p.climbing = false
        p.on_ground = true
        p.vy = 0
      end
    end
  end

  if not p.climbing then
    local sprinting = (intent.run and intent.move ~= 0 and p.dash_timer <= 0 and p.knock <= 0 and not attacking) or false
    p.running = sprinting
    if p.knock <= 0 then
      if p.dash_timer > 0 then
        p.vx = p.dash_dir * TUNE.DASH_SPEED
      elseif attacking then
        -- durante el garrazo no se camina: solo el avance del golpe en su ventana activa
        if combo:is_active() then
          p.vx = (p.attack_dir or p.facing) * (cstep.lunge / cstep.active)
        else
          p.vx = 0
        end
      else
        p.vx = intent.move * (sprinting and TUNE.SPRINT_SPEED or TUNE.WALK_SPEED)
        if intent.move ~= 0 then p.facing = intent.move end
      end
    end
    if intent.jump and not climb_jumped then
      local jump_result = Jump.try(p, p.on_ground, TUNE.JUMP_V)
      if jump_result then
        p.on_ground = false
        if jump_result == "jump" then
          p.air_roll_timer = 0
          audio:play("jump")
        else
          -- doble salto: bolita girando en el aire (reutiliza la animacion de rodada)
          p.air_roll_timer = TUNE.AIR_ROLL_TIME
          audio:play("jump2")
          add_sparks(p.x + p.w / 2, p.y + p.h, 6, "cyan", 55)
        end
      end
    end
    if p.vy < -120 and not autoplay and not input:down("jump") and not climb_jumped then
      p.vy = -120 -- salto variable
    end
    p.vy = math.min(TUNE.MAX_FALL, p.vy + TUNE.GRAVITY * dt)
    Physics.move(p, dt, TS, tile_query)
  end

  -- Cambio de sala continuo al cruzar una puerta o escalera
  local rid = room_at_px(p.x + p.w / 2, p.y + p.h / 2)
  if rid and rid ~= node_id then
    local prev_id = node_id
    enter_room(rid, prev_id)
  end
  if locked_room and pending_lock_cells then activate_pending_lock() end

  if autoplay then
    if p.on_ground and intent.move ~= 0 and math.abs(p.x - bot.last_x) < 0.05 then
      bot.stuck_t = bot.stuck_t + dt
    else
      bot.stuck_t = 0
    end
    bot.last_x = p.x
  end

  -- Pinchos (si una pieza futura los incluye)
  if Physics.touches_tile(p, TS, tile_query, "^") then
    hurt_player(3, nil)
    if state ~= "play" then return end
  end

  -- Golpes del jugador
  apply_attack_hits()

  -- Enemigos
  if #enemies > 0 then
    world.player = p
    world.ts = TS
    world.query = tile_query
    world.rng = run_rng
    world.on_orb = spawn_enemy_orb
    world.min_x = (room_entry.x + 1) * TS
    world.max_x = (room_entry.x + room_entry.w - 1) * TS
    world.min_y = (room_entry.y + 2) * TS
    world.max_y = (room_entry.y + room_entry.h - 2) * TS
    world.floor_y = world.max_y
    world.width = room_entry.w
    for _, e in ipairs(enemies) do Enemies.update(e, dt, world) end
    for _, e in ipairs(enemies) do
      local rx, ry, rw, rh = Enemies.attack_rect(e)
      if rx and not e.hit_done
        and Physics.overlaps(p.x, p.y, p.w, p.h, rx, ry, rw, rh) then
        e.hit_done = true
        if p.dash_timer <= 0 then
          if p.parry_timer > 0 then
            Enemies.stagger(e, 0.9)
            p.parry_flash = 0.2
            add_sparks(e.x + e.w / 2, e.y + e.h / 2, 8, "cyan", 85)
            audio:play("parry")
          else
            hurt_player(enemy_attack_damage(e), e.x + e.w / 2)
            if state ~= "play" then return end
          end
        end
      end
    end
  end

  update_projectiles(dt)
  if state ~= "play" then return end
  update_pickups(dt)
  update_sparks(dt)

  -- Cofre de tesoro
  local ch = room_data.chest
  if ch and not Run.is_looted(run, node_id)
    and Physics.overlaps(p.x, p.y, p.w, p.h, ch.x, ch.y, ch.w, ch.h) then
    Run.mark_looted(run, node_id)
    spawn_fragments(ch.cx, ch.cy, CHEST_FRAGS)
    add_sparks(ch.cx, ch.cy - 4, 10, "gold", 70)
    audio:play("open")
  end

  -- Meta / salida
  local goal = room_data.goal
  if goal and Physics.overlaps(p.x, p.y, p.w, p.h, goal.x, goal.y, goal.w, goal.h) then
    win_run()
    return
  end

  -- Altar de forja
  local altar = room_data.altar
  if altar and interact_lock <= 0 and intent.interact and p.on_ground
    and math.abs((p.x + p.w / 2) - altar.cx) < 24 then
    open_forge(node.kind)
    return
  end

  -- Sala limpia: se abren las puertas
  if not Run.is_cleared(run, node_id) and #room_data.enemies > 0 and #enemies == 0 then
    Run.mark_cleared(run, node_id)
    if locked_room == node_id then unlock_room() end
    audio:play("clear")
  end
end

local function update_forge(dt)
  if autoplay then
    forge.bot_t = forge.bot_t + dt
    if not forge.bot_bought and forge.bot_t > 0.05 then
      forge.bot_bought = true
      if forge.kind == "forge_start" then
        for _, item in ipairs(Economy.UPGRADES) do
          while Economy.upgrade_status(profile, item.id).affordable do
            if not try_buy_item(item.id) then break end
          end
        end
      else
        if player.hp <= player.max_hp - 4 then try_buy_item("venda") end
        if player.shield_charges < 1 then try_buy_item("talisman") end
        try_buy_item("unguento")
      end
      rebuild_forge_items()
    end
    if forge.bot_t > 0.14 then close_forge() end
    return
  end

  local v = input:vertical()
  if v ~= 0 and forge.last_v == 0 and #forge.items > 0 then
    forge.sel = clamp(forge.sel + v, 1, #forge.items)
    forge.last_v = v
    audio:play("blip")
  elseif v == 0 then
    forge.last_v = 0
  end
  if input:pressed("jump") and #forge.items > 0 then
    local item = forge.items[forge.sel]
    if item then try_buy_item(item.id) end
  end
  if input:pressed("dash") or input:pressed("back") or input:pressed("pause") then
    close_forge()
  end
end

-- ===== Probe =====
local function start_probe()
  probe.enabled = true
  probe.elapsed = 0
  probe.written = false
  probe.shot = false
  probe.quit = false
  local requested = tonumber(os.getenv("R36S_PROBE_SECS"))
  if requested and requested >= 2 and requested <= 300 then probe.duration = requested end
  local rname, rversion, rvendor, rdevice = love.graphics.getRendererInfo()
  local w, h, flags = love.window.getMode()
  local scale, ox, oy = Scale.compute(w, h, BASE_W, BASE_H)
  local lines = {
    "project=counter-souls stack=S1 love=11.5",
    "renderer=" .. tostring(rname) .. " | " .. tostring(rversion) .. " | " .. tostring(rvendor) .. " | " .. tostring(rdevice),
    "window=" .. tostring(w) .. "x" .. tostring(h) .. " vsync=" .. tostring(flags and flags.vsync),
    "canvas=" .. BASE_W .. "x" .. BASE_H .. " scale=" .. tostring(scale) .. " offset=" .. tonumber(ox) .. "," .. tonumber(oy),
    "joystick_count=" .. #love.joystick.getJoysticks(),
    "input_mode=" .. tostring(input and input.mode),
    "autoplay=" .. tostring(autoplay),
    "seed_base=" .. tostring(seed_base),
    "save_dir=" .. love.filesystem.getSaveDirectory(),
  }
  for _, js in ipairs(love.joystick.getJoysticks()) do
    local ok_gp, is_gp = pcall(function() return js:isGamepad() end)
    lines[#lines + 1] = "joystick=" .. tostring(js:getName()) .. " is_gamepad=" .. tostring(ok_gp and is_gp)
  end
  probe.lines = lines
end

local function update_probe(dt)
  probe.elapsed = probe.elapsed + dt
  if not probe.shot and probe.elapsed >= 2.0 then
    probe.shot = true
    local ok, err = pcall(function() love.graphics.captureScreenshot("probe.png") end)
    probe.shot_ok, probe.shot_err = ok, err
  end
  if probe.shot_every > 0 and probe.elapsed >= probe.next_shot then
    pcall(function()
      love.graphics.captureScreenshot(string.format("shot_%03d.png", math.floor(probe.elapsed + 0.5)))
    end)
    probe.next_shot = probe.next_shot + probe.shot_every
  end
  if not probe.written and probe.elapsed >= math.max(2.0, probe.duration - 1.0) then
    probe.written = true
    local lines = probe.lines
    lines[#lines + 1] = "fps=" .. tostring(love.timer.getFPS())
    lines[#lines + 1] = "lua_mem_kb=" .. tostring(math.floor(collectgarbage("count")))
    lines[#lines + 1] = "state=" .. tostring(state) .. " node=" .. tostring(node_id) .. " seed=" .. tostring(run and run.seed)
    lines[#lines + 1] = "level=" .. tostring(level and level.w) .. "x" .. tostring(level and level.h)
      .. " connections=" .. tostring(level and #level.connections)
      .. " extra=" .. tostring(level and #level.extra_edges)
      .. " player=" .. tostring(player and math.floor(player.x)) .. "," .. tostring(player and math.floor(player.y))
      .. " locked=" .. tostring(locked_room)
    lines[#lines + 1] = "enemies=" .. #enemies .. " projectiles=" .. #projectiles .. " pickups=" .. #pickups
    lines[#lines + 1] = "runs=" .. tostring(counters.runs) .. " muertes=" .. tostring(counters.muertes) .. " victorias=" .. tostring(counters.victorias)
    lines[#lines + 1] = "frag_run=" .. tostring(run and run.frag_run) .. " frag_banco=" .. tostring(profile and profile.frag_banco)
    lines[#lines + 1] = "hp=" .. tostring(player and player.hp) .. "/" .. tostring(player and player.max_hp) .. " best_time=" .. tostring(counters.best_time)
    lines[#lines + 1] = "kills=" .. tostring(run and run.kills) .. " run_time=" .. tostring(run and run.time)
    lines[#lines + 1] = "screenshot_ok=" .. tostring(probe.shot_ok) .. " err=" .. tostring(probe.shot_err)
    local content = table.concat(lines, "\n") .. "\n"
    love.filesystem.write("probe.txt", content)
    print(content)
  end
  if not probe.quit and probe.elapsed >= probe.duration then
    probe.quit = true
    love.event.quit(0)
  end
end

-- ===== LOVE load/update =====
function love.load(args)
  love.graphics.setDefaultFilter("nearest", "nearest")
  hud_font = love.graphics.newFont(8)
  title_font = love.graphics.newFont(12)
  canvas = love.graphics.newCanvas(BASE_W, BASE_H)
  canvas:setFilter("nearest", "nearest")

  -- Hoja de sprites del hombre lobo (assets/werewolf.png + frames generados)
  local wimg = love.graphics.newImage(WerewolfFrames.image)
  wimg:setFilter("nearest", "nearest")
  local wquads = {}
  for fi = 0, WerewolfFrames.cols * WerewolfFrames.rows - 1 do
    local col = fi % WerewolfFrames.cols
    local row = math.floor(fi / WerewolfFrames.cols)
    wquads[fi + 1] = love.graphics.newQuad(col * WerewolfFrames.cell_w, row * WerewolfFrames.cell_h,
      WerewolfFrames.cell_w, WerewolfFrames.cell_h, wimg:getDimensions())
  end
  werewolf = { image = wimg, quads = wquads }

  -- Hoja de VFX de zarpazos (assets/claw_vfx.png + rects generados)
  local cimg = love.graphics.newImage(ClawVFX.image)
  cimg:setFilter("nearest", "nearest")
  local cquads = {}
  for aname, def in pairs(ClawVFX.animations) do
    cquads[aname] = {}
    for i, fr in ipairs(def.frames) do
      cquads[aname][i] = love.graphics.newQuad(fr[1], fr[2], fr[3], fr[4], cimg:getDimensions())
    end
  end
  claw_vfx = { image = cimg, quads = cquads }

  local args_list = args or {}
  probe.enabled = false
  autoplay = os.getenv("R36S_AUTOPLAY") == "1"
  local i = 1
  while i <= #args_list do
    local value = args_list[i]
    if value == "--probe" then
      probe.enabled = true
    elseif value == "--autoplay" then
      autoplay = true
    elseif value == "--probe-secs" and args_list[i + 1] then
      local seconds = tonumber(args_list[i + 1])
      if seconds and seconds >= 2 and seconds <= 300 then probe.duration = seconds end
      i = i + 1
    elseif value == "--seed" and args_list[i + 1] then
      local s = tonumber(args_list[i + 1])
      if s and s == s and s ~= math.huge and s ~= -math.huge then seed_base = math.floor(math.abs(s)) end
      i = i + 1
    end
    i = i + 1
  end
  if os.getenv("R36S_PROBE") == "1" then probe.enabled = true end
  trace_enabled = os.getenv("R36S_TRACE") == "1"
  if trace_enabled then
    trace_next = 0
    love.filesystem.write("trace.txt", "")
  end

  -- Estrellas y siluetas de fondo (fijas, deterministas)
  local sky_rng = Rng.new(1977)
  for k = 1, 26 do
    stars[k] = { x = sky_rng:int(2, BASE_W - 4), y = sky_rng:int(1, 96), phase = sky_rng:float() * 6.28 }
  end
  for k = 1, 7 do
    local w = sky_rng:int(34, 58)
    skyline[k] = {
      x = (k - 1) * 50 - 12, w = w, top = sky_rng:int(150, 178),
      tower = sky_rng:int(0, 1), win = sky_rng:int(1, 3),
    }
  end

  saved = Save.load()
  profile = Economy.profile_from_saved(saved)
  counters.runs = math.max(0, math.floor(to_num(saved:get("runs", 0), 0)))
  counters.muertes = math.max(0, math.floor(to_num(saved:get("muertes", 0), 0)))
  counters.victorias = math.max(0, math.floor(to_num(saved:get("victorias", 0), 0)))
  local bt = to_num(saved:get("best_time", nil), nil)
  if bt and bt > 0 then counters.best_time = bt end

  local js = love.joystick.getJoysticks()[1]
  input = Input.new(js)
  local ok_audio, audio_obj = pcall(Audio.new)
  if ok_audio then audio = audio_obj end
  cam = Camera.new(BASE_W, BASE_H)

  new_run()
  if probe.enabled then start_probe() end
  local shot_every = tonumber(os.getenv("R36S_SHOT_EVERY") or "")
  if shot_every and shot_every >= 1 then
    probe.shot_every = shot_every
    probe.next_shot = 1
  end
end

function love.update(dt)
  -- Cap explicito de 60 fps inicio-a-inicio (vsync solo no basta en nightly).
  local now = love.timer.getTime()
  if frame_started_at > 0 then
    local spent = now - frame_started_at
    if spent < FRAME_CAP then
      love.timer.sleep(FRAME_CAP - spent)
      now = love.timer.getTime()
    end
  end
  frame_started_at = now
  dt = math.min(dt, 1 / 30)
  elapsed = elapsed + dt
  input:update()
  if input.quit_requested then
    persist()
    love.event.quit(0)
    return
  end
  if probe.enabled then
    update_probe(dt)
    if probe.quit then return end
  end

  if state == "play" then
    update_play(dt)
    if cam and level and player then
      cam:update(dt, player.x + player.w / 2, player.y + player.h / 2,
        player.facing, level.w * TS, level.h * TS)
    end
  elseif state == "forge" then
    update_forge(dt)
  elseif state == "pause" then
    if input:pressed("pause") or input:pressed("jump") then
      state = "play"
      audio:play("blip")
    elseif input:pressed("back") then
      persist()
      love.event.quit(0)
    end
  elseif state == "dead" then
    state_timer = state_timer + dt
    if autoplay then
      if state_timer >= 0.55 then new_run() end
    else
      if input:pressed("jump") or input:pressed("pause") then
        new_run()
      elseif input:pressed("back") then
        persist()
        love.event.quit(0)
      end
    end
  elseif state == "goal" then
    state_timer = state_timer + dt
    if autoplay then
      if state_timer >= 0.9 then new_run() end
    else
      if input:pressed("jump") then
        new_run()
      elseif input:pressed("back") or input:pressed("pause") then
        persist()
        love.event.quit(0)
      end
    end
  end
  if banner then
    banner.t = banner.t - dt
    if banner.t <= 0 then banner = nil end
  end
  if trace_enabled and elapsed >= trace_next then
    trace_next = elapsed + 1
    local p = player
    local line = string.format("t=%.0f st=%s node=%s pos=%.0f,%.0f g=%s cl=%s vy=%.0f en=%d mv=%d up=%s dn=%s jmp=%s atk=%s locked=%s bc=%s/%s\n",
      elapsed, tostring(state), tostring(node_id), p and p.x or -1, p and p.y or -1,
      tostring(p and p.on_ground), tostring(p and p.climbing), p and (p.vy or 0) or 0,
      #enemies, intent.move or 0, tostring(intent.up), tostring(intent.down), tostring(intent.jump),
      tostring(intent.attack), tostring(locked_room), tostring(bot.climb_dir), tostring(bot.climb_to))
    love.filesystem.append("trace.txt", line)
  end
end

-- ===== Dibujo =====
local function center_text(font, text, y, color)
  love.graphics.setFont(font)
  love.graphics.setColor(color[1], color[2], color[3], color[4] or 1)
  love.graphics.printf(text, 0, y, BASE_W, "center")
end

local function draw_background()
  local cx = cam and cam.x or 0
  local cy = cam and cam.y or 0
  love.graphics.setColor(0.035, 0.038, 0.075, 1)
  love.graphics.rectangle("fill", 0, 0, BASE_W, BASE_H)

  -- Estrellas con parallax muy lento (envueltas en pantalla)
  for _, s in ipairs(stars) do
    local tw = 0.45 + 0.35 * math.sin(elapsed * 1.7 + s.phase)
    local sx = (s.x - cx * 0.08) % BASE_W
    local sy = (s.y - cy * 0.05) % 112 + 1
    love.graphics.setColor(0.65, 0.7, 0.85, tw)
    love.graphics.rectangle("fill", sx, sy, 1, 1)
  end
  -- Luna (parallax minimo)
  local mx, my = 262 - cx * 0.02, 42 - cy * 0.02
  love.graphics.setColor(0.62, 0.66, 0.8, 1)
  love.graphics.circle("fill", mx, my, 21)
  love.graphics.setColor(0.56, 0.6, 0.75, 1)
  love.graphics.circle("fill", mx - 6, my - 6, 4)
  love.graphics.circle("fill", mx + 6, my + 6, 3)
  love.graphics.circle("fill", mx + 4, my - 9, 2)
  love.graphics.setColor(0.04, 0.042, 0.08, 1)
  love.graphics.circle("fill", mx + 11, my - 7, 16)

  -- Siluetas de casas en ruinas de Nueva Tarsia (parallax, repetidas)
  local shift = (cx * 0.25) % 350
  local yoff = cy * 0.06
  for rep = -1, 1 do
    for _, h in ipairs(skyline) do
      local hx = h.x + rep * 350 - shift
      local top = h.top - yoff
      love.graphics.setColor(0.075, 0.075, 0.14, 1)
      love.graphics.rectangle("fill", hx, top, h.w, 140)
      if h.tower == 1 then
        love.graphics.rectangle("fill", hx + 8, top - 18, 12, 18)
        love.graphics.polygon("fill", hx + 6, top - 18, hx + 14, top - 27, hx + 22, top - 18)
      else
        love.graphics.polygon("fill", hx, top, hx + h.w * 0.3, top - 12, hx + h.w * 0.7, top, hx + h.w, top - 6, hx + h.w, top + 4, hx, top + 4)
      end
      love.graphics.setColor(0.42, 0.27, 0.12, 0.85)
      for w = 1, h.win do
        love.graphics.rectangle("fill", hx + 8 + (w - 1) * 14, top + 14 + w * 5, 4, 6)
      end
    end
  end
  -- Niebla baja
  love.graphics.setColor(0.1, 0.11, 0.19, 0.55)
  love.graphics.rectangle("fill", 0, 170, BASE_W, 40)
end

-- Solo se dibujan las celdas visibles de la rejilla global.
local function draw_tiles()
  if not level or not cam then return end
  local x0 = math.max(0, math.floor(cam.x / TS) - 1)
  local x1 = math.min(level.w - 1, math.floor((cam.x + BASE_W) / TS) + 1)
  local y0 = math.max(0, math.floor(cam.y / TS) - 1)
  local y1 = math.min(level.h - 1, math.floor((cam.y + BASE_H) / TS) + 1)
  for ty = y0, y1 do
    local row = tile_grid[ty + 1]
    local above = ty > 0 and tile_grid[ty] or nil
    for tx = x0, x1 do
      local c = row[tx + 1]
      local x, y = tx * TS, ty * TS
      if c == "#" then
        if tile_covered and not tile_covered[ty + 1][tx + 1] then
          -- vacio fuera de las salas: relleno oscuro uniforme
          love.graphics.setColor(0.045, 0.045, 0.082, 1)
          love.graphics.rectangle("fill", x, y, TS, TS)
        else
          local top_open = (not above) or above[tx + 1] ~= "#"
          love.graphics.setColor(0.13, 0.115, 0.19, 1)
          love.graphics.rectangle("fill", x, y, TS, TS)
          if top_open then
            love.graphics.setColor(0.27, 0.235, 0.35, 1)
            love.graphics.rectangle("fill", x, y, TS, 3)
            love.graphics.setColor(0.19, 0.165, 0.27, 1)
            love.graphics.rectangle("fill", x, y + 3, TS, 2)
          else
            love.graphics.setColor(0.105, 0.095, 0.155, 1)
            love.graphics.rectangle("fill", x + 2, y + 4, 4, 3)
            love.graphics.rectangle("fill", x + 9, y + 10, 5, 3)
          end
        end
      elseif c == "=" then
        love.graphics.setColor(0.27, 0.19, 0.13, 1)
        love.graphics.rectangle("fill", x, y, TS, 6)
        love.graphics.setColor(0.46, 0.32, 0.2, 1)
        love.graphics.rectangle("fill", x, y, TS, 2)
        love.graphics.setColor(0.17, 0.12, 0.09, 1)
        love.graphics.rectangle("fill", x + 2, y + 5, 2, 3)
        love.graphics.rectangle("fill", x + TS - 4, y + 5, 2, 3)
      elseif c == "^" then
        love.graphics.setColor(0.72, 0.75, 0.86, 1)
        love.graphics.polygon("fill", x, y + TS, x + 4, y + 4, x + 8, y + TS)
        love.graphics.polygon("fill", x + 8, y + TS, x + 12, y + 4, x + 16, y + TS)
      elseif c == "H" or c == "h" then
        -- Escalera ('H') o trampilla de suelo ('h'): peldaños y postes en bordes
        local left_h = tx > 0 and (row[tx] == "H" or row[tx] == "h")
        local right_h = tx < level.w - 1 and (row[tx + 2] == "H" or row[tx + 2] == "h")
        if c == "h" then
          love.graphics.setColor(0.24, 0.16, 0.10, 1)
          love.graphics.rectangle("fill", x, y, TS, TS)
        end
        love.graphics.setColor(0.42, 0.30, 0.19, 1)
        love.graphics.rectangle("fill", x, y + 3, TS, 2)
        love.graphics.rectangle("fill", x, y + 10, TS, 2)
        love.graphics.setColor(0.30, 0.21, 0.14, 1)
        if not left_h then love.graphics.rectangle("fill", x + 1, y, 2, TS) end
        if not right_h then love.graphics.rectangle("fill", x + TS - 3, y, 2, TS) end
      end
    end
  end
end

-- Puertas entre salas: marco, paso abierto o reja cerrada mientras hay combate.
local function draw_connections()
  if not level then return end
  for _, c in ipairs(level.connections) do
    local x, y = c.px, c.py
    if x + 32 >= cam.x and x <= cam.x + BASE_W and y + 32 >= cam.y and y <= cam.y + BASE_H then
      love.graphics.setColor(0.2, 0.17, 0.27, 1)
      if c.axis == "h" then
        love.graphics.rectangle("fill", x + 13, y - 3, 6, 4)
        love.graphics.rectangle("fill", x + 13, y + 31, 6, 4)
        love.graphics.rectangle("fill", x - 3, y, 4, 32)
        love.graphics.rectangle("fill", x + 31, y, 4, 32)
      else
        love.graphics.rectangle("fill", x + 13, y - 3, 6, 4)
        love.graphics.rectangle("fill", x + 13, y + 31, 6, 4)
        love.graphics.rectangle("fill", x, y - 3, 32, 4)
        love.graphics.rectangle("fill", x, y + 31, 32, 4)
      end
      if c.locked then
        love.graphics.setColor(0.05, 0.04, 0.08, 1)
        love.graphics.rectangle("fill", x, y, 32, 32)
        love.graphics.setColor(0.62, 0.22, 0.18, 1)
        for k = 0, 3 do
          if c.axis == "h" then
            love.graphics.rectangle("fill", x + 3 + k * 8, y + 1, 3, 30)
          else
            love.graphics.rectangle("fill", x + 1, y + 3 + k * 8, 30, 3)
          end
        end
        love.graphics.setColor(0.9, 0.35, 0.25, 0.45 + 0.3 * math.sin(elapsed * 5))
        love.graphics.rectangle("fill", x + 13, y + 13, 6, 6)
      else
        love.graphics.setColor(1.0, 0.78, 0.3, 0.14 + 0.07 * math.sin(elapsed * 4))
        love.graphics.rectangle("fill", x + 2, y + 2, 28, 28)
      end
    end
  end
end

local function draw_torch(t)
  local fx = t.x
  local fy = t.y
  love.graphics.setColor(0.24, 0.17, 0.12, 1)
  love.graphics.rectangle("fill", fx - 1, fy, 2, 9)
  love.graphics.rectangle("fill", fx - 3, fy - 1, 6, 2)
  local wob = math.sin(elapsed * 11 + t.phase) * 1.2
  love.graphics.setColor(0.98, 0.52, 0.16, 0.95)
  love.graphics.polygon("fill", fx - 3, fy - 2, fx + wob, fy - 11, fx + 3, fy - 2)
  love.graphics.setColor(1.0, 0.86, 0.42, 1)
  love.graphics.polygon("fill", fx - 1.5, fy - 2, fx + wob * 0.5, fy - 7, fx + 1.5, fy - 2)
  love.graphics.setColor(0.98, 0.52, 0.16, 0.16)
  love.graphics.circle("fill", fx, fy - 5, 10)
end

local function in_view(x, y, w, h)
  if not cam then return true end
  return x + w >= cam.x and x <= cam.x + BASE_W and y + h >= cam.y and y <= cam.y + BASE_H
end

local function draw_objects()
  if not level then return end
  for _, id in ipairs(level.order) do
    local rd = run.rooms[id]
    for _, t in ipairs(rd.torches) do
      if in_view(t.x - 12, t.y - 16, 24, 32) then draw_torch(t) end
    end

    local altar = rd.altar
    if altar and in_view(altar.x - 4, altar.y - 4, altar.w + 8, altar.h + 8) then
      local cx, fy = altar.cx, altar.floor_y
      love.graphics.setColor(0.16, 0.15, 0.24, 1)
      love.graphics.rectangle("fill", cx - 9, fy - 12, 18, 12)
      love.graphics.setColor(0.27, 0.25, 0.37, 1)
      love.graphics.rectangle("fill", cx - 11, fy - 16, 22, 5)
      love.graphics.setColor(0.09, 0.08, 0.14, 1)
      love.graphics.rectangle("fill", cx - 4, fy - 9, 8, 9)
      local bob = math.sin(elapsed * 3.2 + cx) * 2
      love.graphics.setColor(0.35, 0.8, 0.95, 0.22)
      love.graphics.circle("fill", cx, fy - 24 + bob, 9)
      love.graphics.setColor(0.45, 0.9, 1.0, 0.95)
      love.graphics.polygon("fill", cx, fy - 30 + bob, cx + 4, fy - 24 + bob, cx, fy - 18 + bob, cx - 4, fy - 24 + bob)
      love.graphics.setColor(0.9, 0.95, 1.0, 1)
      love.graphics.rectangle("fill", cx - 1, fy - 26 + bob, 2, 4)
    end

    local chest = rd.chest
    if chest and in_view(chest.x, chest.y, chest.w, chest.h) then
      local looted = Run.is_looted(run, id)
      love.graphics.setColor(0.05, 0.03, 0.02, 1)
      love.graphics.rectangle("fill", chest.x + 1, chest.y + 14, 22, 5)
      if looted then
        love.graphics.setColor(0.22, 0.14, 0.09, 1)
        love.graphics.rectangle("fill", chest.x, chest.y + 11, 24, 8)
        love.graphics.setColor(0.35, 0.24, 0.13, 1)
        love.graphics.rectangle("fill", chest.x + 1, chest.y + 4, 22, 6)
        love.graphics.setColor(0.08, 0.06, 0.06, 1)
        love.graphics.rectangle("fill", chest.x + 3, chest.y + 10, 18, 3)
      else
        local shine = 0.7 + 0.3 * math.sin(elapsed * 4 + chest.x)
        love.graphics.setColor(0.33, 0.2, 0.11, 1)
        love.graphics.rectangle("fill", chest.x, chest.y + 8, 24, 12)
        love.graphics.setColor(0.46, 0.29, 0.14, 1)
        love.graphics.rectangle("fill", chest.x, chest.y + 3, 24, 6)
        love.graphics.setColor(0.82, 0.62, 0.25, shine)
        love.graphics.rectangle("fill", chest.x + 10, chest.y + 6, 4, 10)
        love.graphics.rectangle("fill", chest.x, chest.y + 11, 24, 2)
        love.graphics.setColor(0.85, 0.7, 0.3, 0.5 + 0.3 * math.sin(elapsed * 5))
        love.graphics.rectangle("fill", chest.x + 11, chest.y - 3, 2, 2)
      end
    end

    local goal = rd.goal
    if goal and in_view(goal.x - 18, goal.y - 6, goal.w + 36, goal.h + 10) then
      local pulse = 0.65 + 0.3 * math.sin(elapsed * 4)
      love.graphics.setColor(0.26, 0.22, 0.38, 1)
      love.graphics.rectangle("fill", goal.x - 2, goal.y - 2, 4, goal.h + 2)
      love.graphics.rectangle("fill", goal.x + goal.w - 2, goal.y - 2, 4, goal.h + 2)
      love.graphics.rectangle("fill", goal.x - 4, goal.y - 6, goal.w + 8, 6)
      love.graphics.setColor(0.05, 0.03, 0.1, 1)
      love.graphics.rectangle("fill", goal.x + 2, goal.y + 2, goal.w - 4, goal.h)
      love.graphics.setColor(0.5, 0.28, 0.75, 0.4 * pulse)
      love.graphics.rectangle("fill", goal.x + 6, goal.y + 6, goal.w - 12, goal.h - 10)
      love.graphics.setColor(1.0, 0.8, 0.35, pulse)
      love.graphics.polygon("fill", goal.x + goal.w / 2, goal.y + 10, goal.x + goal.w / 2 + 6, goal.y + 22,
        goal.x + goal.w / 2, goal.y + 34, goal.x + goal.w / 2 - 6, goal.y + 22)
      love.graphics.setColor(0.6, 0.35, 0.9, 0.25)
      love.graphics.circle("fill", goal.x + goal.w / 2, goal.y + 22, 18)
    end
  end
end

local function draw_pickups()
  for _, pk in ipairs(pickups) do
    local bob = math.sin(elapsed * 9 + pk.x * 0.3) * 1.5
    local x, y = pk.x, pk.y + bob
    love.graphics.setColor(0.45, 0.9, 1.0, 0.22)
    love.graphics.circle("fill", x, y, 5)
    love.graphics.setColor(0.7, 0.96, 1.0, 1)
    love.graphics.polygon("fill", x, y - 4, x + 3, y, x, y + 4, x - 3, y)
    love.graphics.setColor(1, 1, 1, 0.9)
    love.graphics.rectangle("fill", x - 1, y - 2, 1, 2)
  end
end

local function draw_enemies()
  for _, e in ipairs(enemies) do
    if e.kind == "aldeano" then
      local windup = e.state == "windup"
      local flash = e.hurt > 0 or (windup and math.floor(elapsed * 30) % 2 == 0)
      if flash then love.graphics.setColor(1, 1, 1, 1)
      else love.graphics.setColor(0.52, 0.6, 0.46, 1) end
      love.graphics.rectangle("fill", e.x, e.y + 3, e.w, e.h - 3)
      love.graphics.setColor(0.22, 0.2, 0.28, 1)
      love.graphics.rectangle("fill", e.x, e.y + e.h - 5, e.w, 5)
      love.graphics.setColor(0.36, 0.25, 0.18, 1)
      love.graphics.rectangle("fill", e.x + 1, e.y + 7, e.w - 2, 3)
      love.graphics.setColor(0.72, 0.78, 0.62, 1)
      love.graphics.rectangle("fill", e.x + 2, e.y, e.w - 4, 5)
      local ex = (e.dir > 0) and (e.x + e.w - 5) or (e.x + 1)
      love.graphics.setColor(windup and 1 or 0.95, windup and 0.9 or 0.25, 0.2, 1)
      love.graphics.rectangle("fill", ex, e.y + 1, 3, 2)
      if e.state == "attack" then
        love.graphics.setColor(0.95, 0.3, 0.25, 0.9)
        local rx = (e.dir > 0) and (e.x + e.w) or (e.x - 12)
        love.graphics.polygon("fill", rx, e.y + 3, rx + (e.dir > 0 and 12 or -12), e.y + 8,
          rx, e.y + 12)
      end
    elseif e.kind == "mastin" then
      local windup = e.state == "windup"
      local flash = e.hurt > 0 or (windup and math.floor(elapsed * 30) % 2 == 0)
      if e.state == "lunge" then
        love.graphics.setColor(0.8, 0.25, 0.2, 0.35)
        love.graphics.rectangle("fill", e.x - e.dir * 14, e.y + 2, e.w, e.h - 3)
      end
      if flash then love.graphics.setColor(1, 1, 1, 1)
      else love.graphics.setColor(0.36, 0.15, 0.14, 1) end
      love.graphics.rectangle("fill", e.x, e.y + 2, e.w, e.h - 3)
      love.graphics.setColor(0.24, 0.1, 0.1, 1)
      local leg_off = e.dir > 0 and 1 or 0
      love.graphics.rectangle("fill", e.x + 1 + leg_off, e.y + e.h - 3, 3, 3)
      love.graphics.rectangle("fill", e.x + e.w - 4 - leg_off, e.y + e.h - 3, 3, 3)
      local hx = (e.dir > 0) and (e.x + e.w - 4) or (e.x - 2)
      love.graphics.setColor(flash and 1 or 0.44, flash and 1 or 0.19, flash and 1 or 0.16, 1)
      love.graphics.rectangle("fill", hx, e.y, 6, 6)
      love.graphics.polygon("fill", hx + 1, e.y, hx + 2, e.y - 4, hx + 4, e.y)
      love.graphics.setColor(1.0, windup and 0.85 or 0.45, 0.2, 1)
      love.graphics.rectangle("fill", (e.dir > 0) and (hx + 3) or (hx + 1), e.y + 2, 2, 2)
    elseif e.kind == "fantasma" then
      local base_r, base_g, base_b = 0.55, 0.78, 0.92
      if e.enraged then base_r, base_g, base_b = 0.86, 0.5, 0.92 end
      if e.hurt > 0 then base_r, base_g, base_b = 1, 1, 1 end
      local bob = math.sin(elapsed * 3.5 + e.x * 0.1) * 2
      local x, y = e.x, e.y + bob
      if e.flash and e.flash > 0 then
        love.graphics.setColor(0.6, 0.9, 1, 0.25 + e.flash)
        love.graphics.circle("fill", x + e.w / 2, y + e.h / 2, 16)
      end
      love.graphics.setColor(base_r, base_g, base_b, 0.9)
      love.graphics.polygon("fill", x + e.w / 2, y, x + e.w, y + 7, x + e.w - 1, y + e.h,
        x + e.w / 2, y + e.h - 4, x + 1, y + e.h, x, y + 7)
      love.graphics.setColor(base_r * 0.55, base_g * 0.55, base_b * 0.6, 1)
      love.graphics.rectangle("fill", x + 3, y + 5, e.w - 6, 6)
      love.graphics.setColor(0.03, 0.04, 0.08, 1)
      love.graphics.rectangle("fill", x + 3, y + 4, 3, 3)
      love.graphics.rectangle("fill", x + e.w - 6, y + 4, 3, 3)
      love.graphics.setColor(1, e.enraged and 0.45 or 0.95, e.enraged and 0.7 or 1, 1)
      love.graphics.rectangle("fill", x + 4, y + 5, 2, 2)
      love.graphics.rectangle("fill", x + e.w - 5, y + 5, 2, 2)
      -- Aura de conjuro
      if e.cast_flash and e.cast_flash > 0 then
        love.graphics.setColor(0.65, 0.9, 1, e.cast_flash * 2)
        love.graphics.circle("line", x + e.w / 2, y + e.h / 2, 12)
      end
    end
  end
end

local function draw_projectiles()
  for _, pr in ipairs(projectiles) do
    if pr.kind == "howl" then
      local nx = pr.x + pr.w / 2
      local ny = pr.y + pr.h / 2
      love.graphics.setColor(1.0, 0.8, 0.35, 0.3)
      love.graphics.circle("fill", nx, ny, 8)
      love.graphics.setColor(1.0, 0.9, 0.55, 1)
      love.graphics.polygon("fill", nx - 6, ny, nx + 6, ny - 4, nx + 3, ny, nx + 6, ny + 4)
      love.graphics.setColor(1, 1, 1, 0.9)
      love.graphics.rectangle("fill", nx - 2, ny - 1, 4, 2)
    elseif pr.kind == "orb_reflected" then
      local nx, ny = pr.x + pr.w / 2, pr.y + pr.h / 2
      love.graphics.setColor(1.0, 0.85, 0.4, 0.3)
      love.graphics.circle("fill", nx, ny, 7)
      love.graphics.setColor(1.0, 0.92, 0.6, 1)
      love.graphics.circle("fill", nx, ny, 4)
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.rectangle("fill", nx - 1, ny - 1, 2, 2)
    else
      local nx, ny = pr.x + pr.w / 2, pr.y + pr.h / 2
      love.graphics.setColor(0.45, 0.85, 1.0, 0.28)
      love.graphics.circle("fill", nx, ny, 7)
      love.graphics.setColor(0.72, 0.95, 1.0, 1)
      love.graphics.circle("fill", nx, ny, 3)
      love.graphics.setColor(1, 1, 1, 0.9)
      love.graphics.rectangle("fill", nx - 1, ny - 1, 1, 1)
    end
  end
end

local function draw_sparks()
  for _, sp in ipairs(sparks) do
    local c = SPARK_COLORS[sp.c] or SPARK_COLORS.white
    love.graphics.setColor(c[1], c[2], c[3], math.max(0, sp.life / sp.max))
    love.graphics.rectangle("fill", math.floor(sp.x), math.floor(sp.y), 2, 2)
  end
end

local function werewolf_pick_anim()
  local p = player
  local a = WerewolfFrames.animations
  local function frame_from(progress, n)
    return clamp(math.floor(progress * n) + 1, 1, n)
  end
  if state == "dead" then
    return "death", clamp(math.floor(state_timer * a.death.fps) + 1, 1, #a.death.frames)
  end
  if p.dash_timer > 0 then
    local since = DASH_TIME - p.dash_timer
    if since < DASH_ROLL_TIME then
      local n = #a.roll.frames
      return "roll", math.floor(since * a.roll.fps) % n + 1
    end
    local gp = clamp((since - DASH_ROLL_TIME) / GETUP_TIME, 0, 0.999)
    return "getup", frame_from(gp, #a.getup.frames)
  end
  local cstep = combo:current()
  if cstep then
    local n = #a[cstep.anim].frames
    local prog = math.min(0.999, combo.elapsed / cstep.duration)
    return cstep.anim, frame_from(prog, n)
  end
  if p.hurt_anim > 0 then
    return "hurt", frame_from(1 - p.hurt_anim / HURT_ANIM_TIME, #a.hurt.frames)
  end
  if p.ward_timer > 0 then
    local since = WARD_CD - p.ward_cd
    if since < 0.22 then
      return "cast_ward", frame_from(clamp(since / 0.22, 0, 0.999), #a.cast_ward.frames)
    end
  end
  if p.ability_cd > 0 then
    local since = ABILITY_CD - p.ability_cd
    if since < 0.30 then
      return "cast_howl", frame_from(clamp(since / 0.30, 0, 0.999), #a.cast_howl.frames)
    end
  end
  if p.parry_timer > 0 or p.parry_flash > 0 then
    local idx = (p.parry_timer > 0 or p.parry_flash > 0.08) and 2 or 1
    return "parry", clamp(idx, 1, #a.parry.frames)
  end
  if p.air_roll_timer > 0 and not p.on_ground then
    local since = AIR_ROLL_TIME - p.air_roll_timer
    local n = #a.roll.frames
    return "roll", math.floor(since * a.roll.fps) % n + 1
  end
  if not p.on_ground then
    return "jump", (p.vy < 0) and 1 or 2
  end
  if math.abs(p.vx) > 10 and p.knock <= 0 then
    local n = #a.run.frames
    local fps = p.running and (a.run.fps * 1.5) or a.run.fps
    return "run", math.floor(run.time * fps) % n + 1
  end
  local n = #a.idle.frames
  return "idle", math.floor(run.time * a.idle.fps) % n + 1
end

local function draw_player()
  local p = player
  if werewolf then
    local anim_name, idx = werewolf_pick_anim()
    local def = WerewolfFrames.animations[anim_name]
    local frame_no = def.frames[clamp(idx, 1, #def.frames)]
    local quad = werewolf.quads[frame_no]
    local alpha = 1
    if p.invuln > 0 and p.hurt_anim <= 0 and p.dash_timer <= 0
      and math.floor(elapsed * 20) % 2 == 0 then
      alpha = 0.55
    end
    local r, g, b = 1, 1, 1
    if p.hurt_anim > 0 then r, g, b = 1.0, 0.62, 0.62 end
    love.graphics.setColor(r, g, b, alpha)
    love.graphics.draw(werewolf.image, quad,
      p.x + p.w / 2, p.y + p.h, 0, p.facing, 1,
      WerewolfFrames.origin_x, WerewolfFrames.origin_y)
    love.graphics.setColor(1, 1, 1, 1)
  end

  -- VFX de zarpazo (claw_vfx.png): ligero en pasos 1-2, pesado en el paso 3
  if claw_vfx then
    local s = combo:current()
    if s then
      local t = combo.elapsed
      local vname, vfi = nil, nil
      if s.id == "heavy" then
        if t >= s.windup and t < s.windup + s.active * 0.5 then
          vname, vfi = "heavy", 1
        elseif t >= s.windup + s.active * 0.5 and t < s.windup + s.active then
          vname, vfi = "heavy", 2
        elseif t >= s.windup + s.active and t < s.windup + s.active + 0.08 then
          vname, vfi = "heavy", 3
        end
      else
        if t >= s.windup and t < s.windup + s.active then
          vname, vfi = s.vfx, 1
        elseif t >= s.windup + s.active and t < s.windup + s.active + 0.04 then
          vname, vfi = s.vfx, 2
        end
      end
      if vname then
        local def = ClawVFX.animations[vname]
        local f = def.frames[vfi]
        local quad = claw_vfx.quads[vname][vfi]
        local dir = p.attack_dir or p.facing
        local cx = p.x + p.w / 2 + dir * def.offset_x
        local cy = p.y + p.h / 2 + def.offset_y
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(claw_vfx.image, quad, cx, cy, 0, dir, 1, f[3] / 2, f[4] / 2)
      end
    end
  end

  -- Parry activo (aro cian; el sprite ya muestra las garras alzadas)
  if p.parry_timer > 0 or p.parry_flash > 0 then
    local a = (p.parry_timer > 0) and 0.9 or 0.5
    love.graphics.setColor(0.55, 0.92, 1.0, a)
    love.graphics.circle("line", p.x + p.w / 2, p.y + p.h / 2, 15)
  end

  -- Barrera (amuleto) activa
  if p.ward_timer > 0 then
    love.graphics.setColor(0.5, 0.9, 1.0, 0.55 + 0.25 * math.sin(elapsed * 8))
    love.graphics.circle("line", p.x + p.w / 2, p.y + p.h / 2, 17)
  end
end

local function draw_hud()
  local p = player
  love.graphics.setFont(hud_font)

  -- Vida
  love.graphics.setColor(0.06, 0.05, 0.09, 0.85)
  love.graphics.rectangle("fill", 5, 4, 72, 9)
  love.graphics.setColor(0.42, 0.37, 0.52, 1)
  love.graphics.rectangle("line", 5.5, 4.5, 71, 8)
  local frac = clamp(p.hp / p.max_hp, 0, 1)
  love.graphics.setColor(0.82, 0.2, 0.22, 1)
  love.graphics.rectangle("fill", 7, 6, math.floor(68 * frac), 5)
  love.graphics.setColor(0.95, 0.9, 0.9, 1)
  love.graphics.print(string.format("%d/%d", math.ceil(p.hp), p.max_hp), 81, 4)

  -- Fragmentos: run (izquierda) y banco (derecha)
  love.graphics.setColor(0.5, 0.9, 1.0, 1)
  love.graphics.printf("ALMAS RUN " .. tostring(run.frag_run), 0, 4, 236, "right")
  love.graphics.setColor(0.95, 0.82, 0.45, 1)
  love.graphics.printf("BANCO " .. tostring(profile.frag_banco), 0, 4, BASE_W - 5, "right")

  -- Nombre de sala y tiempo
  love.graphics.setColor(0.86, 0.82, 0.92, 0.95)
  love.graphics.print(node.name, 6, 15)
  love.graphics.setColor(0.72, 0.7, 0.8, 0.9)
  love.graphics.printf(format_time(run.time), 0, 15, BASE_W - 6, "right")

  -- Barra del jefe (fantasma)
  for _, e in ipairs(enemies) do
    if e.kind == "fantasma" then
      local bw = 120
      local bx = (BASE_W - bw) / 2
      love.graphics.setColor(0.06, 0.05, 0.1, 0.85)
      love.graphics.rectangle("fill", bx - 1, 24, bw + 2, 7)
      love.graphics.setColor(e.enraged and 0.86 or 0.55, e.enraged and 0.35 or 0.78, 0.95, 1)
      love.graphics.rectangle("fill", bx, 25, math.floor(bw * clamp(e.hp / e.max_hp, 0, 1)), 5)
      love.graphics.setColor(0.9, 0.88, 0.96, 0.9)
      love.graphics.printf(e.enraged and "ESPECTRO - FURIA" or "ESPECTRO", 0, 32, BASE_W, "center")
      break
    end
  end

  -- Estado de habilidades (abajo izquierda)
  local sy = 228
  if p.has_ability then
    local ready = p.ability_cd <= 0
    love.graphics.setColor(ready and 1.0 or 0.45, ready and 0.85 or 0.42, ready and 0.4 or 0.5, 0.95)
    love.graphics.print("RB Aullido", 5, sy)
  end
  if p.has_ward then
    local ready = p.ward_cd <= 0 and p.ward_timer <= 0
    love.graphics.setColor(ready and 0.5 or 0.35, ready and 0.9 or 0.45, 1.0, 0.95)
    love.graphics.print("LB Amuleto", 62, sy)
  end
  if p.shield_charges > 0 then
    for k = 1, p.shield_charges do
      love.graphics.setColor(0.55, 0.92, 1.0, 1)
      love.graphics.rectangle("fill", 5 + (k - 1) * 6, sy - 6, 4, 4)
    end
  end

  -- Aviso de forja cercana
  local show_hints = (run_index == 1 and run.time < 8 and state == "play")
  local altar = room_data.altar
  if altar and state == "play" and interact_lock <= 0 and p.on_ground
    and math.abs((p.x + p.w / 2) - altar.cx) < 24 then
    love.graphics.setColor(1.0, 0.85, 0.45, 0.7 + 0.3 * math.sin(elapsed * 6))
    love.graphics.printf("Arriba: Forja de Alma", 0, show_hints and 200 or 216, BASE_W, "center")
  end

  -- Ayuda inicial en la primera run
  if show_hints then
    love.graphics.setColor(0.82, 0.8, 0.9, 0.85)
    love.graphics.printf("A saltar  X combo  B rodada  Y parry", 0, 218, BASE_W, "center")
    love.graphics.printf("RB aullido  LB amuleto  Arriba forja/escalera", 0, 228, BASE_W, "center")
  end
  -- Rotulo de sala al entrar
  if banner and state == "play" then
    local a = clamp(banner.t / 1.6, 0, 1)
    center_text(title_font, banner.text, 38, { 1.0, 0.88, 0.6, math.min(1, a * 1.6) })
    love.graphics.setFont(hud_font)
  end
end

local function draw_panel(x, y, w, h)
  love.graphics.setColor(0.05, 0.045, 0.09, 0.96)
  love.graphics.rectangle("fill", x, y, w, h)
  love.graphics.setColor(0.45, 0.36, 0.5, 1)
  love.graphics.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1)
end

local function draw_forge_overlay()
  love.graphics.setColor(0, 0, 0, 0.62)
  love.graphics.rectangle("fill", 0, 0, BASE_W, BASE_H)
  draw_panel(22, 18, 276, 204)
  local kind_label = (forge.kind == "forge_start") and "FORJA DE ALMA - INICIAL" or "FORJA DE ALMA - MEDIA"
  center_text(title_font, kind_label, 24, { 1.0, 0.84, 0.45, 1 })
  love.graphics.setFont(hud_font)
  if forge.kind == "forge_start" then
    love.graphics.setColor(0.95, 0.82, 0.45, 1)
    love.graphics.printf("Banco: " .. tostring(profile.frag_banco) .. " almas", 0, 42, BASE_W, "center")
  else
    love.graphics.setColor(0.5, 0.9, 1.0, 1)
    love.graphics.printf("Run: " .. tostring(run.frag_run) .. " almas   Banco: " .. tostring(profile.frag_banco), 0, 42, BASE_W, "center")
  end
  love.graphics.setColor(0.7, 0.66, 0.8, 0.9)
  love.graphics.printf(forge.kind == "forge_start" and "Mejoras permanentes" or "Compras de este run (se pierden al morir)", 0, 52, BASE_W, "center")

  local row_y = 68
  local row_h = 34
  for i, item in ipairs(forge.items) do
    local y = row_y + (i - 1) * row_h
    local selected = (i == forge.sel)
    if selected then
      love.graphics.setColor(0.25, 0.2, 0.34, 0.9)
      love.graphics.rectangle("fill", 34, y - 2, 252, row_h - 4)
      love.graphics.setColor(1.0, 0.84, 0.45, 1)
      love.graphics.print(">", 39, y + 2)
    end
    local affordable = item.affordable and not item.maxed
    if affordable then love.graphics.setColor(0.94, 0.92, 0.96, 1)
    else love.graphics.setColor(0.58, 0.56, 0.66, 0.95) end
    local label = item.label
    if item.max ~= nil then label = label .. "  Nv " .. tostring(item.level) .. "/" .. tostring(item.max) end
    love.graphics.print(label, 50, y + 1)
    if item.maxed then
      love.graphics.setColor(0.5, 0.8, 0.6, 0.95)
      love.graphics.printf("COMPLETO", 0, y + 1, 278, "right")
    else
      love.graphics.setColor(affordable and 1.0 or 0.6, affordable and 0.82 or 0.5, affordable and 0.4 or 0.6, 0.95)
      love.graphics.printf(tostring(item.cost) .. " almas", 0, y + 1, 278, "right")
    end
    love.graphics.setColor(0.7, 0.67, 0.8, 0.85)
    love.graphics.print(item.desc, 50, y + 12)
  end

  love.graphics.setColor(0.95, 0.85, 0.55, 1)
  love.graphics.printf(forge.msg or "", 0, 190, BASE_W, "center")
  love.graphics.setColor(0.78, 0.76, 0.88, 0.95)
  love.graphics.printf("A comprar   B cerrar   Arriba/Abajo elegir", 0, 206, BASE_W, "center")
  love.graphics.setFont(hud_font)
end

local function draw_overlays()
  if state == "forge" then
    draw_forge_overlay()
  elseif state == "pause" then
    love.graphics.setColor(0, 0, 0, 0.68)
    love.graphics.rectangle("fill", 0, 0, BASE_W, BASE_H)
    center_text(title_font, "PAUSA", 72, { 1, 1, 1, 1 })
    center_text(hud_font, "A / Start : continuar", 110, { 0.86, 0.88, 0.96, 1 })
    center_text(hud_font, "Select / Esc : salir", 126, { 0.86, 0.88, 0.96, 1 })
    center_text(hud_font, "Fn+Start (mando) : salir", 142, { 0.62, 0.64, 0.74, 1 })
  elseif state == "dead" then
    if state_timer < 0.4 then return end -- deja ver la animacion de colapso
    love.graphics.setColor(0.03, 0.01, 0.03, 0.74)
    love.graphics.rectangle("fill", 0, 0, BASE_W, BASE_H)
    center_text(title_font, "REINVOCACION", 58, { 1.0, 0.55, 0.4, 1 })
    center_text(hud_font, "El contrato te arrastra de vuelta.", 92, { 0.9, 0.86, 0.9, 1 })
    if last_death then
      center_text(hud_font, "Almas del run: " .. tostring(last_death.unspent), 112, { 0.7, 0.92, 1, 1 })
      center_text(hud_font, "Perdidas (50%): " .. tostring(last_death.lost) .. "   Al banco: " .. tostring(last_death.kept), 126, { 0.95, 0.84, 0.5, 1 })
    end
    center_text(hud_font, "Banco: " .. tostring(profile.frag_banco) .. " almas   Runs: " .. tostring(counters.runs), 142, { 0.85, 0.82, 0.9, 0.9 })
    center_text(hud_font, "A / Start : nueva invocacion", 176, { 1, 0.95, 0.8, 1 })
    center_text(hud_font, "Select / Esc : salir", 190, { 0.72, 0.74, 0.84, 0.9 })
  elseif state == "goal" then
    love.graphics.setColor(0.02, 0.02, 0.06, 0.74)
    love.graphics.rectangle("fill", 0, 0, BASE_W, BASE_H)
    center_text(title_font, "PUERTA DEL AVERNO", 52, { 1.0, 0.84, 0.45, 1 })
    center_text(hud_font, "Nueva Tarsia respira un poco mas.", 86, { 0.9, 0.88, 0.95, 1 })
    if last_victory then
      center_text(hud_font, "Tiempo: " .. format_time(last_victory.time) .. "   Baja: " .. tostring(last_victory.kills), 106, { 0.86, 0.88, 0.96, 1 })
      center_text(hud_font, "Almas aseguradas: +" .. tostring(last_victory.banked), 122, { 0.5, 0.92, 1.0, 1 })
    end
    center_text(hud_font, "Banco: " .. tostring(profile.frag_banco) .. " almas", 138, { 0.95, 0.84, 0.5, 1 })
    if counters.best_time then
      center_text(hud_font, "Mejor tiempo: " .. format_time(counters.best_time), 154, { 0.8, 0.82, 0.92, 0.9 })
    end
    center_text(hud_font, "A : nueva invocacion", 182, { 1, 0.95, 0.8, 1 })
    center_text(hud_font, "Select / Esc : salir", 196, { 0.72, 0.74, 0.84, 0.9 })
  end
end

function love.draw()
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0.035, 0.038, 0.075, 1)
  draw_background()
  local camx = cam and math.floor(cam.x) or 0
  local camy = cam and math.floor(cam.y) or 0
  love.graphics.push()
  love.graphics.translate(-camx, -camy)
  draw_tiles()
  draw_connections()
  draw_objects()
  draw_pickups()
  draw_enemies()
  draw_projectiles()
  draw_player()
  draw_sparks()
  love.graphics.pop()
  draw_hud()
  draw_overlays()
  love.graphics.setCanvas()

  local ww, wh = love.graphics.getDimensions()
  local scale, ox, oy = Scale.compute(ww, wh, BASE_W, BASE_H)
  love.graphics.clear(0, 0, 0, 1)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(canvas, ox, oy, 0, scale, scale)
end

function love.quit()
  if saved then persist() end
  return false
end
