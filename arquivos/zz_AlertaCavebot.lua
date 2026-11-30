-- Alerta quando o CaveBot passa 10 s andando sem chegar a nenhum waypoint (goto).
-- Nao conta o tempo em que o TargetBot esta lutando/lootando nem acoes que nao sao goto
-- (esperas, falas com NPC). So avisa: nao muda a rota nem desliga nada.

local LIMIT = 10000   -- ms sem chegar a um waypoint

local stuck, lastTick = 0, 0

-- zera a contagem sempre que um goto e concluido
local go = CaveBot.Actions and CaveBot.Actions["goto"]
if not go then
  warn("[Alerta CaveBot] acao goto nao encontrada; alerta indisponivel.")
  return
end
local original = go.callback
go.callback = function(value, retries, prev)
  local result = original(value, retries, prev)
  if result == true then stuck = 0 end
  return result
end

local function fighting()
  return TargetBot and TargetBot.isActive() and not TargetBot.isCaveBotActionAllowed()
end

setDefaultTab("Cave")
macro(500, "Alerta Cavebot travado", function()
  local elapsed = now - lastTick
  lastTick = now
  -- macro ou CaveBot recem-ligado: comeca do zero
  if elapsed > 2000 or not CaveBot.isOn() then
    stuck = 0
    return
  end
  if fighting() then return end
  local current = CaveBot.actionList and CaveBot.actionList:getFocusedChild()
  if not current or current.action ~= "goto" then return end
  stuck = stuck + elapsed
  if stuck >= LIMIT then
    stuck = 0   -- repete a cada 10 s enquanto continuar travado
    warn("[Alerta CaveBot] 10 s sem chegar a um waypoint: " .. tostring(current.value))
    pcall(playSound, "/sounds/alarm.ogg")
  end
end)
