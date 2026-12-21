-- Plantilla R36S · Stack S1 (LÖVE 11.5 + SDL2 + OpenGL ES)
-- 640x480, 60 fps con vsync, guardado atómico, mando con calibración fallback,
-- salida Fn+Start. Sin assets externos: todo se dibuja/genera en runtime.
local Input = require("src.input")
local Save = require("src.save")

local WIDTH, HEIGHT = 640, 480
local PLAYER_RADIUS = 10
local TARGET_RADIUS = 16
local PLAYER_SPEED = 190
local MAX_DT = 0.1
local SAVE_EVERY_SECS = 2.0

local saved
local input
local beep
local stress
local save_timer = 0
local probe = { enabled = false, elapsed = 0, lines = {} }

local game = {
  player = { x = WIDTH / 2, y = HEIGHT / 2 },
  target = { x = 480, y = 160 },
  score = 0,
  best = 0,
  save_dirty = false,
}

local function has_arg(args, wanted)
  if type(args) ~= "table" then return false end
  for _, value in ipairs(args) do
    if value == wanted then return true end
  end
  return false
end

local function new_target()
  game.target.x = love.math.random(TARGET_RADIUS + 24, WIDTH - TARGET_RADIUS - 24)
  game.target.y = love.math.random(TARGET_RADIUS + 56, HEIGHT - TARGET_RADIUS - 24)
end

local function make_beep()
  local rate = 44100
  local samples = math.floor(rate * 0.07)
  local data = love.sound.newSoundData(samples, rate, 16, 1)
  for i = 0, samples - 1 do
    local t = i / rate
    local env = 1 - (i / samples)
    data:setSample(i, math.sin(2 * math.pi * 880 * t) * 0.35 * env)
  end
  return love.audio.newSource(data, "static")
end

local function mark_dirty()
  game.save_dirty = true
end

local function persist()
  if not game.save_dirty then return end
  local ok, err = saved:flush()
  if not ok then
    print("aviso: no se pudo guardar: " .. tostring(err))
  else
    game.save_dirty = false
  end
end

local function start_probe(joysticks, joystick)
  probe.enabled = true
  probe.elapsed = 0
  probe.duration = 4
  local requested = tonumber(os.getenv("R36S_PROBE_SECS"))
  if requested and requested >= 2 and requested <= 300 then probe.duration = requested end
  probe.beep_played = false
  probe.shot = false
  probe.written = false
  probe.quit = false

  local name, version, vendor, device = love.graphics.getRendererInfo()
  local w, h, flags = love.window.getMode()
  local lines = {
    "stack=S1 love=11.5",
    "renderer=" .. tostring(name) .. " | " .. tostring(version) .. " | " .. tostring(vendor) .. " | " .. tostring(device),
    "window=" .. tostring(w) .. "x" .. tostring(h) .. " vsync=" .. tostring(flags and flags.vsync),
    "joystick_count=" .. #joysticks,
    "input_mode=" .. tostring(input and input.mode),
    "save_dir=" .. love.filesystem.getSaveDirectory(),
  }
  if joystick then
    local ok_gp, is_gp = pcall(function() return joystick:isGamepad() end)
    local ok_map, mapping = pcall(function() return love.joystick.getGamepadMappingString(joystick:getGUID()) end)
    lines[#lines + 1] = "joystick_name=" .. tostring(joystick:getName())
    lines[#lines + 1] = "joystick_guid=" .. tostring(joystick:getGUID())
    lines[#lines + 1] = "joystick_is_gamepad=" .. tostring(ok_gp and is_gp)
    lines[#lines + 1] = "joystick_buttons=" .. tostring(joystick:getButtonCount())
      .. " axes=" .. tostring(joystick:getAxisCount())
      .. " hats=" .. tostring(joystick:getHatCount())
    lines[#lines + 1] = "joystick_mapping=" .. tostring(ok_map and mapping or "n/a")
  end
  probe.lines = lines
end

local function update_probe(dt)
  probe.elapsed = probe.elapsed + dt
  if not probe.beep_played and probe.elapsed >= 1.0 then
    probe.beep_played = true
    beep:play()
    probe.beep_playing = beep:isPlaying()
  end
  if not probe.shot and probe.elapsed >= 2.0 then
    probe.shot = true
    local ok, err = pcall(function() love.graphics.captureScreenshot("probe.png") end)
    probe.shot_ok = ok
    probe.shot_err = err
  end
  if not probe.written and probe.elapsed >= math.max(2.0, probe.duration - 1.0) then
    probe.written = true
    local lines = probe.lines
    local stats = love.graphics.getStats()
    lines[#lines + 1] = "fps=" .. tostring(love.timer.getFPS())
    lines[#lines + 1] = "draw_calls=" .. tostring(stats and stats.drawcalls or "n/a")
    lines[#lines + 1] = "lua_mem_kb=" .. tostring(math.floor(collectgarbage("count")))
    lines[#lines + 1] = "audio_beep_playing=" .. tostring(probe.beep_playing)
    lines[#lines + 1] = "screenshot_ok=" .. tostring(probe.shot_ok) .. " err=" .. tostring(probe.shot_err)
    lines[#lines + 1] = "best=" .. tostring(game.best)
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
  love.graphics.setBackgroundColor(0.06, 0.07, 0.10)
  love.math.setRandomSeed(os.time())

  saved = Save.load()
  game.best = saved:get("best", 0)
  if type(game.best) ~= "number" then game.best = 0 end

  local joysticks = love.joystick.getJoysticks()
  local joystick = joysticks[1]
  input = Input.new(joystick, saved, { calibrate = has_arg(args, "--calibrate") })
  input.on_bind = function(action, button)
    saved:set("controls." .. action, button)
  end
  input.on_calibration_done = function()
    mark_dirty()
    persist()
  end

  beep = make_beep()
  new_target()
  if os.getenv("R36S_STRESS") == "1" then
    stress = require("src.stress").new()
  end
  local probe_requested = has_arg(args, "--probe") or os.getenv("R36S_PROBE") == "1"
  if probe_requested then start_probe(joysticks, joystick) end
end

function love.update(dt)
  dt = math.min(dt, MAX_DT)
  input:update(dt)

  if input.quit_requested then
    love.event.quit(0)
    return
  end

  if probe.enabled then
    update_probe(dt)
    if probe.quit then return end
  end

  if input:is_calibrating() then
    if love.keyboard.isDown("escape") then input:cancel_calibration() end
    return
  end

  if stress then
    stress:update(dt)
  else
    local dx, dy = input:axis()
    local p = game.player
    p.x = math.max(PLAYER_RADIUS, math.min(WIDTH - PLAYER_RADIUS, p.x + dx * PLAYER_SPEED * dt))
    p.y = math.max(PLAYER_RADIUS + 24, math.min(HEIGHT - PLAYER_RADIUS, p.y + dy * PLAYER_SPEED * dt))

    local tx, ty = game.target.x - p.x, game.target.y - p.y
    if tx * tx + ty * ty <= (PLAYER_RADIUS + TARGET_RADIUS) ^ 2 then
      game.score = game.score + 1
      if game.score > game.best then
        game.best = game.score
        saved:set("best", game.best)
        mark_dirty()
      end
      beep:stop()
      beep:play()
      new_target()
    end
  end

  save_timer = save_timer + dt
  if save_timer >= SAVE_EVERY_SECS then
    save_timer = 0
    persist()
  end
end

local function draw_hud()
  local renderer_name, renderer_version = love.graphics.getRendererInfo()
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.print("R36S · S1 LOVE 11.5 · 640x480", 12, 10)
  love.graphics.print(string.format("Puntos: %d   Mejor: %d", game.score, game.best), 12, 30)
  if stress then
    love.graphics.print(
      string.format("STRESS: %d entidades + %d particulas", #stress.entities, #stress.particles),
      12,
      50
    )
  end
  love.graphics.setColor(0.75, 0.8, 0.9, 1)
  love.graphics.print("Mueve: cruceta/stick/teclado  ·  Salir: Fn+Start (Esc en PC)", 12, HEIGHT - 24)
  love.graphics.print(
    string.format("FPS: %d   GL: %s %s", love.timer.getFPS(), tostring(renderer_name), tostring(renderer_version):sub(1, 32)),
    12,
    HEIGHT - 42
  )
end

local function draw_calibration()
  local label, index, total = input:prompt()
  if not label then return end
  love.graphics.setColor(0, 0, 0, 0.72)
  love.graphics.rectangle("fill", 0, 0, WIDTH, HEIGHT)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.printf("Calibrando mando (" .. index .. "/" .. total .. ")", 0, 150, WIDTH, "center")
  love.graphics.printf("Pulsa " .. label, 0, 190, WIDTH, "center")
  love.graphics.setColor(0.75, 0.8, 0.9, 1)
  love.graphics.printf("Esc cancela (teclado sigue disponible)", 0, 230, WIDTH, "center")
  if input.message then
    love.graphics.setColor(1, 0.5, 0.4, 1)
    love.graphics.printf(input.message, 0, 270, WIDTH, "center")
  end
end

function love.draw()
  if stress then
    stress:draw()
  else
    local p = game.player
    local t = game.target

    love.graphics.setColor(0.95, 0.75, 0.25, 1)
    love.graphics.circle("fill", t.x, t.y, TARGET_RADIUS)
    love.graphics.setColor(0.35, 0.85, 0.95, 1)
    love.graphics.rectangle("fill", p.x - PLAYER_RADIUS, p.y - PLAYER_RADIUS, PLAYER_RADIUS * 2, PLAYER_RADIUS * 2)
  end

  draw_hud()
  if input:is_calibrating() then draw_calibration() end
end

function love.joystickpressed(_joystick, button)
  if input then input:joystickpressed(button) end
end

function love.focus(focused)
  if not focused and beep then beep:stop() end
end

function love.quit()
  if saved then persist() end
  return false
end
