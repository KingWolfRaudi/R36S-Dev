-- RNG determinista puro (Park-Miller), mismo resultado en Lua 5.1/5.4/LuaJIT.
local Rng = {}
Rng.__index = Rng

local MOD = 2147483647

function Rng.new(seed)
  local s = math.floor(tonumber(seed) or 1)
  if s ~= s or s == math.huge or s == -math.huge then s = 1 end
  s = s % MOD
  if s <= 0 then s = s + MOD - 1 end
  return setmetatable({ s = s }, Rng)
end

function Rng:next()
  self.s = (self.s * 48271) % MOD
  return self.s
end

-- float en [0, 1)
function Rng:float()
  return (self:next() - 1) / (MOD - 1)
end

-- entero en [lo, hi] inclusive
function Rng:int(lo, hi)
  if hi < lo then lo, hi = hi, lo end
  return lo + (self:next() - 1) % (hi - lo + 1)
end

function Rng:shuffle(list)
  for i = #list, 2, -1 do
    local j = self:int(1, i)
    list[i], list[j] = list[j], list[i]
  end
  return list
end

-- Hash estable de cadena a semilla de 31 bits (sin depender de os/time).
function Rng.hash_string(text)
  local h = 2166136261 % MOD
  for i = 1, #text do
    h = (h * 131 + text:byte(i)) % MOD
  end
  return h
end

return Rng
