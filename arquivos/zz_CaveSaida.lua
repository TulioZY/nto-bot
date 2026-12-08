-- Saida rapida da cave: do ponto atual ate o fim do trecho hunt pelo caminho mais curto, pulando entre
-- waypoints proximos do mesmo andar. So muda o waypoint atual do CaveBot: escadas, "use" e jumps continuam
-- sendo feitos pela propria rota. Tambem volta por escadas de pisar no sentido contrario ao gravado (a escada
-- de volta fica ao lado da usada na ida). Ao chegar na saida segue para o label "voltar".

local SHORTCUT = 6      -- distancia maxima de um atalho
local START = 15        -- distancia maxima ate o waypoint de entrada no calculo
local MAX_STEPS = 10    -- caminho maior que isso entre dois waypoints = parede no meio
local STUCK_MS = 20000  -- sem avancar: recalcula
local BACK_MS = 10000   -- tempo maximo para voltar por uma escada
local DIRS = { ["0,-1"] = 0, ["1,0"] = 1, ["0,1"] = 2, ["-1,0"] = 3,
  ["1,-1"] = 4, ["1,1"] = 5, ["-1,1"] = 6, ["-1,-1"] = 7 }

local run = nil         -- saida em andamento

local function gap(a, b)
  return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

local function say(text)
  warn("[Saida da cave] " .. text)
end

-- waypoints do trecho hunt; stair = pisar nele muda de andar (nao serve de ponta de atalho)
local function readNodes()
  local list = CaveBot.actionList
  local nodes, inside, between = {}, false, false
  for index, child in ipairs(list and list:getChildren() or {}) do
    if child.action == "label" and tostring(child.value):lower() == "hunt" then
      inside = true
    elseif child.action == "label" and tostring(child.value):lower() == "voltar" then
      break
    elseif inside and child.action == "goto" then
      local x, y, z = tostring(child.value):match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
      if x then
        local node = { x = tonumber(x), y = tonumber(y), z = tonumber(z), index = index }
        local previous = nodes[#nodes]
        if previous and previous.z ~= node.z and not between then previous.stair = true end
        nodes[#nodes + 1] = node
        between = false
      end
    elseif inside and child.action ~= "label" then
      between = true
    end
  end
  return nodes
end

-- escadas de pisar que podem ser refeitas ao contrario: do waypoint depois da troca para o de antes dela.
-- Escada de volta: no outro andar, um sqm a leste da usada para subir ou a oeste da usada para descer.
local function reverseStairs(nodes)
  local edges = {}
  for u = 3, #nodes do
    local a, b = nodes[u - 1], nodes[u]
    if a.stair and a.z ~= b.z then
      local k = u - 2
      while k > 1 and nodes[k].z == a.z and gap(nodes[k], a) == 0 do k = k - 1 end
      if nodes[k].z == a.z then
        local stair = { x = a.x + (b.z < a.z and 1 or -1), y = a.y, z = b.z }
        edges[u] = { to = k, stair = stair, z = a.z, cost = gap(b, stair) + gap(a, nodes[k]) }
      end
    end
  end
  return edges
end

local function isStair(pos)
  local tile = g_map.getTile(pos)
  if not tile then return false end
  local ok, result = pcall(function() return tile:isWalkable() and not tile:isPathable() end)
  return ok and result == true
end

local function walkable(from, to)
  local path = findPath(from, to, 20, { ignoreCreatures = true, precision = 1 })
  return path ~= nil and #path <= MAX_STEPS
end

-- menor caminho (Dijkstra) do personagem ate o ultimo waypoint do trecho hunt
local function plan(nodes, blocked, back)
  local me = player:getPosition()
  local goal = #nodes
  local cost, from, done = {}, {}, {}
  local function open(range)
    local any = false
    for i, node in ipairs(nodes) do
      if node.z == me.z and gap(me, node) <= range and (gap(me, node) <= 1 or findPath(me, node, 30,
        { ignoreCreatures = true, precision = 1 })) then
        cost[i], any = gap(me, node), true
      end
    end
    return any
  end
  if not open(SHORTCUT) and not open(START) then return nil end
  while true do
    local best = nil
    for i, value in pairs(cost) do
      if not done[i] and (not best or value < cost[best]) then best = i end
    end
    if not best then return nil end
    if best == goal then break end
    done[best] = true
    local a = nodes[best]
    local function relax(j)
      local value = cost[best] + gap(a, nodes[j])
      if not done[j] and (not cost[j] or value < cost[j]) then cost[j], from[j] = value, best end
    end
    if best < goal then relax(best + 1) end
    local reverse = back[best]
    if reverse and not blocked[best .. ">" .. reverse.to] then
      local j, value = reverse.to, cost[best] + reverse.cost
      if not done[j] and (not cost[j] or value < cost[j]) then cost[j], from[j] = value, best end
    end
    if not a.stair then
      for j, b in ipairs(nodes) do
        if j ~= best and j ~= best + 1 and b.z == a.z and not b.stair and gap(a, b) <= SHORTCUT
          and not blocked[best .. ">" .. j] then
          relax(j)
        end
      end
    end
  end
  local path, at = {}, goal
  while at do
    table.insert(path, 1, at)
    at = from[at]
  end
  return path, cost[goal]
end

local function focus(node)
  local list = CaveBot.actionList
  local child = list:getChildren()[node.index]
  if not child then return end
  CaveBot.resetWalking()
  list:focusChild(child)
end

local function replan()
  run.back = nil
  local path, distance = plan(run.nodes, run.blocked, run.reverse)
  if not path then return false end
  run.path, run.step, run.since = path, 1, now
  focus(run.nodes[path[1]])
  return true, distance
end

SaidaCave = {}

function SaidaCave.running()
  return run ~= nil
end

function SaidaCave.reversing()
  return run ~= nil and run.back ~= nil
end

function SaidaCave.stop()
  run = nil
end

function SaidaCave.start()
  if CaveBot.isOff() then say("ligue o CaveBot com a rota primeiro.") return false end
  local nodes = readNodes()
  if #nodes < 2 then say("a rota atual nao tem os labels hunt e voltar.") return false end
  run = { nodes = nodes, blocked = {}, reverse = reverseStairs(nodes) }
  local ok, distance = replan()
  if not ok then
    run = nil
    say("nao achei um waypoint da cave por perto.")
    return false
  end
  TargetBot.setOff()
  say("saindo: " .. distance .. " sqm ate a saida.")
  return true
end

-- volta pela escada: pausa o CaveBot, anda ate o lado dela e pisa
local function goBack(me)
  local back = run.back
  CaveBot.delay(600)
  run.since = now
  if me.z == back.z then
    local target = run.nodes[back.to]
    run.back = nil
    focus(target)
    return
  end
  local failed = now - back.since > BACK_MS or me.z ~= back.stair.z
  if not failed and gap(me, back.stair) <= 6 and g_map.getTile(back.stair) and not isStair(back.stair) then
    failed = true          -- nao e escada: usa outro caminho
  end
  if failed then
    run.blocked[back.key] = true
    say("nao deu para voltar pela escada, usando outro caminho.")
    replan()
    return
  end
  if now < back.wait then return end
  back.wait = now + 350
  if gap(me, back.stair) <= 1 then
    local dir = DIRS[(back.stair.x - me.x) .. "," .. (back.stair.y - me.y)]
    if dir then g_game.walk(dir, false) end
  else
    local path = findPath(me, back.stair, 20, { ignoreCreatures = true, precision = 1 })
    if path and path[1] then g_game.walk(path[1], false) end
  end
end

macro(100, function()
  if not run then return end
  if CaveBot.isOff() then run = nil return end
  local me = player:getPosition()
  if run.back then goBack(me) return end
  -- avanca pelos waypoints ja alcancados (olha alguns adiante, o CaveBot pode passar direto)
  for ahead = math.min(run.step + 3, #run.path), run.step, -1 do
    local node = run.nodes[run.path[ahead]]
    if node.z == me.z and gap(me, node) <= 1 then
      run.since = now
      if ahead == #run.path then
        run = nil
        say("na saida, voltando para a cidade.")
        CaveBot.resetWalking()
        CaveBot.gotoLabel("voltar")
        return
      end
      run.step = ahead + 1
      local current, target = run.path[ahead], run.path[ahead + 1]
      local reverse = run.reverse[current]
      if reverse and reverse.to == target then
        run.back = { stair = reverse.stair, z = reverse.z, to = target, key = current .. ">" .. target,
          since = now, wait = 0 }
        CaveBot.delay(600)
        CaveBot.resetWalking()
      elseif target ~= current + 1 then
        if walkable(me, run.nodes[target]) then
          focus(run.nodes[target])
        else
          run.blocked[current .. ">" .. target] = true
          replan()
        end
      end
      return
    end
  end
  if now - run.since > STUCK_MS then
    run.since = now
    replan()
  end
end)

