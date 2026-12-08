-- Vigia de escadas das rotas Rounin Waraji: se o andar mudar fora de uma troca prevista na rota,
-- pausa o CaveBot e o TargetBot, volta pela escada ao lado e continua do mesmo waypoint.
-- Se nao conseguir voltar, para tudo e toca o alarme. Registro em storage/vigia_escada.txt.

local ROUTE = "rouninwaraji"   -- so age em perfis do CaveBot com esse nome (FARM / TASK)
local WINDOW = 3               -- folga (acoes) em torno do waypoint atual para aceitar a troca prevista
local NEAR = 8                 -- acima disso e teleporte / morte, nao escada
local SEARCH = 3               -- raio para procurar a escada de volta
local STEP_MS = 1500           -- espera depois de pisar / usar
local LIMIT_MS = 25000         -- tempo maximo para voltar
local IDLE_MS = 60000          -- parado sem alvo: avisa

local recovery = nil           -- volta em andamento
local stillPos, stillSince = nil, now
local lines = {}

local function log(text)
  local ok, stamp = pcall(function() return os.date("%d/%m %H:%M:%S") end)
  lines[#lines + 1] = tostring(ok and stamp or math.floor(now / 1000)) .. " " .. text
  while #lines > 200 do table.remove(lines, 1) end
  pcall(g_resources.writeFileContents, configDir .. "/storage/vigia_escada.txt", table.concat(lines, "\r\n"))
end

local function alarm(text)
  warn("[Vigia escada] " .. text)
  log(text)
  pcall(playSound, "/sounds/alarm.ogg")
end

local function coords(pos)
  return pos.x .. "," .. pos.y .. "," .. pos.z
end

local function gap(a, b)
  return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

local function watching()
  if CaveBot.isOff() then return false end
  local profile = tostring(CaveBot.getCurrentProfile() or ""):lower()
  return profile:find(ROUTE, 1, true) ~= nil
end

-- waypoint atual, trecho vigiado (da viagem ate antes do descanso) e trocas de andar previstas
local function routeState()
  local list = CaveBot.actionList
  local children = list and list:getChildren() or {}
  local focused = list and list:getFocusedChild()
  local current, first, last = nil, 1, #children
  local planned, previous = {}, nil
  for index, child in ipairs(children) do
    if child == focused then current = index end
    if child.action == "label" then
      local name = tostring(child.value):lower()
      if name == "viagem" then first = index end
      if name == "descanso" then last = index end
    elseif child.action == "goto" then
      local x, y, z = tostring(child.value):match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
      if x then
        local point = { x = tonumber(x), y = tonumber(y), z = tonumber(z), index = index }
        if previous and previous.z ~= point.z then
          planned[#planned + 1] = { from = previous, to = point }
        end
        previous = point
      end
    end
  end
  local inside = current ~= nil and current >= first and current <= last
  return inside, current, planned
end

local function expected(oldPos, newPos, current, planned)
  for _, change in ipairs(planned) do
    if change.from.z == oldPos.z and change.to.z == newPos.z and gap(oldPos, change.from) <= 1
      and current >= change.from.index - WINDOW and current <= change.to.index + WINDOW then
      return true
    end
  end
  return false
end

VigiaEscada = { recovering = function() return recovery ~= nil end }

local function finish()
  if recovery and recovery.target then TargetBot.setOn() end
  recovery = nil
  stillPos, stillSince = nil, now
end

onPlayerPositionChange(function(newPos, oldPos)
  if recovery or not newPos or not oldPos or newPos.z == oldPos.z then return end
  if math.abs(newPos.z - oldPos.z) ~= 1 or gap(newPos, oldPos) > NEAR then return end
  if not watching() then return end
  if SaidaCave and SaidaCave.reversing() then return end   -- escada de volta usada de proposito
  local inside, current, planned = routeState()
  if not inside or expected(oldPos, newPos, current, planned) then return end
  recovery = { z = oldPos.z, from = { x = oldPos.x, y = oldPos.y, z = oldPos.z }, since = now,
    target = TargetBot.isOn(), tries = {}, wait = now + 500 }
  CaveBot.delay(2000)
  CaveBot.resetWalking()
  if recovery.target then TargetBot.setOff() end
  g_game.cancelAttackAndFollow()
  log("mudou de andar sem querer: " .. coords(oldPos) .. " -> " .. coords(newPos) .. " (acao " .. current .. ")")
end)

-- escada do NTO: tile que da para pisar mas o caminho automatico evita (nem sempre e amarela no minimapa)
local function isStair(pos)
  local color = g_map.getMinimapColor(pos)
  if color >= 210 and color <= 213 then return true end
  local tile = g_map.getTile(pos)
  if not tile then return false end
  local ok, result = pcall(function() return tile:isWalkable() and not tile:isPathable() end)
  return ok and result == true
end

-- candidatas perto do personagem: primeiro as vizinhas, por ultimo a de baixo dos pes
local function stairTiles(pos)
  local found = {}
  for dx = -SEARCH, SEARCH do
    for dy = -SEARCH, SEARCH do
      local at = { x = pos.x + dx, y = pos.y + dy, z = pos.z }
      if isStair(at) then
        local distance = gap(pos, at)
        found[#found + 1] = { pos = at, distance = distance,
          order = (distance == 0 and 99 or distance * 10) + (dx ~= 0 and dy ~= 0 and 1 or 0) }
      end
    end
  end
  table.sort(found, function(a, b) return a.order < b.order end)
  return found
end

-- direcao do passo para um sqm vizinho
local DIRS = { ["0,-1"] = 0, ["1,0"] = 1, ["0,1"] = 2, ["-1,0"] = 3,
  ["1,-1"] = 4, ["1,1"] = 5, ["-1,1"] = 6, ["-1,-1"] = 7 }

local function walkOnto(me, pos)
  local path = findPath(me, pos, 10, { precision = 0, ignoreNonPathable = true })
  if not path or not path[1] then return false end
  g_game.walk(path[1], false)
  return true
end

local function stepOff(me)
  for dir, delta in pairs({ [0] = { 0, -1 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { -1, 0 } }) do
    local tile = g_map.getTile({ x = me.x + delta[1], y = me.y + delta[2], z = me.z })
    if tile and tile:isWalkable() and not isStair({ x = me.x + delta[1], y = me.y + delta[2], z = me.z }) then
      g_game.walk(dir, false)
      return
    end
  end
end

macro(100, function()
  if not recovery then return end
  if CaveBot.isOff() then finish() return end   -- desligado pelo jogador
  CaveBot.delay(1000)
  if now < recovery.wait then return end
  local me = player:getPosition()
  if me.z == recovery.z then
    log("voltou ao andar certo em " .. coords(me))
    CaveBot.resetWalking()
    finish()
    return
  end
  if now - recovery.since > LIMIT_MS then
    alarm("nao consegui voltar para o andar " .. recovery.z .. " (estou em " .. coords(me) .. "). CaveBot desligado.")
    CaveBot.setOff()
    finish()          -- TargetBot religado para o personagem se defender
    return
  end
  -- primeira escada ainda nao esgotada: pisa nela; se nao mudar de andar, tenta usar
  local stairs = stairTiles(me)
  if #stairs == 0 and not recovery.empty then
    recovery.empty = true
    log("nenhuma escada perto de " .. coords(me))
  end
  for _, stair in ipairs(stairs) do
    local key = coords(stair.pos)
    local tries = recovery.tries[key] or 0
    if tries < 4 then
      if stair.distance == 0 then
        if tries == 0 then
          stepOff(me)             -- caiu em cima dela: sai para pisar de novo
          recovery.tries[key] = 1
        else
          local tile = g_map.getTile(stair.pos)
          if tile and tile:getTopUseThing() then use(tile:getTopUseThing()) end
          recovery.tries[key] = tries + 1
        end
        recovery.wait = now + STEP_MS
      elseif stair.distance == 1 then
        if tries < 2 then
          g_game.walk(DIRS[(stair.pos.x - me.x) .. "," .. (stair.pos.y - me.y)], false)
        else
          local tile = g_map.getTile(stair.pos)
          if tile and tile:getTopUseThing() then use(tile:getTopUseThing()) end
        end
        log("tentando a escada " .. key .. " (" .. (tries < 2 and "pisar" or "usar") .. ")")
        recovery.tries[key] = tries + 1
        recovery.wait = now + STEP_MS
      elseif walkOnto(me, stair.pos) then
        recovery.wait = now + 300
      else
        recovery.tries[key] = 4   -- sem caminho
      end
      return
    end
  end
end)

-- parado muito tempo sem alvo (player bloqueando, canto preso): so avisa
macro(1000, function()
  if recovery or not watching() then stillPos = nil return end
  local inside, current = routeState()
  local me = player:getPosition()
  if not inside or g_game.getAttackingCreature() or not stillPos or stillPos.x ~= me.x or stillPos.y ~= me.y
    or stillPos.z ~= me.z then
    stillPos, stillSince = me, now
    return
  end
  if now - stillSince > IDLE_MS then
    alarm("parado ha 1 minuto em " .. coords(me) .. " (acao " .. current .. "). Confira o caminho.")
    CaveBot.resetWalking()
    stillSince = now
  end
end)
