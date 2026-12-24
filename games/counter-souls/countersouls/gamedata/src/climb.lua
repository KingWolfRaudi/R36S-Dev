-- Logica pura de escaleras (tiles 'H' y trampillas 'h'). La integracion con el
-- movimiento vive en main.lua; aqui estan las consultas testeables sin LOVE.
local Climb = {}

Climb.SPEED = 70

local function is_ladder(c)
  return c == "H" or c == "h"
end

Climb.is_ladder = is_ladder

function Climb.overlaps(query, body, ts)
  ts = ts or 16
  local x0 = math.floor(body.x / ts)
  local x1 = math.floor((body.x + body.w - 0.001) / ts)
  local y0 = math.floor(body.y / ts)
  local y1 = math.floor((body.y + body.h - 0.001) / ts)
  for ty = y0, y1 do
    for tx = x0, x1 do
      if is_ladder(query(tx, ty)) then return true end
    end
  end
  return false
end

-- Hay una escalera/trampilla justo bajo los pies (boca S en el suelo).
function Climb.below_is_ladder(query, body, ts)
  ts = ts or 16
  local tx = math.floor((body.x + body.w / 2) / ts)
  local ty = math.floor((body.y + body.h + 0.01) / ts)
  return is_ladder(query(tx, ty))
end

-- Se puede agarrar la escalera hacia arriba (desde el suelo).
function Climb.up_entry(query, body, ts)
  return Climb.overlaps(query, body, ts) or Climb.below_is_ladder(query, body, ts)
end

-- Se puede bajar por la boca de la escalera (desde el suelo).
function Climb.down_entry(query, body, ts)
  return Climb.below_is_ladder(query, body, ts)
end

-- Centro horizontal (px) del tramo de escalera mas cercano al cuerpo.
function Climb.ladder_center(query, body, ts)
  ts = ts or 16
  local center_tx = math.floor((body.x + body.w / 2) / ts)
  local y0 = math.floor((body.y - 2) / ts)
  local y1 = math.floor((body.y + body.h + 4) / ts)
  local function col_has_h(tx)
    for ty = y0, y1 do
      if is_ladder(query(tx, ty)) then return true end
    end
    return false
  end
  local best_tx = nil
  for d = 0, 3 do
    if col_has_h(center_tx + d) then best_tx = center_tx + d; break end
    if d > 0 and col_has_h(center_tx - d) then best_tx = center_tx - d; break end
  end
  if not best_tx then return nil end
  local lo, hi = best_tx, best_tx
  while lo > best_tx - 3 and col_has_h(lo - 1) do lo = lo - 1 end
  while hi < best_tx + 3 and col_has_h(hi + 1) do hi = hi + 1 end
  return (lo + hi + 1) * ts / 2
end

-- Al subir: si los pies llegan al borde superior de una trampilla 'h' que
-- tiene aire justo encima (salida de la escalera), ajusta la altura al suelo y
-- devuelve true. El llamador debe soltar la escalera.
function Climb.top_of_ladder(query, body, ts)
  ts = ts or 16
  local feet = body.y + body.h
  local tx = math.floor((body.x + body.w / 2) / ts)
  local row_below = math.floor((feet + 0.5) / ts)
  if not is_ladder(query(tx, row_below)) then return false end
  if is_ladder(query(tx, row_below - 1)) then return false end
  local top = row_below * ts
  if feet >= top - 0.01 and feet <= top + 2.5 then
    body.y = top - body.h
    return true
  end
  return false
end

return Climb
