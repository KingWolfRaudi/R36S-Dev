-- Vania Slice — vertical slice 2D acción tipo Castlevania sobre S1 LÖVE 11.5.
-- Lienzo interno 320x240 (4:3, pixel-perfect x2 en R36S) escalado a cualquier ventana.
-- Controles: cruceta/stick + A(saltar, botón derecho) + X(atacar, botón arriba);
-- Start/P pausa; Select/Esc atrás (salir desde pausa); Fn+Start (Guide+Start) sale.
-- Teclado: flechas/WASD, Z/Espacio/C saltar, X/J/V atacar, P/Enter pausa, Esc atrás.
local Physics = require("src.physics")
local Rooms = require("src.rooms")
local Save = require("src.save")
local Scale = require("src.scale")
local Input = require("src.input")
local Audio = require("src.audio")

local BASE_W, BASE_H = 320, 240
local TS = 16
local GRAVITY = 700
local MAX_FALL = 320
local RUN_SPEED = 82
local JUMP_V = -250
local PLAYER_W, PLAYER_H = 10, 14
local PLAYER_MAX_HP = 16
local ATTACK_TIME = 0.12
local ATTACK_COOLDOWN = 0.28
local ATTACK_W = 28
local INVULN_TIME = 0.9

local canvas, hud_font, title_font
local input, audio, saved
local room_id, room, entities
local player, state
local kills, deaths, elapsed, runs, best_time
local killed
local cam_x = 0
local autoplay = false
local autoplay_clock = 0
local hud_hint_timer = 0
local FRAME_CAP = 1 / 60
local frame_started_at = 0
local probe = { enabled = false, elapsed = 0, duration = 5, lines = {}, written = false, shot = false, quit = false }

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function query(tx, ty)
  return Rooms.tile(room, tx, ty)
end

local function format_time(t)
  return string.format("%d:%05.2f", math.floor(t / 60), t % 60)
end

local function new_player(x, y)
  return {
    x = x, y = y, w = PLAYER_W, h = PLAYER_H,
    vx = 0, vy = 0, on_ground = false,
    facing = 1, hp = PLAYER_MAX_HP, invuln = 0,
    attack_timer = 0, attack_cooldown = 0, swing_id = 0,
    knock = 0,
  }
end

local function spawn_entities()
  entities = {}
  for i, sp in ipairs(room.spawns or {}) do
    local key = room_id .. ":" .. i
    if not killed[key] then
      if sp.kind == "walker" then
        entities[#entities + 1] = {
          kind = "walker", key = key, x = sp.x, y = sp.y, w = 12, h = 12,
          vx = 0, vy = 0, on_ground = false, dir = -1, hp = 2, hurt = 0, hit_swing = -1,
        }
      elseif sp.kind == "bat" then
        entities[#entities + 1] = {
          kind = "bat", key = key, x = sp.x, y = sp.y, w = 10, h = 8,
          base_x = sp.x, base_y = sp.y, t = (i * 1.37) % 6.28, dir = -1,
          hp = 1, hurt = 0, hit_swing = -1,
        }
      end
    end
  end
end

local function enter_room(id, side)
  room_id = id
  room = Rooms.rooms[id]
  spawn_entities()
  local sp = room[(side == "right") and "right_spawn" or "left_spawn"]
  if not player then
    player = new_player(sp.x, sp.y)
  else
    player.x, player.y = sp.x, sp.y
    player.vx, player.vy = 0, 0
    player.invuln = math.max(player.invuln, 0.4)
  end
  cam_x = clamp(player.x + player.w / 2 - BASE_W / 2, 0, room.width * TS - BASE_W)
end

local function persist()
  saved:set("runs", runs)
  if best_time then saved:set("best_time", best_time) end
  local ok, err = saved:flush()
  if not ok then print("aviso: no se pudo guardar: " .. tostring(err)) end
end

local function hurt_player(damage, from_x)
  local p = player
  if p.invuln > 0 or state ~= "play" then return end
  p.hp = p.hp - damage
  p.invuln = INVULN_TIME
  local dir = (from_x and (p.x + p.w / 2 < from_x)) and -1 or 1
  p.vx = dir * 130
  if p.hp > 0 then
    p.vy = -160
    p.knock = 0.18
    audio:play("hurt")
  else
    audio:play("death")
    deaths = deaths + 1
    local sp = room.left_spawn
    p.x, p.y = sp.x, sp.y
    p.vx, p.vy = 0, 0
    p.hp = PLAYER_MAX_HP
    p.invuln = 1.2
    p.attack_timer = 0
    spawn_entities()
  end
end

local function update_attack(dt)
  local p = player
  p.invuln = math.max(0, p.invuln - dt)
  p.knock = math.max(0, p.knock - dt)
  p.attack_timer = math.max(0, p.attack_timer - dt)
  p.attack_cooldown = math.max(0, p.attack_cooldown - dt)
  if p.attack_timer <= 0 then return end
  local wx = (p.facing > 0) and (p.x + p.w) or (p.x - ATTACK_W)
  local wy = p.y + 2
  for i = #entities, 1, -1 do
    local e = entities[i]
    if e.hit_swing ~= p.swing_id and Physics.overlaps(wx, wy, ATTACK_W, 10, e.x, e.y, e.w, e.h) then
      e.hit_swing = p.swing_id
      e.hp = e.hp - 1
      e.hurt = 0.16
      if e.kind == "walker" then
        e.dir = (e.x + e.w / 2 < p.x + p.w / 2) and -1 or 1
      end
      audio:play("hit")
      if e.hp <= 0 then
        killed[e.key] = true
        table.remove(entities, i)
        kills = kills + 1
      end
    end
  end
end

local function update_player(dt)
  local p = player
  p.invuln = math.max(0, p.invuln - dt)
  p.knock = math.max(0, p.knock - dt)
  p.attack_timer = math.max(0, p.attack_timer - dt)
  p.attack_cooldown = math.max(0, p.attack_cooldown - dt)

  local move = input:move_x()
  local want_jump = input:pressed("jump")
  local want_attack = input:pressed("attack")
  if autoplay then
    -- Bot de prueba/soak: avanza a la derecha, salta periódicamente y ataca siempre que puede.
    move = 1
    autoplay_clock = autoplay_clock + dt
    if p.on_ground and autoplay_clock >= 0.6 then
      autoplay_clock = 0
      want_jump = true
    end
    if p.attack_cooldown <= 0 then want_attack = true end
  end

  if p.knock <= 0 then
    p.vx = move * RUN_SPEED
    if move ~= 0 then p.facing = move end
  end
  if want_jump and p.on_ground then
    p.vy = JUMP_V
    p.on_ground = false
    audio:play("jump")
  end
  if p.vy < -120 and not input:down("jump") and not autoplay then
    p.vy = -120 -- salto variable: soltar antes corta el impulso ascendente
  end
  if want_attack and p.attack_cooldown <= 0 then
    p.attack_timer = ATTACK_TIME
    p.attack_cooldown = ATTACK_COOLDOWN
    p.swing_id = p.swing_id + 1
    audio:play("whip")
  end

  p.vy = math.min(MAX_FALL, p.vy + GRAVITY * dt)
  Physics.move(p, dt, TS, query)
  p.x = clamp(p.x, TS, room.width * TS - TS - p.w)

  update_attack(dt)

  -- Pinchos
  if Physics.touches_tile(p, TS, query, "^") then
    hurt_player(3, nil)
  end

  -- Contacto con enemigos
  for _, e in ipairs(entities) do
    if Physics.overlaps(p.x, p.y, p.w, p.h, e.x, e.y, e.w, e.h) then
      hurt_player(2, e.x + e.w / 2)
      break
    end
  end

  -- Salidas a otras salas
  for _, ex in ipairs(room.exits or {}) do
    if Physics.overlaps(p.x, p.y, p.w, p.h, ex.x, ex.y, ex.w, ex.h) then
      local side = (ex.x > room.width * TS / 2) and "left" or "right"
      audio:play("blip")
      enter_room(ex.to, side)
      return
    end
  end

  -- Meta (final del slice)
  if room.goal and Physics.overlaps(p.x, p.y, p.w, p.h, room.goal.x, room.goal.y, room.goal.w, room.goal.h) then
    state = "goal"
    runs = runs + 1
    if not best_time or elapsed < best_time then
      best_time = elapsed
    end
    persist()
    audio:play("goal")
  end
end

local function update_entities(dt)
  for _, e in ipairs(entities) do
    e.hurt = math.max(0, (e.hurt or 0) - dt)
    if e.kind == "walker" then
      e.vx = e.dir * 26
      e.vy = math.min(MAX_FALL, e.vy + GRAVITY * dt)
      Physics.move(e, dt, TS, query)
      if e.vx == 0 then e.dir = -e.dir end
    elseif e.kind == "bat" then
      e.t = e.t + dt
      e.x = e.base_x + math.sin(e.t * 1.7) * 24
      e.y = e.base_y + math.sin(e.t * 2.6) * 10
      e.dir = (player.x < e.x) and -1 or 1
    end
  end
end

local function start_probe(args)
  probe.enabled = true
  probe.elapsed = 0
  probe.written = false
  probe.shot = false
  probe.quit = false
  local requested = tonumber(os.getenv("R36S_PROBE_SECS"))
  if requested and requested >= 2 and requested <= 300 then probe.duration = requested end
  local name, version, vendor, device = love.graphics.getRendererInfo()
  local w, h, flags = love.window.getMode()
  local scale, ox, oy = Scale.compute(w, h, BASE_W, BASE_H)
  local lines = {
    "project=vaniaslice stack=S1 love=11.5",
    "renderer=" .. tostring(name) .. " | " .. tostring(version) .. " | " .. tostring(vendor) .. " | " .. tostring(device),
    "window=" .. tostring(w) .. "x" .. tostring(h) .. " vsync=" .. tostring(flags and flags.vsync),
    "canvas=" .. BASE_W .. "x" .. BASE_H .. " scale=" .. tostring(scale) .. " offset=" .. tonumber(ox) .. "," .. tonumber(oy),
    "joystick_count=" .. #love.joystick.getJoysticks(),
    "input_mode=" .. tostring(input and input.mode),
    "room=" .. tostring(room_id) .. " entities=" .. #entities,
    "autoplay=" .. tostring(autoplay),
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
  if not probe.written and probe.elapsed >= math.max(2.0, probe.duration - 1.0) then
    probe.written = true
    local lines = probe.lines
    lines[#lines + 1] = "fps=" .. tostring(love.timer.getFPS())
    lines[#lines + 1] = "lua_mem_kb=" .. tostring(math.floor(collectgarbage("count")))
    lines[#lines + 1] = "state=" .. tostring(state) .. " kills=" .. tostring(kills) .. " deaths=" .. tostring(deaths)
    lines[#lines + 1] = "hp=" .. tostring(player and player.hp) .. " room=" .. tostring(room_id) .. " entities=" .. #entities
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

function love.load(args)
  love.graphics.setDefaultFilter("nearest", "nearest")
  hud_font = love.graphics.newFont(8)
  title_font = love.graphics.newFont(12)
  canvas = love.graphics.newCanvas(BASE_W, BASE_H)
  canvas:setFilter("nearest", "nearest")

  local args_list = args or {}
  probe.enabled = false
  autoplay = os.getenv("R36S_AUTOPLAY") == "1"
  local arg_index = 1
  while arg_index <= #args_list do
    local value = args_list[arg_index]
    if value == "--probe" then
      probe.enabled = true
    elseif value == "--autoplay" then
      autoplay = true
    elseif value == "--probe-secs" and args_list[arg_index + 1] then
      local seconds = tonumber(args_list[arg_index + 1])
      if seconds and seconds >= 2 and seconds <= 300 then probe.duration = seconds end
      arg_index = arg_index + 1
    end
    arg_index = arg_index + 1
  end
  if os.getenv("R36S_PROBE") == "1" then probe.enabled = true end

  saved = Save.load()
  runs = tonumber(saved:get("runs", 0)) or 0
  best_time = tonumber(saved:get("best_time", nil))
  if best_time and (best_time ~= best_time or best_time <= 0) then best_time = nil end

  local js = love.joystick.getJoysticks()[1]
  input = Input.new(js)
  audio = Audio.new()

  kills, deaths, elapsed = 0, 0, 0
  killed = {}
  player = nil
  state = "play"
  player = new_player(0, 0)
  enter_room("entrance", "left")
  player.x, player.y = room.left_spawn.x, room.left_spawn.y
  hud_hint_timer = 6.0

  if probe.enabled then start_probe(args_list) end
end

function love.update(dt)
  -- Cap explícito de 60 fps medido inicio-a-inicio (no depender solo de vsync:
  -- en ROCKNIX nightly vsync dejaba correr a ~73 fps). Si vsync ya limita, no duerme.
  local now = love.timer.getTime()
  if frame_started_at > 0 then
    local elapsed = now - frame_started_at
    if elapsed < FRAME_CAP then
      love.timer.sleep(FRAME_CAP - elapsed)
      now = love.timer.getTime()
    end
  end
  frame_started_at = now
  dt = math.min(dt, 1 / 30)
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
    elapsed = elapsed + dt
    hud_hint_timer = math.max(0, hud_hint_timer - dt)
    update_entities(dt)
    update_player(dt)
  elseif state == "pause" then
    if input:pressed("pause") then
      state = "play"
      audio:play("blip")
    elseif input:pressed("back") then
      persist()
      love.event.quit(0)
    end
  elseif state == "goal" then
    if input:pressed("pause") or input:pressed("back") then
      persist()
      love.event.quit(0)
    end
  end

  if state == "play" and input:pressed("pause") then
    state = "pause"
    audio:play("blip")
  end

  cam_x = clamp(player.x + player.w / 2 - BASE_W / 2, 0, room.width * TS - BASE_W)
end

local function draw_background()
  love.graphics.setColor(0.045, 0.05, 0.09, 1)
  love.graphics.rectangle("fill", 0, 0, BASE_W, BASE_H)
  love.graphics.setColor(0.14, 0.16, 0.28, 1)
  love.graphics.circle("fill", 252 - cam_x * 0.18, 48, 22)
  love.graphics.setColor(0.08, 0.085, 0.15, 1)
  for i = 0, 5 do
    local x = i * 86 - (cam_x * 0.35) % 86
    love.graphics.rectangle("fill", x, 66, 46, BASE_H - 66)
    love.graphics.setColor(0.06, 0.065, 0.12, 1)
    love.graphics.rectangle("fill", x + 8, 80, 30, 18)
    love.graphics.setColor(0.08, 0.085, 0.15, 1)
  end
end

local function draw_world()
  local x0 = math.floor(cam_x / TS)
  local x1 = math.floor((cam_x + BASE_W - 1) / TS)
  for ty = 0, room.height - 1 do
    local row = room.rows[ty + 1]
    for tx = x0, x1 do
      local c = row:sub(tx + 1, tx + 1)
      local sx, sy = tx * TS, ty * TS
      if c == "#" then
        love.graphics.setColor(0.16, 0.14, 0.24, 1)
        love.graphics.rectangle("fill", sx, sy, TS, TS)
        love.graphics.setColor(0.23, 0.20, 0.34, 1)
        love.graphics.rectangle("fill", sx, sy, TS, 3)
      elseif c == "=" then
        love.graphics.setColor(0.42, 0.26, 0.13, 1)
        love.graphics.rectangle("fill", sx, sy, TS, 5)
        love.graphics.setColor(0.62, 0.40, 0.20, 1)
        love.graphics.rectangle("fill", sx, sy, TS, 2)
      elseif c == "^" then
        love.graphics.setColor(0.78, 0.80, 0.9, 1)
        love.graphics.polygon("fill", sx, sy + TS, sx + 4, sy + 4, sx + 8, sy + TS)
        love.graphics.polygon("fill", sx + 8, sy + TS, sx + 12, sy + 4, sx + 16, sy + TS)
      end
    end
  end

  for _, ex in ipairs(room.exits or {}) do
    love.graphics.setColor(0.75, 0.58, 0.22, 0.9)
    love.graphics.rectangle("line", ex.x + 4, ex.y + ex.h - 40, ex.w - 8, 40)
    love.graphics.setColor(0.05, 0.04, 0.03, 0.8)
    love.graphics.rectangle("fill", ex.x + 8, ex.y + ex.h - 36, ex.w - 16, 36)
  end
  if room.goal then
    local g = room.goal
    love.graphics.setColor(0.45, 0.4, 0.35, 1)
    love.graphics.rectangle("fill", g.x + 4, g.y + g.h - 18, g.w - 8, 18)
    love.graphics.setColor(0.9, 0.45, 0.15, 0.9 + 0.1 * math.sin(elapsed * 8))
    love.graphics.rectangle("fill", g.x + g.w / 2 - 4, g.y + 4, 8, 14)
    love.graphics.setColor(1, 0.85, 0.4, 1)
    love.graphics.rectangle("fill", g.x + g.w / 2 - 2, g.y, 4, 6)
  end

  for _, e in ipairs(entities) do
    if e.kind == "walker" then
      if e.hurt > 0 then love.graphics.setColor(1, 1, 1, 1) else love.graphics.setColor(0.72, 0.18, 0.2, 1) end
      love.graphics.rectangle("fill", e.x, e.y, e.w, e.h)
      love.graphics.setColor(0.12, 0.05, 0.05, 1)
      love.graphics.rectangle("fill", e.x + (e.dir > 0 and e.w - 5 or 2), e.y + 3, 3, 3)
    else
      if e.hurt > 0 then love.graphics.setColor(1, 1, 1, 1) else love.graphics.setColor(0.55, 0.35, 0.75, 1) end
      local flap = (math.floor(e.t * 10) % 2 == 0) and 3 or 5
      love.graphics.rectangle("fill", e.x, e.y, e.w, e.h)
      love.graphics.rectangle("fill", e.x - 3, e.y - flap + 4, 4, 3)
      love.graphics.rectangle("fill", e.x + e.w - 1, e.y - flap + 4, 4, 3)
      love.graphics.setColor(1, 0.9, 0.4, 1)
      love.graphics.rectangle("fill", e.x + 3, e.y + 2, 2, 2)
      love.graphics.rectangle("fill", e.x + 6, e.y + 2, 2, 2)
    end
  end

  local p = player
  if not (p.invuln > 0 and math.floor(elapsed * 20) % 2 == 0) then
    love.graphics.setColor(0.22, 0.55, 0.85, 1)
    love.graphics.rectangle("fill", p.x, p.y, p.w, p.h)
    love.graphics.setColor(0.85, 0.75, 0.55, 1)
    love.graphics.rectangle("fill", p.x + (p.facing > 0 and p.w - 3 or 0), p.y + 2, 3, 4)
    love.graphics.setColor(0.12, 0.25, 0.45, 1)
    love.graphics.rectangle("fill", p.x + 1, p.y + p.h - 4, p.w - 2, 4)
  end
  if p.attack_timer > 0 then
    local wx = (p.facing > 0) and (p.x + p.w) or (p.x - ATTACK_W)
    local wy = p.y + 5 + math.sin(elapsed * 60) * 1.2
    love.graphics.setColor(0.95, 0.90, 0.72, 1)
    love.graphics.rectangle("fill", wx, wy, ATTACK_W, 2)
    love.graphics.rectangle("fill", wx + ATTACK_W - 3, wy - 3, 3, 8)
  end
end

local function center_text(font, text, y, color)
  love.graphics.setFont(font)
  love.graphics.setColor(color[1], color[2], color[3], color[4] or 1)
  love.graphics.printf(text, 0, y, BASE_W, "center")
end

local function draw_hud()
  local p = player
  love.graphics.setFont(hud_font)
  love.graphics.setColor(0.95, 0.95, 1, 1)
  love.graphics.print(room.name, 6, 4)
  love.graphics.setColor(0.85, 0.85, 0.9, 1)
  love.graphics.printf("MATES " .. tostring(kills), 0, 4, BASE_W - 6, "right")
  -- Barra de vida
  love.graphics.setColor(0.1, 0.1, 0.12, 0.9)
  love.graphics.rectangle("fill", 5, 15, 72, 8)
  love.graphics.setColor(0.85, 0.85, 0.9, 1)
  love.graphics.rectangle("line", 6, 16, 70, 6)
  local frac = clamp(p.hp / PLAYER_MAX_HP, 0, 1)
  love.graphics.setColor(0.85, 0.20, 0.22, 1)
  love.graphics.rectangle("fill", 7, 17, math.floor(68 * frac), 4)
  if best_time then
    love.graphics.setColor(0.75, 0.78, 0.85, 1)
    love.graphics.print("MEJOR " .. format_time(best_time), 6, 26)
  end
  if hud_hint_timer > 0 then
    love.graphics.setColor(0.8, 0.82, 0.9, 0.85)
    love.graphics.printf("A: saltar  X: atacar  Start: pausa", 0, BASE_H - 12, BASE_W, "center")
  end
end

local function draw_overlays()
  if state == "pause" then
    love.graphics.setColor(0, 0, 0, 0.68)
    love.graphics.rectangle("fill", 0, 0, BASE_W, BASE_H)
    center_text(title_font, "PAUSA", 76, { 1, 1, 1, 1 })
    center_text(hud_font, "Start / P : continuar", 112, { 0.85, 0.88, 0.95, 1 })
    center_text(hud_font, "Select / Esc : salir", 128, { 0.85, 0.88, 0.95, 1 })
    center_text(hud_font, "Fn+Start (mando) : salir", 144, { 0.6, 0.62, 0.7, 1 })
  elseif state == "goal" then
    love.graphics.setColor(0, 0, 0, 0.72)
    love.graphics.rectangle("fill", 0, 0, BASE_W, BASE_H)
    center_text(title_font, "SLICE COMPLETADA", 68, { 1, 0.9, 0.55, 1 })
    center_text(hud_font, "Tiempo: " .. format_time(elapsed), 108, { 1, 1, 1, 1 })
    center_text(hud_font, "Enemigos: " .. tostring(kills) .. "   Muertes: " .. tostring(deaths), 124, { 1, 1, 1, 1 })
    if best_time then
      center_text(hud_font, "Mejor: " .. format_time(best_time), 140, { 0.8, 0.9, 1, 1 })
    end
    center_text(hud_font, "Start / P / Select : salir", 170, { 0.85, 0.88, 0.95, 1 })
  end
end

function love.draw()
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0.045, 0.05, 0.09, 1)
  draw_background()
  love.graphics.push()
  love.graphics.translate(-math.floor(cam_x), 0)
  draw_world()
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
