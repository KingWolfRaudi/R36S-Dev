-- Carrera por doble pulsacion: manteniendo la direccion tras pulsarla dos veces
-- seguidas (dentro de la ventana) se corre; al soltar o cambiar de direccion se
-- vuelve a caminar. Logica pura, sin LOVE.
local Sprint = {}
Sprint.__index = Sprint

function Sprint.new(window)
  return setmetatable({
    window = window or 0.28,
    t = 0,
    last_dir = 0,
    last_tap = -100,
    running = false,
    run_dir = 0,
  }, Sprint)
end

-- Reinicia todo (nueva run / nueva sala).
function Sprint:reset()
  self.running = false
  self.run_dir = 0
  self.last_dir = 0
  self.last_tap = -100
end

-- Cancela la carrera en curso sin borrar la ultima pulsacion (golpes, etc.).
function Sprint:cancel()
  self.running = false
  self.run_dir = 0
end

-- move: -1, 0 o 1 (direccion actual); dt en segundos;
-- new_press: true solo en el frame en que se acaba de pulsar una direccion.
-- Devuelve running (boolean).
function Sprint:update(move, dt, new_press)
  self.t = self.t + (dt or 0)
  if move == 0 then
    self.running = false
    self.run_dir = 0
    return false
  end
  if new_press then
    if self.last_dir == move and (self.t - self.last_tap) <= self.window then
      self.running = true
      self.run_dir = move
    else
      self.running = false
      self.run_dir = 0
    end
    self.last_dir = move
    self.last_tap = self.t
  end
  if self.running and move ~= self.run_dir then
    self.running = false
    self.run_dir = 0
  end
  return self.running
end

return Sprint
