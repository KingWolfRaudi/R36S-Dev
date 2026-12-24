-- Enemigos de Nueva Tarsia: especificaciones y logica pura (sin LOVE).
-- La integracion con el mundo (colisiones, dano al jugador, dibujo) vive en
-- main.lua; aqui se actualizan estados, movimiento y disparos.
local Enemies = {}

local Physics = require("src.physics")

local GRAVITY = 700
local MAX_FALL = 320

Enemies.SPECS = {
  aldeano = {
    kind = "aldeano", w = 12, h = 14, hp = 2, frags = 2,
    windup = 0.38, attack_time = 0.14, cooldown = 1.0,
    chase_range = 90, speed = 24, attack_range = 20,
  },
  mastin = {
    kind = "mastin", w = 14, h = 10, hp = 2, frags = 2,
    windup = 0.32, lunge_time = 0.26, lunge_speed = 150, cooldown = 0.9,
    detect_range = 120, speed = 55, patrol_speed = 18,
  },
  fantasma = {
    kind = "fantasma", w = 14, h = 18, hp = 8, frags = 8,
    speed = 30, phase2_speed = 46,
    teleport = 2.4, teleport2 = 1.6,
    fire_time = 1.7, fire2 = 1.1,
    orb_speed = 68,
  },
}

function Enemies.spec(kind)
  return Enemies.SPECS[kind]
end

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

-- Crea un enemigo. x,y son la esquina superior izquierda. opts es opcional.
function Enemies.new(kind, x, y, opts)
  local spec = Enemies.SPECS[kind]
  if not spec then error("enemigo desconocido: " .. tostring(kind)) end
  opts = opts or {}
  local e = {
    kind = kind, x = x, y = y, w = spec.w, h = spec.h,
    vx = 0, vy = 0, on_ground = false,
    hp = spec.hp, max_hp = spec.hp,
    dir = opts.dir or -1,
    state = "idle", timer = 0, cooldown = 0, hit_done = false,
    stagger = 0, hurt = 0,
    home_x = opts.home_x or x, home_y = opts.home_y or y,
  }
  if kind == "fantasma" then
    e.t = 0
    e.teleport_t = spec.teleport * 0.7
    e.fire_t = spec.fire_time * 0.6
    e.phase = 1
    e.enraged = false
  end
  return e
end

-- Empuja/aturde al enemigo (parry o golpe fuerte). Cancela ataques en curso.
function Enemies.stagger(e, duration)
  e.state = "idle"
  e.timer = 0
  e.vx = 0
  e.hit_done = false
  e.cooldown = math.max(e.cooldown or 0, 0.35)
  e.stagger = math.max(e.stagger or 0, duration or 0.9)
end

-- Aplica dano. Devuelve true si el enemigo muere.
function Enemies.damage(e, dmg, from_x)
  if (e.hp or 0) <= 0 then return true end
  e.hp = e.hp - (dmg or 1)
  e.hurt = 0.12
  if e.kind == "fantasma" and not e.enraged and e.hp <= e.max_hp * 0.5 and e.hp > 0 then
    e.enraged = true
    e.phase = 2
  end
  if e.kind == "mastin" and from_x and (e.state == "idle" or e.state == "windup") then
    -- retroceso corto
    e.x = e.x + ((e.x + e.w / 2 >= from_x) and 3 or -3)
  end
  return e.hp <= 0
end

-- Rectangulo de golpe activo del enemigo, o nil.
function Enemies.attack_rect(e)
  if e.kind == "aldeano" and e.state == "attack" then
    local rx = (e.dir > 0) and (e.x + e.w - 2) or (e.x - 12 + 2)
    return rx, e.y + 3, 12, 10
  elseif e.kind == "mastin" and e.state == "lunge" then
    return e.x, e.y, e.w, e.h
  end
  return nil
end

local function move_ground(e, dt, ts, query)
  e.vy = math.min(MAX_FALL, e.vy + GRAVITY * dt)
  local ox = e.x
  Physics.move(e, dt, ts, query)
  if e.vx ~= 0 and math.abs(e.x - ox) < 0.001 then
    -- pared u obstaculo: invertir patrulla
    e.dir = -e.dir
    if e.state == "idle" then e.vx = e.dir * 16 end
  end
end

local function update_aldeano(e, dt, world)
  local spec = Enemies.SPECS.aldeano
  local p = world.player
  local pcx, pcy = p.x + p.w / 2, p.y + p.h / 2
  local ecx = e.x + e.w / 2
  local dx = pcx - ecx
  local dy = pcy - (e.y + e.h / 2)
  local adx = math.abs(dx)

  if e.state == "windup" then
    e.timer = e.timer - dt
    e.vx = 0
    if e.timer <= 0 then
      e.state = "attack"
      e.timer = spec.attack_time
      e.hit_done = false
    end
  elseif e.state == "attack" then
    e.timer = e.timer - dt
    e.vx = 0
    if e.timer <= 0 then
      e.state = "idle"
      e.cooldown = spec.cooldown
    end
  else
    if adx < spec.chase_range and math.abs(dy) < 36 then
      e.dir = (dx >= 0) and 1 or -1
      e.vx = e.dir * spec.speed
      if adx < spec.attack_range and math.abs(dy) < 20 and e.cooldown <= 0 then
        e.state = "windup"
        e.timer = spec.windup
        e.vx = 0
        e.dir = (dx >= 0) and 1 or -1
      end
    else
      e.vx = e.dir * (spec.speed * 0.6)
    end
  end
  move_ground(e, dt, world.ts, world.query)
end

local function update_mastin(e, dt, world)
  local spec = Enemies.SPECS.mastin
  local p = world.player
  local pcx, pcy = p.x + p.w / 2, p.y + p.h / 2
  local ecx = e.x + e.w / 2
  local dx = pcx - ecx
  local dy = pcy - (e.y + e.h / 2)
  local adx = math.abs(dx)

  if e.state == "windup" then
    e.timer = e.timer - dt
    e.vx = 0
    if e.timer <= 0 then
      e.state = "lunge"
      e.timer = spec.lunge_time
      e.hit_done = false
      e.vx = e.dir * spec.lunge_speed
    end
  elseif e.state == "lunge" then
    e.timer = e.timer - dt
    e.vx = e.dir * spec.lunge_speed
    if e.timer <= 0 then
      e.state = "idle"
      e.vx = 0
      e.cooldown = spec.cooldown
    end
  else
    if adx < spec.detect_range and math.abs(dy) < 24 and e.cooldown <= 0 then
      e.state = "windup"
      e.timer = spec.windup
      e.dir = (dx >= 0) and 1 or -1
      e.vx = 0
    elseif adx < spec.detect_range * 1.5 then
      e.dir = (dx >= 0) and 1 or -1
      e.vx = e.dir * spec.speed
    else
      e.vx = e.dir * spec.patrol_speed
    end
  end
  move_ground(e, dt, world.ts, world.query)
end

local function update_fantasma(e, dt, world)
  local spec = Enemies.SPECS.fantasma
  local p = world.player
  local pcx, pcy = p.x + p.w / 2, p.y + p.h / 2
  e.t = e.t + dt
  local enraged = e.enraged
  local speed = enraged and spec.phase2_speed or spec.speed

  -- Deriva hacia una posicion cercana al jugador (al alcance de la garra).
  local side = e.dir >= 0 and 1 or -1
  local tx = pcx + side * 28 - e.w / 2
  local ty = pcy - 4 - e.h / 2
  local min_x = world.min_x or 8
  local max_x = world.max_x and (world.max_x - e.w) or ((world.width or 20) * (world.ts or 16) - e.w - 8)
  local min_y = world.min_y or 24
  local max_y = world.max_y and (world.max_y - e.h) or ((world.floor_y or 208) - e.h - 2)
  tx = clamp(tx, min_x, math.max(min_x, max_x))
  ty = clamp(ty, min_y, math.max(min_y, max_y))
  local dx = tx - e.x
  local dy = ty - e.y
  local dist = math.sqrt(dx * dx + dy * dy)
  if dist > 0.5 then
    local step = math.min(dist, speed * dt)
    e.x = e.x + dx / dist * step
    e.y = e.y + dy / dist * step
  end

  -- Teletransporte periodico alrededor del jugador.
  e.teleport_t = e.teleport_t - dt
  if e.teleport_t <= 0 then
    e.teleport_t = enraged and spec.teleport2 or spec.teleport
    e.dir = -e.dir
    local new_side = e.dir >= 0 and 1 or -1
    local offset_x = (world.rng and world.rng:int(30, 46) or 34) * new_side
    local nx = pcx + offset_x - e.w / 2
    local ny = pcy - 14 - e.h / 2 + (world.rng and world.rng:int(-6, 6) or 0)
    e.x = clamp(nx, min_x, math.max(min_x, max_x))
    e.y = clamp(ny, min_y, math.max(min_y, max_y))
    e.flash = 0.2
  end

  -- Disparo de orbes espectrales hacia el jugador.
  local was_ready = e.fire_t <= 0.32
  e.fire_t = e.fire_t - dt
  if e.fire_t <= 0 then
    e.fire_t = enraged and spec.fire2 or spec.fire_time
    e.flash = 0.18
    local ox = e.x + e.w / 2
    local oy = e.y + e.h / 2
    local tx2 = p.x + p.w / 2 - ox
    local ty2 = p.y + p.h / 2 - oy
    local len = math.sqrt(tx2 * tx2 + ty2 * ty2)
    if len > 0.001 then
      local function shoot(angle_offset)
        local c = math.cos(angle_offset)
        local s = math.sin(angle_offset)
        local ux = (tx2 * c - ty2 * s) / len
        local uy = (tx2 * s + ty2 * c) / len
        if world.on_orb then world.on_orb(ox, oy, ux * spec.orb_speed, uy * spec.orb_speed) end
      end
      if enraged then
        shoot(-0.22)
        shoot(0)
        shoot(0.22)
      else
        shoot(0)
      end
    end
  end
  if was_ready and e.fire_t > 0.32 then e.cast_flash = 0.3 end
end

-- Actualiza un enemigo. world = { player, ts, query, width, floor_y, rng, on_orb }.
function Enemies.update(e, dt, world)
  if (e.hp or 0) <= 0 then return end
  if e.hurt and e.hurt > 0 then e.hurt = math.max(0, e.hurt - dt) end
  if e.flash and e.flash > 0 then e.flash = math.max(0, e.flash - dt) end
  if e.cast_flash and e.cast_flash > 0 then e.cast_flash = math.max(0, e.cast_flash - dt) end
  if e.cooldown and e.cooldown > 0 then e.cooldown = math.max(0, e.cooldown - dt) end

  if e.stagger and e.stagger > 0 then
    e.stagger = math.max(0, e.stagger - dt)
    if e.kind == "fantasma" then
      -- flota sin desplazarse mientras esta aturdido
      return
    end
    e.vx = 0
    move_ground(e, dt, world.ts, world.query)
    return
  end

  if e.kind == "aldeano" then
    update_aldeano(e, dt, world)
  elseif e.kind == "mastin" then
    update_mastin(e, dt, world)
  elseif e.kind == "fantasma" then
    update_fantasma(e, dt, world)
  end
end

return Enemies
