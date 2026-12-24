-- Grafo conceptual del bioma Nueva Tarsia (datos puros).
-- Arbol fijo de 9 salas: 1 entrada (forja inicial), 4 combates, 1 encuentro
-- especial (cofre), 1 elite (fantasma), 1 forja media y 1 salida.
-- Las conexiones reales entre salas las decide el ensamblador 2D (arbol +
-- puertos extra que queden enfrentados); este grafo fija la estructura.
local Graph = {}

Graph.START = "forja_inicial"

Graph.order = {
  "forja_inicial",
  "combate_a",
  "especial",
  "combate_b",
  "elite",
  "combate_c",
  "forja_media",
  "combate_d",
  "salida",
}

Graph.nodes = {
  forja_inicial = { name = "Forja de Alma", kind = "forge_start", out = { "combate_a" } },
  combate_a = { name = "Callejon de los Lamentos", kind = "combat", out = { "especial", "combate_b" } },
  especial = { name = "Despensa del Averno", kind = "special", out = {}, dead_end = true },
  combate_b = { name = "Casa del Herrero", kind = "combat", out = { "elite", "combate_c" } },
  elite = { name = "Plaza del Espectro", kind = "elite", out = {}, dead_end = true },
  combate_c = { name = "Cementerio de Nueva Tarsia", kind = "combat", out = { "forja_media" } },
  forja_media = { name = "Forja de Alma", kind = "forge_mid", out = { "combate_d" } },
  combate_d = { name = "Solar Maldito", kind = "combat", out = { "salida" } },
  salida = { name = "Puerta del Averno", kind = "exit", out = {}, final = true },
}

-- Aristas derivadas: { from, to }.
function Graph.edges()
  local list = {}
  for _, from in ipairs(Graph.order) do
    local node = Graph.nodes[from]
    for _, to in ipairs(node.out) do
      list[#list + 1] = { from = from, to = to }
    end
  end
  return list
end

-- Requisitos de un nodo: padre unico, hijos y si es hoja.
function Graph.requirements(node_id)
  local node = Graph.nodes[node_id]
  if not node then return nil end
  local parent = nil
  local incoming = 0
  for _, from in ipairs(Graph.order) do
    local fnode = Graph.nodes[from]
    for _, to in ipairs(fnode.out) do
      if to == node_id then
        incoming = incoming + 1
        parent = from
      end
    end
  end
  return {
    parent = parent,
    incoming = incoming,
    children = #node.out,
  }
end

function Graph.parents(node_id)
  local list = {}
  for _, from in ipairs(Graph.order) do
    local fnode = Graph.nodes[from]
    for _, to in ipairs(fnode.out) do
      if to == node_id then list[#list + 1] = from end
    end
  end
  return list
end

-- Valida el grafo (ids, arbol sin ciclos, alcanzabilidad, hojas, nodos fijos).
function Graph.validate()
  local errors = {}
  local seen = {}
  for _, id in ipairs(Graph.order) do
    if seen[id] then errors[#errors + 1] = "id duplicado en order: " .. id end
    seen[id] = true
    if not Graph.nodes[id] then errors[#errors + 1] = "nodo sin definicion: " .. id end
  end
  for id in pairs(Graph.nodes) do
    if not seen[id] then errors[#errors + 1] = "nodo fuera de order: " .. id end
  end
  if #Graph.order ~= 9 then errors[#errors + 1] = "se esperaban 9 nodos" end
  if not Graph.nodes[Graph.START] then
    errors[#errors + 1] = "falta START"
  else
    local r = Graph.requirements(Graph.START)
    if r.incoming ~= 0 then errors[#errors + 1] = "START no puede tener entradas" end
  end
  local kinds = {}
  for _, from in ipairs(Graph.order) do
    local node = Graph.nodes[from]
    if node then
      kinds[node.kind] = (kinds[node.kind] or 0) + 1
      for _, to in ipairs(node.out) do
        if not Graph.nodes[to] then
          errors[#errors + 1] = from .. ": salida a nodo desconocido " .. tostring(to)
        end
      end
      local req = Graph.requirements(from)
      if req.incoming > 1 then errors[#errors + 1] = from .. ": mas de un padre" end
      if req.incoming == 0 and from ~= Graph.START then
        errors[#errors + 1] = from .. ": nodo inalcanzable"
      end
      if node.kind == "special" and (#node.out ~= 0 or not node.dead_end) then
        errors[#errors + 1] = from .. ": encuentro especial debe ser hoja sin salidas"
      end
      if node.kind == "elite" and #node.out ~= 0 then
        errors[#errors + 1] = from .. ": elite debe ser hoja sin salidas"
      end
      if node.kind == "exit" and (#node.out ~= 0 or not node.final) then
        errors[#errors + 1] = from .. ": salida no debe tener out y debe ser final"
      end
    end
  end
  if #Graph.edges() ~= #Graph.order - 1 then
    errors[#errors + 1] = "el grafo debe ser un arbol (8 aristas)"
  end
  if (kinds.forge_start or 0) ~= 1 then errors[#errors + 1] = "1 forja inicial" end
  if (kinds.combat or 0) ~= 4 then errors[#errors + 1] = "4 combates" end
  if (kinds.special or 0) ~= 1 then errors[#errors + 1] = "1 encuentro especial" end
  if (kinds.elite or 0) ~= 1 then errors[#errors + 1] = "1 elite" end
  if (kinds.forge_mid or 0) ~= 1 then errors[#errors + 1] = "1 forja media" end
  if (kinds.exit or 0) ~= 1 then errors[#errors + 1] = "1 salida" end
  -- Alcanzabilidad desde START
  local reachable = { [Graph.START] = true }
  local queue = { Graph.START }
  local head = 1
  while head <= #queue do
    local id = queue[head]; head = head + 1
    local node = Graph.nodes[id]
    if node then
      for _, to in ipairs(node.out) do
        if not reachable[to] then
          reachable[to] = true
          queue[#queue + 1] = to
        end
      end
    end
  end
  for _, id in ipairs(Graph.order) do
    if not reachable[id] then errors[#errors + 1] = "nodo inalcanzable: " .. id end
  end
  return errors
end

return Graph
