-- Escalado entero y centrado del lienzo 4:3 (320x240) en cualquier ventana.
-- En R36S (640x480) da scale=2, offset 0,0; en 16:9 deja pillarbox; en 4:3 grande, bordes.
local Scale = {}

function Scale.compute(window_w, window_h, base_w, base_h)
  if type(window_w) ~= "number" or type(window_h) ~= "number"
    or type(base_w) ~= "number" or type(base_h) ~= "number"
    or window_w ~= window_w or window_h ~= window_h
    or base_w ~= base_w or base_h ~= base_h
    or window_w <= 0 or window_h <= 0 or base_w <= 0 or base_h <= 0 then
    return 1, 0, 0
  end
  local scale = math.floor(math.min(window_w / base_w, window_h / base_h))
  if scale < 1 then
    -- Ventana más pequeña que el lienzo: ajusta fraccionalmente sin deformar.
    local fit = math.min(window_w / base_w, window_h / base_h)
    local w, h = base_w * fit, base_h * fit
    return fit, (window_w - w) / 2, (window_h - h) / 2
  end
  local w, h = base_w * scale, base_h * scale
  return scale, math.floor((window_w - w) / 2), math.floor((window_h - h) / 2)
end

return Scale
