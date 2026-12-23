-- SFX sintetizados en runtime (sin assets): placeholder hasta tener OGG/WAV.
-- Mono 16-bit 22050 Hz para minimizar CPU/RAM en R36S.
local Audio = {}
Audio.__index = Audio

local RATE = 22050

local function make_sound(duration, fn)
  local frames = math.max(1, math.floor(RATE * duration))
  local data = love.sound.newSoundData(frames, RATE, 16, 1)
  for i = 0, frames - 1 do
    local t = i / RATE
    local progress = i / frames
    local v = fn(t, progress, duration) or 0
    if v > 1 then v = 1 elseif v < -1 then v = -1 end
    data:setSample(i, v)
  end
  return love.audio.newSource(data, "static")
end

local function square(phase)
  return (phase % 1) < 0.5 and 1 or -1
end

local function saw(phase)
  return 2 * (phase % 1) - 1
end

local function env(progress, attack, release)
  local a = math.min(1, progress / attack)
  local r = math.min(1, (1 - progress) / release)
  return math.min(a, r)
end

function Audio.new()
  local self = setmetatable({ sources = {}, muted = false }, Audio)
  local function add(name, source, volume)
    source:setVolume(volume or 0.4)
    self.sources[name] = source
  end

  add("jump", make_sound(0.13, function(t, p)
    local freq = 300 + 260 * p
    return square(freq * t) * 0.35 * env(p, 0.05, 0.6)
  end), 0.35)

  add("whip", make_sound(0.10, function(t, p)
    local freq = 900 - 650 * p
    return saw(freq * t) * 0.45 * env(p, 0.02, 0.7)
  end), 0.4)

  add("hit", make_sound(0.09, function(t, p)
    return square((180 - 70 * p) * t) * 0.5 * env(p, 0.02, 0.8)
  end), 0.45)

  add("hurt", make_sound(0.22, function(t, p)
    return saw((150 - 80 * p) * t) * 0.5 * env(p, 0.02, 0.5)
  end), 0.45)

  add("death", make_sound(0.55, function(t, p)
    local freq = 330 - 250 * p
    return square(freq * t) * 0.4 * (1 - p)
  end), 0.4)

  add("goal", make_sound(0.55, function(t, p)
    local notes = { 523.25, 659.25, 783.99, 1046.5 }
    local idx = math.min(#notes, math.floor(p * #notes) + 1)
    local local_p = (p * #notes) % 1
    return square(notes[idx] * t) * 0.35 * (1 - local_p * 0.6)
  end), 0.4)

  add("blip", make_sound(0.06, function(t, p)
    return square(660 * t) * 0.3 * (1 - p)
  end), 0.3)

  return self
end

function Audio:play(name)
  if self.muted then return end
  local source = self.sources[name]
  if not source then return end
  source:stop()
  source:play()
end

function Audio:stop_all()
  for _, source in pairs(self.sources) do
    source:stop()
  end
end

return Audio
