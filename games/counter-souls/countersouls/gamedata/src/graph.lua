-- Grafo conceptual del bioma Nueva Tarsia (datos puros).
-- Cada nodo declara su tipo y las salidas (out) en orden: la salida i se
-- corresponde con la puerta E de indice i de la pieza ensamblada.
-- La primera forja no tiene puerta W; el resto de nodos entra por W.
-- El tesoro es un callejon sin salida: al salir por su W se vuelve al nodo
-- padre por la misma puerta E por la que se entro.
local Graph = {}

Graph.START = "forja_inicial"

Graph.order = {
  "forja_inicial",
  "combate_a",
  "combate_b",
  "elite",
  "combate_d",
  "tesoro",
  "forja_media",
  "combate_c",
  "salida",
}

Graph.nodes = {
  forja_inicial = { name = "Forja de Alma", kind = "forge_start", out = { "combate_a" } },
  combate_a = { name = "Callejon de los Lamentos", kind = "combat", out = { "combate_b", "combate_d" } },
  combate_b = { name = "Casa del Herrero", kind = "combat", out = { "elite" } },
  elite = { name = "Plaza del Espectro", kind = "elite", out = { "forja_media" } },
  combate_d = { name = "Solar Maldito", kind = "combat", out = { "forja_media", "tesoro" } },
  tesoro = { name = "Despensa del Averno", kind = "treasure", out = {}, dead_end = true },
  forja_media = { name = "Forja de Alma", kind = "forge_mid", out = { "combate_c" } },
  combate_c = { name = "Cementerio de Nueva Tarsia", kind = "combat", out = { "salida" } },
  salida = { name = "Puerta del Averno", kind = "exit", out = {}, final = true },
}

-- Nodos que son callejon sin salida (su W vuelve al padre).
Graph.dead_ends = { tesoro = true }

-- Aristas derivadas: { from, to, src_door, dst_door=0 }
function Graph.edges()
  local list = {}
  for _, from in ipairs(Graph.order) do
    local node = Graph.nodes[from]
    for i, to in ipairs(node.out) do
      list[#list + 1] = { from = from, to = to, src_door = i - 1 }
    end
  end
  return list
end

-- Requisitos de puertas de un nodo: cuantas W y cuantas E necesita su pieza.
function Graph.requirements(node_id)
  local node = Graph.nodes[node_id]
  if not node then return nil end
  local incoming = 0
  local parent = nil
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
    w = (node_id == Graph.START) and 0 or 1,
    e = #node.out,
    incoming = incoming,
    parent = parent,
  }
end

-- Devuelve la lista de nodos padre (en orden de Graph.order).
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

-- Valida el grafo (ids, aristas, alcanzabilidad, sin ciclos).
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
  if not Graph.nodes[Graph.START] then
    errors[#errors + 1] = "falta START"
  else
    local r = Graph.requirements(Graph.START)
    if r.incoming ~= 0 or r.w ~= 0 then
      errors[#errors + 1] = "START no puede tener entradas"
    end
  end
  for _, from in ipairs(Graph.order) do
    local node = Graph.nodes[from]
    if node then
      for _, to in ipairs(node.out) do
        if not Graph.nodes[to] then
          errors[#errors + 1] = from .. ": salida a nodo desconocido " .. tostring(to)
        end
      end
      if node.kind == "treasure" and (#node.out ~= 0 or not node.dead_end) then
        errors[#errors + 1] = from .. ": tesoro debe ser dead_end sin salidas"
      end
      if node.kind == "exit" and #node.out ~= 0 then
        errors[#errors + 1] = from .. ": salida no debe tener out"
      end
    end
  end
  -- Alcanzabilidad desde START
  local reachable = {}
  local queue = { Graph.START }
  reachable[Graph.START] = true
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
