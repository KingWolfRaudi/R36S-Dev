-- Utilidades puras (sin dependencias de LÖVE): testeables con Lua 5.1+/LuaJIT.
local Util = {}

function Util.clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

-- Normaliza un eje crudo a [-1, 1] con deadzone y reescalado.
-- Valores no finitos o deadzone inválida -> 0 (fail-closed).
function Util.normalize_axis(raw, deadzone)
  if type(raw) ~= "number" or raw ~= raw or raw == math.huge or raw == -math.huge then
    return 0
  end
  if type(deadzone) ~= "number" or deadzone ~= deadzone or deadzone == math.huge or deadzone == -math.huge then
    return 0
  end
  local dz = math.max(0, math.min(0.95, deadzone))
  local value = math.max(-1, math.min(1, raw))
  local mag = math.abs(value)
  if mag < dz then return 0 end
  local scaled = math.min(1, (mag - dz) / (1 - dz))
  if value < 0 then return -scaled end
  return scaled
end

-- Limita la magnitud del vector a 1 (diagonal no más rápida). No finitos -> 0.
function Util.clamp_vector(x, y)
  local function finite(n) return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge end
  if not finite(x) or not finite(y) then return 0, 0 end
  local len = math.sqrt(x * x + y * y)
  if len > 1 then return x / len, y / len end
  return x, y
end

return Util
