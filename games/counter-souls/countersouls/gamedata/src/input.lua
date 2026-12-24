-- Capa de input portable: acciones logicas sobre teclado + mando SDL.
-- En R36S el mando llega como GameController (mapeo del CFW via PortMaster).
-- Mapeo: A (derecha, logical "a") saltar/confirmar; X (arriba, logical "x")
-- atacar; B (abajo, "b") rodada/cerrar; Y (izquierda, "y") parry;
-- RB/LB habilidades; Start pausa; Back atras; Fn+Start (Guide+Start) sale.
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
  dash = { "lshift", "b", "k" },
  parry = { "e", "l" },
  ability = { "u", "g" },
  ward = { "i", "h" },
  interact = { "up", "w" },
  pause = { "p", "return", "kpenter" },
  back = { "escape", "backspace" },
}

local GAMEPAD_BUTTONS = {
  jump = { "a" },
  attack = { "x" },
  dash = { "b" },
  parry = { "y" },
  ability = { "rightshoulder" },
  ward = { "leftshoulder" },
  interact = {},
  pause = { "start" },
  back = { "back" },
}

-- Fallback crudo (mando no reconocido por SDL GameController): indices 1-based.
local RAW_BUTTONS = {
  jump = 1, attack = 3, dash = 2, parry = 4, ward = 5, ability = 6,
  pause = 9, back = 8, interact = 11,
}

local EDGE_ACTIONS = { "jump", "attack", "dash", "parry", "ability", "ward", "interact", "pause", "back" }

-- Eje de gamepad seguro (los dpad/triggers son ejes, no botones SDL).
local function pad_axis(js, name)
  local ok, value = pcall(function() return js:getGamepadAxis(name) end)
  if not ok or type(value) ~= "number" or value ~= value then return 0 end
  return value
end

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
    local buttons = GAMEPAD_BUTTONS[action]
    if not buttons then return false end
    for _, button in ipairs(buttons) do
      if js:isGamepadDown(button) then return true end
    end
    -- Gatillos y cruceta: SDL los expone como ejes, no como botones.
    if action == "ability" then
      return pad_axis(js, "triggerright") > 0.5
    elseif action == "ward" then
      return pad_axis(js, "triggerleft") > 0.5
    elseif action == "interact" then
      return pad_axis(js, "dpadup") > 0.5
    end
    return false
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
      if pad_axis(js, "dpadleft") < -0.5 then x = x - 1 end
      if pad_axis(js, "dpadright") > 0.5 then x = x + 1 end
    else
      local n = js:getAxisCount()
      if n >= 1 then x = x + Util.normalize_axis(js:getAxis(1), DEADZONE) end
    end
  end
  if x < 0 then return -1 elseif x > 0 then return 1 end
  return 0
end

-- Devuelve -1 (arriba), 0 o 1 (abajo), para menus.
function Input:vertical()
  local y = 0
  if self:key_down("up") then y = y - 1 end
  if self:key_down("down") then y = y + 1 end
  local js = self.joystick
  if js then
    if self.mode == "gamepad" then
      y = y + Util.normalize_axis(js:getGamepadAxis("lefty"), DEADZONE)
      if pad_axis(js, "dpadup") > 0.5 then y = y - 1 end
      if pad_axis(js, "dpaddown") > 0.5 then y = y + 1 end
    else
      local n = js:getAxisCount()
      if n >= 2 then y = y + Util.normalize_axis(js:getAxis(2), DEADZONE) end
    end
  end
  if y < 0 then return -1 elseif y > 0 then return 1 end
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
  -- Salida de teclado en escritorio: Ctrl+Q (util sin mando en PC).
  if love.keyboard.isDown("lctrl", "rctrl") and love.keyboard.isDown("q") then
    combo = true
  end
  self.quit_requested = combo
end

function Input:pressed(action)
  return self.cur[action] == true and self.prev[action] ~= true
end

return Input
