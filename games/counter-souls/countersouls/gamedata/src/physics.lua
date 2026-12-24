-- Física AABB pura sobre rejilla de tiles (testeable sin LÖVE).
-- query(tx, ty) devuelve el carácter del tile: "#" sólido, "=" plataforma
-- unidirectional, "^" pinchos, "."/otro vacío.
local Physics = {}

function Physics.overlaps(ax, ay, aw, ah, bx, by, bw, bh)
  return ax < bx + bw and bx < ax + aw and ay < by + bh and by < ay + ah
end

local function is_solid(query, tx, ty)
  return query(tx, ty) == "#"
end

-- Mueve el cuerpo en X y luego en Y resolviendo colisiones contra tiles.
-- body = { x, y, w, h, vx, vy, on_ground } (x,y = esquina superior izquierda).
-- dt debe ser pequeño (< 1/30 s) para no atravesar tiles de 16 px.
function Physics.move(body, dt, ts, query)
  if type(dt) ~= "number" or dt ~= dt or dt <= 0 then
    body.on_ground = false
    return
  end
  if dt > 1 / 30 then dt = 1 / 30 end

  -- Eje X
  local nx = body.x + body.vx * dt
  local y0 = math.floor(body.y / ts)
  local y1 = math.floor((body.y + body.h - 0.001) / ts)
  if body.vx > 0 then
    local tx = math.floor((nx + body.w - 0.001) / ts)
    for ty = y0, y1 do
      if is_solid(query, tx, ty) then
        nx = tx * ts - body.w
        body.vx = 0
        break
      end
    end
  elseif body.vx < 0 then
    local tx = math.floor(nx / ts)
    for ty = y0, y1 do
      if is_solid(query, tx, ty) then
        nx = (tx + 1) * ts
        body.vx = 0
        break
      end
    end
  end
  body.x = nx

  -- Eje Y (sólidos + plataformas one-way solo al caer desde arriba)
  local ny = body.y + body.vy * dt
  local x0 = math.floor(body.x / ts)
  local x1 = math.floor((body.x + body.w - 0.001) / ts)
  body.on_ground = false
  if body.vy > 0 then
    local ty = math.floor((ny + body.h - 0.001) / ts)
    local top = ty * ts
    for tx = x0, x1 do
      local c = query(tx, ty)
      local supports = (c == "=") or (c == "h" and not body.climbing)
      local one_way = supports and (body.y + body.h) <= top + 0.001
      if c == "#" or one_way then
        ny = top - body.h
        body.vy = 0
        body.on_ground = true
        break
      end
    end
  elseif body.vy < 0 then
    local ty = math.floor(ny / ts)
    for tx = x0, x1 do
      if is_solid(query, tx, ty) then
        ny = (ty + 1) * ts
        body.vy = 0
        break
      end
    end
  end
  body.y = ny
end

-- Devuelve true si el cuerpo solapa algún tile "hazard" (p. ej. pinchos "^").
function Physics.touches_tile(body, ts, query, tile_char)
  local want = tile_char or "^"
  local x0 = math.floor(body.x / ts)
  local x1 = math.floor((body.x + body.w - 0.001) / ts)
  local y0 = math.floor(body.y / ts)
  local y1 = math.floor((body.y + body.h - 0.001) / ts)
  for ty = y0, y1 do
    for tx = x0, x1 do
      if query(tx, ty) == want then return true end
    end
  end
  return false
end

return Physics
