-- Escena de calibración F3 para S1: 200 entidades móviles + 500 partículas.
-- Se activa con R36S_STRESS=1 (combinable con R36S_PROBE_SECS para medir FPS).
local Stress = {}
Stress.__index = Stress

local ENTITY_COUNT = 200
local PARTICLE_COUNT = 500

function Stress.new()
  local self = setmetatable({ entities = {}, particles = {} }, Stress)
  local width, height = love.graphics.getDimensions()
  for i = 1, ENTITY_COUNT do
    self.entities[i] = {
      x = love.math.random() * width,
      y = 48 + love.math.random() * (height - 96),
      vx = (love.math.random() - 0.5) * 150,
      vy = (love.math.random() - 0.5) * 150,
      r = 4 + love.math.random() * 6,
      rcol = 0.25 + love.math.random() * 0.7,
      gcol = 0.25 + love.math.random() * 0.7,
      bcol = 0.25 + love.math.random() * 0.7,
    }
  end
  for i = 1, PARTICLE_COUNT do
    self.particles[i] = {
      x = love.math.random() * width,
      y = love.math.random() * height,
      vy = 20 + love.math.random() * 60,
      size = 2,
    }
  end
  return self
end

function Stress:update(dt)
  local width, height = love.graphics.getDimensions()
  for _, e in ipairs(self.entities) do
    e.x = e.x + e.vx * dt
    e.y = e.y + e.vy * dt
    if e.x < 0 or e.x > width then e.vx = -e.vx end
    if e.y < 48 or e.y > height then e.vy = -e.vy end
    e.x = math.max(0, math.min(width, e.x))
    e.y = math.max(48, math.min(height, e.y))
  end
  for _, p in ipairs(self.particles) do
    p.y = p.y + p.vy * dt
    if p.y > height then p.y = 0 end
  end
end

function Stress:draw()
  love.graphics.setColor(0.55, 0.75, 0.95, 0.9)
  for _, p in ipairs(self.particles) do
    love.graphics.rectangle("fill", p.x, p.y, p.size, p.size)
  end
  for _, e in ipairs(self.entities) do
    love.graphics.setColor(e.rcol, e.gcol, e.bcol, 1)
    love.graphics.circle("fill", e.x, e.y, e.r)
  end
end

return Stress
