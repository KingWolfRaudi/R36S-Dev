-- Camara 2D pura: sigue al objetivo con suavizado, look-ahead horizontal y
-- clamp al rectangulo del nivel. Sin dependencias de LOVE.
local Camera = {}
Camera.__index = Camera

function Camera.new(view_w, view_h, opts)
  opts = opts or {}
  return setmetatable({
    x = 0, y = 0,
    view_w = view_w, view_h = view_h,
    smooth = opts.smooth or 8,
    look_k = opts.look_k or 4,
    lookahead = opts.lookahead or 24,
    anchor_y = opts.anchor_y or 0.64,
    look = 0,
  }, Camera)
end

local function clamp_axis(v, view, world)
  local maxv = world - view
  if maxv <= 0 then return maxv / 2 end
  if v < 0 then return 0 end
  if v > maxv then return maxv end
  return v
end

Camera.clamp_axis = clamp_axis

function Camera:target(tx, ty, facing)
  local look = (facing or 1) * self.lookahead
  return tx + look - self.view_w / 2, ty - self.view_h * self.anchor_y
end

function Camera:snap(tx, ty, world_w, world_h, facing)
  facing = facing or 1
  self.look = facing * self.lookahead
  local dx, dy = self:target(tx, ty, facing)
  self.x = clamp_axis(dx, self.view_w, world_w)
  self.y = clamp_axis(dy, self.view_h, world_h)
end

function Camera:update(dt, tx, ty, facing, world_w, world_h)
  if type(dt) ~= "number" or dt ~= dt or dt <= 0 then return end
  if dt > 1 / 20 then dt = 1 / 20 end
  facing = facing or 1
  local want_look = facing * self.lookahead
  local al = 1 - math.exp(-self.look_k * dt)
  self.look = self.look + (want_look - self.look) * al
  local dx = tx + self.look - self.view_w / 2
  local dy = ty - self.view_h * self.anchor_y
  local a = 1 - math.exp(-self.smooth * dt)
  self.x = self.x + (dx - self.x) * a
  self.y = self.y + (dy - self.y) * a
  self.x = clamp_axis(self.x, self.view_w, world_w)
  self.y = clamp_axis(self.y, self.view_h, world_h)
end

return Camera
