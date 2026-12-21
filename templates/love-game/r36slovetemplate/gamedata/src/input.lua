-- Input R36S: teclado (dev en PC) + mando por SDL2 (LÖVE 11.5).
--
-- Si SDL reconoce el mando como GameController (PortMaster exporta
-- SDL_GAMECONTROLLERCONFIG), usa botones/ejes lógicos. Si no, usa botones
-- crudos y calibra una vez por pantalla; los índices se guardan en
-- controls.<accion> del save.
local Util = require("src.util")

local Input = {}
Input.__index = Input

local DEADZONE = 0.04 -- 64/1800 ≈ 0.0356

local ACTIONS = { "a", "b", "x", "y", "start", "select", "fn" }
local LABELS = { a = "A", b = "B", x = "X", y = "Y", start = "START", select = "SELECT", fn = "FN" }
local GAMEPAD_BUTTON = { a = "a", b = "b", x = "x", y = "y", start = "start", select = "back", fn = "guide" }
local KEYS = {
  left = { "left", "a" }, right = { "right", "d" },
  up = { "up", "w" }, down = { "down", "s" },
  a = { "z", "space" }, b = { "x" }, start = { "return", "kpenter" },
  select = { "rshift", "tab" }, fn = { "lshift" },
}

Input.ACTIONS = ACTIONS
Input.LABELS = LABELS
Input.DEADZONE = DEADZONE

function Input.new(joystick, save, opts)
  opts = opts or {}
  local self = setmetatable({
    joystick = joystick,
    mode = "keyboard",
    bindings = {},
    calibration = false,
    calibration_index = 1,
    message = nil,
    quit_requested = false,
    on_bind = nil,
    on_calibration_done = nil,
  }, Input)

  if save then
    for _, action in ipairs(ACTIONS) do
      local button = save:get("controls." .. action, nil)
      if type(button) == "number" and button == math.floor(button) and button >= 1 then
        self.bindings[action] = button
      end
    end
  end

  if joystick then
    local ok, is_gamepad = pcall(function() return joystick:isGamepad() end)
    if ok and is_gamepad then
      self.mode = "gamepad"
    else
      self.mode = "raw"
      local button_count = joystick:getButtonCount()
      local complete = true
      for _, action in ipairs(ACTIONS) do
        local button = self.bindings[action]
        if not button or button > button_count then
          complete = false
          self.bindings[action] = nil
        end
      end
      if opts.calibrate or not complete then
        self:start_calibration()
      end
    end
  end

  return self
end

function Input:start_calibration()
  if self.mode ~= "raw" then return end
  self.calibration = true
  self.calibration_index = 1
  self.message = nil
  self.bindings = {}
end

function Input:cancel_calibration()
  self.calibration = false
  self.message = nil
end

function Input:is_calibrating()
  return self.calibration == true
end

function Input:prompt()
  if not self.calibration then return nil end
  local action = ACTIONS[self.calibration_index]
  return LABELS[action], self.calibration_index, #ACTIONS
end

function Input:joystickpressed(button)
  if not self.calibration then return end
  if type(button) ~= "number" or button < 1 then return end
  local action = ACTIONS[self.calibration_index]
  for other, bound in pairs(self.bindings) do
    if bound == button and other ~= action then
      self.message = "Boton ya asignado a " .. (LABELS[other] or other)
      return
    end
  end
  self.bindings[action] = button
  self.message = nil
  if self.on_bind then self.on_bind(action, button) end
  self.calibration_index = self.calibration_index + 1
  if self.calibration_index > #ACTIONS then
    self.calibration = false
    if self.on_calibration_done then self.on_calibration_done() end
  end
end

function Input:down(action)
  local keys = KEYS[action]
  if keys then
    for _, key in ipairs(keys) do
      if love.keyboard.isDown(key) then return true end
    end
  end
  local joystick = self.joystick
  if not joystick then return false end
  if self.mode == "gamepad" then
    local button = GAMEPAD_BUTTON[action]
    return button ~= nil and joystick:isGamepadDown(button) or false
  elseif self.mode == "raw" then
    local button = self.bindings[action]
    return button ~= nil and joystick:isDown(button) or false
  end
  return false
end

function Input:axis()
  local x, y = 0, 0
  if love.keyboard.isDown("left", "a") then x = x - 1 end
  if love.keyboard.isDown("right", "d") then x = x + 1 end
  if love.keyboard.isDown("up", "w") then y = y - 1 end
  if love.keyboard.isDown("down", "s") then y = y + 1 end

  local joystick = self.joystick
  if joystick then
    if self.mode == "gamepad" then
      x = x + Util.normalize_axis(joystick:getGamepadAxis("leftx"), DEADZONE)
      y = y + Util.normalize_axis(joystick:getGamepadAxis("lefty"), DEADZONE)
      if joystick:isGamepadDown("dpleft") then x = x - 1 end
      if joystick:isGamepadDown("dpright") then x = x + 1 end
      if joystick:isGamepadDown("dpup") then y = y - 1 end
      if joystick:isGamepadDown("dpdown") then y = y + 1 end
    elseif self.mode == "raw" then
      if joystick:getAxisCount() >= 2 then
        x = x + Util.normalize_axis(joystick:getAxis(1), DEADZONE)
        y = y + Util.normalize_axis(joystick:getAxis(2), DEADZONE)
      end
      if joystick:getHatCount() >= 1 then
        local hat = joystick:getHat(1)
        if hat:find("l", 1, true) then x = x - 1 end
        if hat:find("r", 1, true) then x = x + 1 end
        if hat:find("u", 1, true) then y = y - 1 end
        if hat:find("d", 1, true) then y = y + 1 end
      end
    end
  end

  return Util.clamp_vector(x, y)
end

function Input:update(_dt)
  if self.calibration then
    self.quit_requested = false
  else
    self.quit_requested = self:down("fn") and self:down("start")
  end
end

return Input
