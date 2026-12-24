-- Navegacion pura sobre el nivel 2D: rutas por conexiones entre salas.
local Nav = {}

-- BFS por salas usando las conexiones del nivel (arbol + atajos).
-- Devuelve lista de indices de conexion [c1, c2, ...] de from_id a to_id,
-- o nil si no hay ruta. Si from_id == to_id devuelve tablas vacia.
function Nav.path(level, from_id, to_id)
  if from_id == to_id then return {} end
  if not level or not level.nodes[from_id] or not level.nodes[to_id] then return nil end
  local prev_room = { [from_id] = false }
  local prev_conn = {}
  local queue = { from_id }
  local head = 1
  while head <= #queue do
    local id = queue[head]; head = head + 1
    local node = level.nodes[id]
    for _, ci in ipairs(node.conns or {}) do
      local conn = level.connections[ci]
      local other = (conn.a == id) and conn.b or conn.a
      if prev_room[other] == nil then
        prev_room[other] = id
        prev_conn[other] = ci
        if other == to_id then
          local path = {}
          local cur = to_id
          while cur ~= from_id do
            table.insert(path, 1, prev_conn[cur])
            cur = prev_room[cur]
          end
          return path
        end
        queue[#queue + 1] = other
      end
    end
  end
  return nil
end

-- Elige el primer objetivo de la lista que no este hecho y sea alcanzable.
-- done: mapa id -> boolean. Devuelve target_id, first_conn_index, path.
function Nav.choose_target(level, from_id, order, done)
  for _, target in ipairs(order) do
    if not (done and done[target]) then
      local path = Nav.path(level, from_id, target)
      if path then
        if #path == 0 then
          return target, nil, path
        end
        return target, path[1], path
      end
    end
  end
  return nil, nil, nil
end

return Nav
