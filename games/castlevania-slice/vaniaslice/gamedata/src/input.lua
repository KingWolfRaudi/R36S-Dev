-- Capa de input portable: acciones lógicas sobre teclado + mando SDL.
-- En R36S el mando llega como GameController (mapeo del CFW vía PortMaster);
-- en PC/Steam Deck/Android/iOS SDL usa su gamecontrollerdb.
-- Layout elegido: A (derecha, logical "a") = saltar; X (arriba, logical "x") = atacar;
-- Start = pausa; Back/Select = atrás (salir desde pausa). Reasignable en el futuro.
local Util = require("src.util")

local Input = {}
Input.__index = Input

local DEADZONE = 0.04

local KEYS = {
  left = { "left", "a" },
  right = { "right", "d" },
  up = { "up", "w" },
  down = { "down", "s" },
  jump = { "z", "space", "c" },
  attack = { "x", "j", "v" },
  pause = { "p", "return", "kpenter" },
  back = { "escape", "backspace" },
}

local GAMEPAD_BUTTON = {
  jump = "a",
  attack = "x",
  pause = "start",
  back = "back",
}

-- Fallback crudo (mando no reconocido por SDL GameController): índices 1-based.
local RAW_BUTTONS = { jump = 1, attack = 3, pause = 9, back = 8 }

local EDGE_ACTIONS = { "jump", "attack", "pause", "back" }

function Input.new(joystick)
  local self = setmetatable({
    joystick = joystick,
    mode = "keyboard",
    cur = {},
    prev = {},
    quit_requested = false,
  }, Input)
  if joystick then
    local ok, is_gp = pcall(function() return joystick:isGamepad() end)
    self.mode = (ok and is_gp) and "gamepad" or "raw"
  end
  for _, action in ipairs(EDGE_ACTIONS) do
    self.cur[action] = false
    self.prev[action] = false
  end
  return self
end

function Input:key_down(action)
  local keys = KEYS[action]
  if not keys then return false end
  for _, key in ipairs(keys) do
    if love.keyboard.isDown(key) then return true end
  end
  return false
end

function Input:pad_down(action)
  local js = self.joystick
  if not js then return false end
  if self.mode == "gamepad" then
    local button = GAMEPAD_BUTTON[action]
    return button ~= nil and js:isGamepadDown(button) or false
  elseif self.mode == "raw" then
    local button = RAW_BUTTONS[action]
    return button ~= nil and js:isDown(button) or false
  end
  return false
end

function Input:down(action)
  return self:key_down(action) or self:pad_down(action)
end

-- Devuelve -1 (izquierda), 0 o 1 (derecha).
function Input:move_x()
  local x = 0
  if self:key_down("left") then x = x - 1 end
  if self:key_down("right") then x = x + 1 end
  local js = self.joystick
  if js then
    if self.mode == "gamepad" then
      x = x + Util.normalize_axis(js:getGamepadAxis("leftx"), DEADZONE)
      if js:isGamepadDown("dpleft") then x = x - 1 end
      if js:isGamepadDown("dpright") then x = x + 1 end
    else
      local n = js:getAxisCount()
      if n >= 1 then x = x + Util.normalize_axis(js:getAxis(1), DEADZONE) end
    end
  end
  if x < 0 then return -1 elseif x > 0 then return 1 end
  return 0
end

function Input:update()
  for _, action in ipairs(EDGE_ACTIONS) do
    self.prev[action] = self.cur[action]
    self.cur[action] = self:down(action)
  end
  local js = self.joystick
  local combo = false
  if js and self.mode == "gamepad" then
    combo = js:isGamepadDown("guide") and js:isGamepadDown("start")
  end
  -- Salida de teclado en escritorio: Ctrl+Q (útil sin mando en PC).
  if love.keyboard.isDown("lctrl", "rctrl") and love.keyboard.isDown("q") then
    combo = true
  end
  self.quit_requested = combo
end

function Input:pressed(action)
  return self.cur[action] == true and self.prev[action] ~= true
end

return Input
