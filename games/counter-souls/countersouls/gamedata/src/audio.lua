-- SFX sintetizados en runtime (placeholder hasta tener WAV/OGG reales).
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

  add("jump", make_sound(0.11, function(t, p)
    return square((300 + 220 * p) * t) * 0.32 * env(p, 0.05, 0.6)
  end), 0.3)

  add("jump2", make_sound(0.15, function(t, p)
    local freq = 420 + 320 * p
    return (square(freq * t) * 0.55 + saw(freq * 0.5 * t) * 0.25) * 0.38 * env(p, 0.04, 0.6)
  end), 0.32)

  add("slash", make_sound(0.09, function(t, p)
    return saw((850 - 600 * p) * t) * 0.42 * env(p, 0.02, 0.7)
  end), 0.36)

  add("slash_heavy", make_sound(0.22, function(t, p)
    local freq = 240 - 150 * p
    local body = saw(freq * t) * 0.45 + square(freq * 0.5 * t) * 0.2
    return body * env(p, 0.03, 0.55)
  end), 0.44)

  add("howl", make_sound(0.28, function(t, p)
    local freq = 190 + 170 * math.sin(p * 3.1415)
    return saw(freq * t) * 0.34 * env(p, 0.05, 0.5)
  end), 0.36)

  add("dash", make_sound(0.12, function(t, p)
    return saw((420 - 300 * p) * t) * 0.2 * env(p, 0.02, 0.7)
  end), 0.24)

  add("hit", make_sound(0.08, function(t, p)
    return square((190 - 70 * p) * t) * 0.5 * env(p, 0.02, 0.8)
  end), 0.42)

  add("parry", make_sound(0.22, function(t, p)
    local tone = square(1320 * t) * 0.4 + square(1980 * t) * 0.25
    return tone * env(p, 0.01, 0.8)
  end), 0.44)

  add("hurt", make_sound(0.22, function(t, p)
    return saw((150 - 80 * p) * t) * 0.5 * env(p, 0.02, 0.5)
  end), 0.42)

  add("death", make_sound(0.65, function(t, p)
    return square((330 - 260 * p) * t) * 0.38 * (1 - p) * (1 - p)
  end), 0.4)

  add("pickup", make_sound(0.09, function(t, p)
    return square((760 + 380 * p) * t) * 0.24 * (1 - p)
  end), 0.28)

  add("buy", make_sound(0.2, function(t, p)
    local note = (p < 0.5) and 523.25 or 783.99
    return square(note * t) * 0.3 * (1 - (p % 0.5) * 1.4)
  end), 0.34)

  add("open", make_sound(0.18, function(t, p)
    return saw((240 + 160 * p) * t) * 0.3 * env(p, 0.06, 0.6)
  end), 0.3)

  add("clear", make_sound(0.32, function(t, p)
    local notes = { 440, 587.33, 880 }
    local idx = math.min(#notes, math.floor(p * #notes) + 1)
    local lp = (p * #notes) % 1
    return square(notes[idx] * t) * 0.28 * (1 - lp * 0.7)
  end), 0.32)

  add("goal", make_sound(0.75, function(t, p)
    local notes = { 523.25, 659.25, 783.99, 1046.5 }
    local idx = math.min(#notes, math.floor(p * #notes) + 1)
    local lp = (p * #notes) % 1
    return square(notes[idx] * t) * 0.34 * (1 - lp * 0.6)
  end), 0.4)

  add("blip", make_sound(0.06, function(t, p)
    return square(660 * t) * 0.28 * (1 - p)
  end), 0.28)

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
