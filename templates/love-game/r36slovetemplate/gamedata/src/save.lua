-- Guardado clave=valor en texto plano, atómico y fail-closed.
-- Mismo formato que la plantilla nativa Rust (S3):
--   best=120
--   controls.a=3
--   name=s:r36s
local Save = {}
Save.__index = Save

local FILENAME = "save.txt"
local TMPNAME = "save.txt.tmp"
local MAX_BYTES = 16 * 1024
local MAX_LINES = 256
local MAX_KEY_LEN = 64
local MAX_TEXT_LEN = 512

local function is_valid_key(key)
  return type(key) == "string" and #key >= 1 and #key <= MAX_KEY_LEN and key:match("^[%w_%.]+$") ~= nil
end

local function is_valid_text(text)
  return type(text) == "string" and #text <= MAX_TEXT_LEN and text:find("[%c=]") == nil
end

local function encode_value(value)
  local kind = type(value)
  if kind == "number" then
    if value ~= value or value == math.huge or value == -math.huge then return nil end
    return string.format("%.17g", value)
  elseif kind == "boolean" then
    return value and "true" or "false"
  elseif kind == "string" then
    if not is_valid_text(value) then return nil end
    return "s:" .. value
  end
  return nil
end

local function decode_value(raw)
  if raw == "true" then return true end
  if raw == "false" then return false end
  local text = raw:match("^s:(.*)$")
  if text then
    if is_valid_text(text) then return text end
    return nil
  end
  local number = tonumber(raw)
  if number and number == number and number ~= math.huge and number ~= -math.huge then
    return number
  end
  return nil
end

function Save.load()
  local self = setmetatable({ values = {}, dirty = false }, Save)
  local info = love.filesystem.getInfo(FILENAME)
  if info and info.type == "file" and info.size <= MAX_BYTES then
    local data = love.filesystem.read(FILENAME)
    if data and #data <= MAX_BYTES then
      local lines = 0
      for line in data:gmatch("[^\r\n]+") do
        lines = lines + 1
        if lines > MAX_LINES then break end
        line = line:match("^%s*(.-)%s*$")
        if line ~= "" and line:sub(1, 1) ~= "#" then
          local key, raw = line:match("^([^=]+)=(.*)$")
          if key and is_valid_key(key) then
            local value = decode_value(raw)
            if value ~= nil then self.values[key] = value end
          end
        end
      end
    end
  end
  return self
end

function Save:get(key, default)
  if not is_valid_key(key) then return default end
  local value = self.values[key]
  if value == nil then return default end
  return value
end

function Save:set(key, value)
  if not is_valid_key(key) or encode_value(value) == nil then return false end
  self.values[key] = value
  self.dirty = true
  return true
end

function Save:is_dirty()
  return self.dirty
end

function Save:flush()
  if not self.dirty then
    local info = love.filesystem.getInfo(FILENAME)
    if info and info.type == "file" then return true end
  end

  local keys = {}
  for key in pairs(self.values) do keys[#keys + 1] = key end
  table.sort(keys)
  local lines = {}
  for _, key in ipairs(keys) do
    local encoded = encode_value(self.values[key])
    if encoded then lines[#lines + 1] = key .. "=" .. encoded end
  end
  local content = table.concat(lines, "\n")
  if #lines > 0 then content = content .. "\n" end
  if #content > MAX_BYTES then return false, "save demasiado grande" end

  local ok, err = love.filesystem.write(TMPNAME, content)
  if not ok then return false, err end

  local dir = love.filesystem.getSaveDirectory()
  local tmp = dir .. "/" .. TMPNAME
  local dst = dir .. "/" .. FILENAME
  local renamed, rename_err = os.rename(tmp, dst)
  if not renamed then
    -- Fallback Windows: rename no reemplaza un destino existente.
    os.remove(dst)
    renamed, rename_err = os.rename(tmp, dst)
  end
  if not renamed then return false, rename_err end

  self.dirty = false
  return true
end

return Save
