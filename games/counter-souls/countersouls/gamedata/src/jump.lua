-- Salto y doble salto (puro). El objeto p necesita: vy y jumps_used.
-- Primer salto desde el suelo; en el aire se permite un segundo impulso
-- (jumps_used pasa a 2 y ya no se puede usar hasta tocar suelo).
local Jump = {}

Jump.DOUBLE_FACTOR = 0.92

-- Intenta saltar. Devuelve "jump" (primer salto), "double" (doble salto) o nil.
function Jump.try(p, on_ground, jump_v)
  if on_ground then
    p.vy = jump_v
    p.jumps_used = 1
    return "jump"
  end
  if (p.jumps_used or 0) < 2 then
    p.vy = jump_v * Jump.DOUBLE_FACTOR
    p.jumps_used = 2
    return "double"
  end
  return nil
end

-- Al tocar suelo se recuperan los saltos.
function Jump.reset_on_ground(p)
  if p and p.jumps_used and p.jumps_used ~= 0 then
    p.jumps_used = 0
  end
end

return Jump
