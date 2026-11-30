-- Rotas TASK e FARM do Jaakuna Tako: a hunt e so no andar 6. Se o personagem subir uma escada sem querer (andar 5
-- ou 4 dentro da cave, onde ficam os Tsuyoi Kyojin), desce na hora: pausa CaveBot e TargetBot,
-- larga o alvo e anda ate a escada de descida. Nao desliga nada: depois de descer tudo volta sozinho.
-- So age com o CaveBot ligado em uma dessas duas configs.

local ROUTES = { TASKJaakunaTako = true, FARMJaakunaTako = true }
local HUNT_FLOOR = 6
local AREA = { minX = 1400, maxX = 1520, minY = 1775, maxY = 1865 }

-- escadas de descida (mesmas da rota dos Kyojins)
local DOWN = {
  [5] = { { x = 1474, y = 1812, z = 5 }, { x = 1441, y = 1824, z = 5 }, { x = 1438, y = 1804, z = 5 } },
  [4] = { { x = 1497, y = 1817, z = 4 }, { x = 1431, y = 1803, z = 4 } },
}

local ALARM_AFTER = 10000    -- preso la em cima por esse tempo: toca o alarme
local ALARM_EVERY = 5000
local REPEAT_WINDOW = 60000  -- subiu de novo dentro disso: pula para o proximo waypoint

local upSince, nextAlarm, lastRescue = nil, 0, nil

local function gap(a, b)
  return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

local function inCave(pos)
  return pos.x >= AREA.minX and pos.x <= AREA.maxX and pos.y >= AREA.minY and pos.y <= AREA.maxY
end

-- anda um passo em direcao a escada mais proxima que tiver caminho
local function walkDown(pos)
  local stairs = {}
  for _, stair in ipairs(DOWN[pos.z]) do stairs[#stairs + 1] = stair end
  table.sort(stairs, function(a, b) return gap(pos, a) < gap(pos, b) end)

  -- em cima do ponto da escada sem ter descido: sai e entra de novo
  if gap(pos, stairs[1]) == 0 then
    g_game.walk(math.random(0, 3), false)
    return
  end
  -- primeiro desviando das criaturas; se estiver cercado, tenta mesmo assim
  for _, avoid in ipairs({ false, true }) do
    for _, stair in ipairs(stairs) do
      if gap(pos, stair) <= 40 and CaveBot.walkTo(stair, 40,
          { ignoreNonPathable = true, precision = 0, ignoreCreatures = avoid, allowUnseen = true }) then
        return
      end
    end
  end
end

-- sem nome: roda sempre, sem botao na interface
macro(100, function()
  if not CaveBot.isOn() or not ROUTES[CaveBot.getCurrentProfile() or ""] then
    upSince = nil
    return
  end
  local pos = player:getPosition()

  if not (inCave(pos) and DOWN[pos.z]) then
    if upSince then
      upSince = nil
      -- subiu duas vezes seguidas: o waypoint atual deve passar pela escada, entao segue adiante
      if pos.z == HUNT_FLOOR and lastRescue and now - lastRescue < REPEAT_WINDOW then
        local list = CaveBot.actionList
        local index = list:getChildIndex(list:getFocusedChild())
        local following = list:getChildByIndex(index + 1)
        if following and following.action == "goto" then list:focusChild(following) end
      end
      lastRescue = now
    end
    return
  end

  if not upSince then
    upSince = now
    nextAlarm = now + ALARM_AFTER
    warn("[Jaakuna] subiu para o andar " .. pos.z .. ", descendo.")
  end
  -- pausa renovada a cada volta; some 1 s depois de descer
  CaveBot.delay(1000)
  if TargetBot then TargetBot.delay(1000) end
  if g_game.isAttacking() or g_game.isFollowing() then
    g_game.cancelAttackAndFollow()
  end

  if now >= nextAlarm then
    nextAlarm = now + ALARM_EVERY
    warn("[Jaakuna] ainda no andar " .. pos.z .. "! Desca manualmente.")
    pcall(playSound, "/sounds/alarm.ogg")
  end

  if not player:isWalking() then
    walkDown(pos)
  end
end)
