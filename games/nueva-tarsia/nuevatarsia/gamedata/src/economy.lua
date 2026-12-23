-- Economia de Nueva Tarsia: fragmentos de alma, mejoras permanentes y
-- compras temporales de la forja media. Datos y funciones puras (sin LOVE).
local Economy = {}

-- Fraccion de fragmentos del run sin gastar que se pierde al morir.
-- Gancho futuro: una mejora de la Forja Inicial podra reducirla por perfil.
Economy.PERDIDA_MUERTE = 0.5

Economy.BASE_HP = 10
Economy.BASE_DMG = 1
Economy.HP_PER_LEVEL = 2
Economy.DMG_PER_LEVEL = 1

-- Mejoras permanentes de la Forja Inicial (se pagan con frag_banco).
Economy.UPGRADES = {
  {
    id = "vida", field = "upg_vida", label = "Pacto de Carne",
    desc = "+2 vida maxima por nivel", max = 5,
    cost = function(level) return 10 * (level + 1) end,
  },
  {
    id = "garras", field = "upg_garras", label = "Garras Afiladas",
    desc = "+1 dano por nivel", max = 4,
    cost = function(level) return 12 * (level + 1) end,
  },
  {
    id = "aullido", field = "upg_aullido", label = "Aullido Lejano",
    desc = "Desbloquea habilidad a distancia", max = 1,
    cost = function() return 15 end,
  },
  {
    id = "amuleto", field = "upg_amuleto", label = "Amuleto de Sal",
    desc = "Desbloquea barrera: absorbe 1 golpe", max = 1,
    cost = function() return 15 end,
  },
}

-- Objetos temporales de la Forja Media (se pagan con frag_run).
Economy.RUN_ITEMS = {
  {
    id = "venda", label = "Venda de lino", desc = "Cura el 50% de la vida",
    cost = 8, effect = "heal",
  },
  {
    id = "unguento", label = "Unguento de ceniza", desc = "+25% dano hasta fin del run",
    cost = 10, effect = "dmg_mult", amount = 0.25,
  },
  {
    id = "talisman", label = "Talisman de hueso", desc = "Escudo extra: absorbe 1 golpe",
    cost = 6, effect = "shield",
  },
}

local UPGRADE_BY_ID = {}
for _, item in ipairs(Economy.UPGRADES) do UPGRADE_BY_ID[item.id] = item end
local RUN_ITEM_BY_ID = {}
for _, item in ipairs(Economy.RUN_ITEMS) do RUN_ITEM_BY_ID[item.id] = item end

function Economy.upgrade(id) return UPGRADE_BY_ID[id] end
function Economy.run_item(id) return RUN_ITEM_BY_ID[id] end

-- Perfil por defecto (campos persistibles clave=valor).
function Economy.default_profile()
  return {
    frag_banco = 0,
    upg_vida = 0,
    upg_garras = 0,
    upg_aullido = 0,
    upg_amuleto = 0,
  }
end

local function to_non_negative_int(value, default)
  local n = tonumber(value)
  if not n or n ~= n or n == math.huge or n == -math.huge then return default end
  n = math.floor(n)
  if n < 0 then return 0 end
  return n
end

-- Carga un perfil desde un objeto con :get(key, default) estilo Save.
-- Aplica limites (max de niveles) y valores seguros.
function Economy.profile_from_saved(saved)
  local p = Economy.default_profile()
  if not saved then return p end
  p.frag_banco = to_non_negative_int(saved:get("frag_banco", 0), 0)
  for _, item in ipairs(Economy.UPGRADES) do
    local level = to_non_negative_int(saved:get(item.field, 0), 0)
    if level > item.max then level = item.max end
    p[item.field] = level
  end
  return p
end

-- Vuelca el perfil en un objeto con :set(key, value) estilo Save.
function Economy.profile_to_saved(saved, profile)
  saved:set("frag_banco", to_non_negative_int(profile.frag_banco, 0))
  for _, item in ipairs(Economy.UPGRADES) do
    saved:set(item.field, to_non_negative_int(profile[item.field], 0))
  end
end

-- Estadisticas derivadas del jugador.
function Economy.player_stats(profile)
  local vida = (profile and profile.upg_vida) or 0
  local garras = (profile and profile.upg_garras) or 0
  return {
    max_hp = Economy.BASE_HP + Economy.HP_PER_LEVEL * vida,
    dmg = Economy.BASE_DMG + Economy.DMG_PER_LEVEL * garras,
    has_ability = ((profile and profile.upg_aullido) or 0) >= 1,
    has_ward = ((profile and profile.upg_amuleto) or 0) >= 1,
  }
end

-- Fraccion de perdida al morir. Hook para mejoras futuras que la reduzcan.
function Economy.loss_fraction(profile)
  local reduction = 0
  if profile and type(profile.reduccion_perdida) == "number"
    and profile.reduccion_perdida == profile.reduccion_perdida then
    reduction = profile.reduccion_perdida
  end
  local frac = Economy.PERDIDA_MUERTE - reduction
  if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
  return frac
end

-- Reparte los fragmentos del run sin gastar al morir.
-- Devuelve lost, kept (enteros). Redondeo a favor del jugador: se pierde floor.
function Economy.loss_on_death(unspent, frac)
  local n = to_non_negative_int(unspent, 0)
  if frac == nil then frac = Economy.PERDIDA_MUERTE end
  if type(frac) ~= "number" or frac ~= frac then frac = Economy.PERDIDA_MUERTE end
  if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
  local lost = math.floor(n * frac + 1e-9)
  if lost > n then lost = n end
  return lost, n - lost
end

-- Estado de la Forja Inicial: coste/compra de mejoras permanentes.
function Economy.upgrade_status(profile, id)
  local item = UPGRADE_BY_ID[id]
  if not item then return nil end
  local level = profile[item.field] or 0
  local maxed = level >= item.max
  local cost = item.cost(level)
  return {
    item = item, level = level, max = item.max, maxed = maxed, cost = cost,
    affordable = (not maxed) and profile.frag_banco >= cost,
  }
end

-- Compra una mejora permanente. Devuelve ok, err.
function Economy.buy_upgrade(profile, id)
  local status = Economy.upgrade_status(profile, id)
  if not status then return false, "mejora desconocida" end
  if status.maxed then return false, "nivel maximo" end
  if profile.frag_banco < status.cost then return false, "fragmentos insuficientes" end
  profile.frag_banco = profile.frag_banco - status.cost
  profile[status.item.field] = status.level + 1
  return true
end

-- Estado de un objeto de la Forja Media (se paga con frag_run).
function Economy.run_item_status(run_frag, id)
  local item = RUN_ITEM_BY_ID[id]
  if not item then return nil end
  return { item = item, cost = item.cost, affordable = run_frag >= item.cost }
end

-- Compra un objeto temporal: descuenta frag_run. El efecto lo aplica el juego.
-- Devuelve ok, effect, amount, err.
function Economy.buy_run_item(run, id)
  local item = RUN_ITEM_BY_ID[id]
  if not item then return false, nil, nil, "objeto desconocido" end
  if run.frag_run < item.cost then return false, nil, nil, "fragmentos insuficientes" end
  run.frag_run = run.frag_run - item.cost
  return true, item.effect, item.amount
end

function Economy.upgrade_fields()
  local fields = {}
  for _, item in ipairs(Economy.UPGRADES) do fields[#fields + 1] = item.field end
  return fields
end

return Economy
