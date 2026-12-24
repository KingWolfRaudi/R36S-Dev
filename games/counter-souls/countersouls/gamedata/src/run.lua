-- Estado puro de una run y reglas de fragmentos al morir/ganar.
local Run = {}

local Assembler = require("src.assembler")
local Graph = require("src.graph")
local Pieces = require("src.pieces")
local Populate = require("src.populate")
local Economy = require("src.economy")

-- Crea una run nueva: ensambla el nivel y poblacion de cada nodo.
-- Devuelve run o nil, err.
function Run.new(seed)
  local level, err = Assembler.assemble(seed)
  if not level then return nil, err end
  local run = {
    requested_seed = seed,
    seed = level.seed,
    level = level,
    rooms = {},
    cleared = {},
    looted = {},
    visited = {},
    entry_from = nil,
    frag_run = 0,
    time = 0,
    mods = { dmg_mult = 1 },
    kills = 0,
  }
  for _, id in ipairs(Graph.order) do
    local entry = level.nodes[id]
    local piece = Pieces.get(entry.piece)
    run.rooms[id] = Populate.room(id, Graph.nodes[id], piece, level.seed, entry.x, entry.y)
  end
  return run
end

function Run.room(run, node_id)
  return run.rooms[node_id]
end

function Run.mark_visited(run, node_id)
  run.visited[node_id] = true
end

function Run.is_cleared(run, node_id)
  return run.cleared[node_id] == true
end

function Run.mark_cleared(run, node_id)
  run.cleared[node_id] = true
end

function Run.is_looted(run, node_id)
  return run.looted[node_id] == true
end

function Run.mark_looted(run, node_id)
  run.looted[node_id] = true
end

function Run.add_fragments(run, amount)
  local n = math.floor(tonumber(amount) or 0)
  if n < 0 then n = 0 end
  run.frag_run = run.frag_run + n
  return run.frag_run
end

-- Muerte: se pierde la fraccion configurada de los fragmentos del run sin
-- gastar; el resto pasa al banco. El banco previo no se toca.
-- Devuelve lost, kept.
function Run.on_death(run, profile)
  local frac = Economy.loss_fraction(profile)
  local lost, kept = Economy.loss_on_death(run.frag_run, frac)
  profile.frag_banco = (profile.frag_banco or 0) + kept
  run.frag_run = 0
  return lost, kept
end

-- Victoria: el 100% de los fragmentos del run sin gastar pasa al banco.
-- Devuelve banked.
function Run.on_victory(run, profile)
  local banked = math.max(0, math.floor(run.frag_run))
  profile.frag_banco = (profile.frag_banco or 0) + banked
  run.frag_run = 0
  return banked
end

-- Dano efectivo del jugador con los modificadores temporales del run.
function Run.player_damage(stats, run)
  local mult = (run and run.mods and run.mods.dmg_mult) or 1
  return stats.dmg * mult
end

return Run
