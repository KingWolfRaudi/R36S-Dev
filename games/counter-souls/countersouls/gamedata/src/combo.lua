-- Combo de 3 garrazos (puro, sin LOVE): izquierda -> derecha -> pesado izquierda.
-- Mantener el ataque encadena automaticamente; pulsar durante un ataque queda en
-- buffer. Tras un ligero hay una ventana de gracia para continuar el combo.
local Combo = {}
Combo.__index = Combo

Combo.GRACE = 0.30          -- ventana tras un ligero para seguir el combo
Combo.BUFFER_DELAY = 0.02  -- evita buffear en el mismo frame en que arranca el ataque

Combo.STEPS = {
  {
    id = "left", anim = "attack_left", vfx = "light_up",
    windup = 0.05, active = 0.08, recovery = 0.11, duration = 0.24,
    damage_mult = 1, reach = 24, height = 10, y_offset = 5, lunge = 5, stagger = 0,
  },
  {
    id = "right", anim = "attack_right", vfx = "light_down",
    windup = 0.05, active = 0.08, recovery = 0.11, duration = 0.24,
    damage_mult = 1, reach = 24, height = 10, y_offset = 5, lunge = 5, stagger = 0,
  },
  {
    id = "heavy", anim = "attack_heavy", vfx = "heavy",
    windup = 0.14, active = 0.12, recovery = 0.20, duration = 0.46,
    damage_mult = 2, reach = 30, height = 13, y_offset = 4, lunge = 11, stagger = 0.30,
  },
}

function Combo.new()
  return setmetatable({
    step = 0, elapsed = 0, buffered = false, grace = 0, next_step = 0,
  }, Combo)
end

function Combo:reset()
  self.step = 0
  self.elapsed = 0
  self.buffered = false
  self.grace = 0
  self.next_step = 0
end

-- Cancela el combo en curso (rodada, golpe recibido). No abre ventana de gracia.
function Combo:cancel()
  self:reset()
end

function Combo:current()
  if self.step > 0 then return Combo.STEPS[self.step] end
  return nil
end

function Combo:start(step)
  self.step = step
  self.elapsed = 0
  self.buffered = false
  self.grace = 0
  self.next_step = 0
end

-- Ventana activa (donde el golpe conecta).
function Combo:is_active()
  local s = self:current()
  if not s then return false end
  return self.elapsed >= s.windup and self.elapsed < s.windup + s.active
end

-- Durante viento + activo el lobo no puede girar (el golpe ya va en attack_dir).
function Combo:locks_facing()
  local s = self:current()
  if not s then return false end
  return self.elapsed < s.windup + s.active
end

-- Se puede girar en reposo, gracia y recuperacion (entre garrazos).
function Combo:allows_turn()
  return not self:locks_facing()
end

-- Actualiza el combo. want_attack = boton de ataque mantenido/pulsado este frame.
-- Devuelve el numero de paso (1..3) si ha arrancado un ataque nuevo, o nil.
function Combo:update(dt, want_attack)
  dt = dt or 0
  if self.step > 0 then
    local s = Combo.STEPS[self.step]
    self.elapsed = self.elapsed + dt
    if want_attack and not self.buffered and self.elapsed >= Combo.BUFFER_DELAY then
      self.buffered = true
    end
    if self.elapsed >= s.duration then
      if self.buffered then
        local nxt = (self.step < 3) and (self.step + 1) or 1
        self:start(nxt)
        return nxt
      end
      local finished = self.step
      self.step = 0
      self.elapsed = 0
      self.buffered = false
      if finished < 3 then
        self.grace = Combo.GRACE
        self.next_step = finished + 1
      else
        self.grace = 0
        self.next_step = 0
      end
    end
    return nil
  end

  -- En reposo o en ventana de gracia
  if self.grace > 0 then
    if want_attack then
      local nxt = self.next_step
      self:start(nxt)
      return nxt
    end
    self.grace = self.grace - dt
    if self.grace <= 0 then
      self.grace = 0
      self.next_step = 0
    end
    return nil
  end
  if want_attack then
    self:start(1)
    return 1
  end
  return nil
end

return Combo
