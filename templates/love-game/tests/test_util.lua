-- Tests de lógica pura (sin LÖVE). Ejecutar desde templates/love-game:
--   lua tests/test_util.lua   (Lua 5.1+, LuaJIT o Lua 5.4)
package.path = "./r36slovetemplate/gamedata/?.lua;./r36slovetemplate/gamedata/?/init.lua;" .. package.path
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
local function approx(a, b) return math.abs(a - b) < 1e-6 end

-- deadzone
check(Util.normalize_axis(0, 0.04) == 0, "centro -> 0")
check(Util.normalize_axis(0.039, 0.04) == 0, "dentro deadzone -> 0")
check(Util.normalize_axis(-0.039, 0.04) == 0, "deadzone negativo -> 0")
check(approx(Util.normalize_axis(0.52, 0.04), 0.5), "deadzone reescala positivo")
check(approx(Util.normalize_axis(-0.52, 0.04), -0.5), "deadzone reescala negativo")
check(Util.normalize_axis(1, 0.04) == 1, "extremo +1")
check(Util.normalize_axis(-1, 0.04) == -1, "extremo -1")
check(Util.normalize_axis(9, 0.04) == 1, "fuera de rango +")
check(Util.normalize_axis(-9, 0.04) == -1, "fuera de rango -")
check(Util.normalize_axis(0 / 0, 0.04) == 0, "NaN -> 0")
check(Util.normalize_axis(math.huge, 0.04) == 0, "inf -> 0")
check(Util.normalize_axis(0.5, 0 / 0) == 0, "deadzone NaN -> 0")
check(approx(Util.normalize_axis(0.99, 2), 0.8), "deadzone >1 se recorta a 0.95")
check(Util.normalize_axis("x", 0.04) == 0, "tipo inválido -> 0")

-- vector
local x, y = Util.clamp_vector(1, 1)
check(approx(math.sqrt(x * x + y * y), 1), "diagonal normalizada")
check(approx(x, y), "diagonal simétrica")
x, y = Util.clamp_vector(0.3, -0.4)
check(x == 0.3 and y == -0.4, "vector interior intacto")
x, y = Util.clamp_vector(0 / 0, 1)
check(x == 0 and y == 0, "vector NaN -> 0")
x, y = Util.clamp_vector(1, math.huge)
check(x == 0 and y == 0, "vector inf -> 0")

-- clamp
check(Util.clamp(5, 0, 3) == 3 and Util.clamp(-1, 0, 3) == 0 and Util.clamp(2, 0, 3) == 2, "clamp")

if failed > 0 then
  io.stderr:write(string.format("%d fallos, %d OK\n", failed, passed))
  os.exit(1)
end
print(string.format("OK: %d tests", passed))
