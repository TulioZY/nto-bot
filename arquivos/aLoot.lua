-- Looting do TargetBot (um arquivo so; nome em "a" para carregar depois do _Loader-Estrutura):
-- 1) botao "Looting: ON/OFF": desligado, ataca mas nao looteia (lista e bolsas ficam como estao);
-- 2) lootear assim que o mob morre: segura o CaveBot ate o corpo entrar na fila e ser looteado.
-- Para desfazer, apague este arquivo.
local HOLD = 600     -- ms de espera pelo corpo depois da morte
local RANGE = 6      -- mesmo alcance que o looting usa para guardar o corpo

local looting = TargetBot and TargetBot.Looting
local list = TargetBot and TargetBot.targetList
if not looting or not list or not TargetBot.isActive then
  warn("[Looting] TargetBot nao encontrado; botao e espera do loot indisponiveis.")
  return
end

-- ---------------------------------------------------------------- botao
local panel = list:getParent():getParent()   -- lista -> listPanel -> painel do TargetBot

local button = setupUI([[
BotSwitch
  height: 20
  margin-top: 2
  margin-bottom: 2
  text-align: center
  font: verdana-11px-rounded
]], panel)
panel:moveChildToIndex(button, 6)   -- logo abaixo de Danger, acima da lista

local function show()
  button:setOn(not storage.lootOff)
  button:setText(storage.lootOff and "Looting: OFF" or "Looting: ON")
end

button.onClick = function()
  storage.lootOff = not storage.lootOff
  show()
end
show()

local process, getStatus = looting.process, looting.getStatus

looting.process = function(targets, dangerLevel)
  if storage.lootOff then
    looting.list = {}   -- corpos mortos agora nao ficam na fila para depois
    return false
  end
  return process(targets, dangerLevel)
end

looting.getStatus = function()
  if storage.lootOff then return "" end
  return getStatus()
end

-- ---------------------------------------------------------------- lootear na hora
local holdUntil = 0

local function enabled()
  return not storage.lootOff and TargetBot.isOn()
end

local function died(creature)
  if not enabled() or isInPz() or not creature:isMonster() then return end
  if not vBot.lootConainers or not vBot.lootConainers[1] then return end   -- sem bolsa de loot
  local mine, theirs = pos(), creature:getPosition()
  if not theirs or theirs.z ~= mine.z or getDistanceBetween(mine, theirs) > RANGE then return end
  local params = TargetBot.Creature.calculateParams(creature, {})
  if not params.config or params.config.dontLoot then return end
  holdUntil = now + HOLD
end

onCreatureHealthPercentChange(function(creature, healthPercent)
  if healthPercent <= 0 then died(creature) end
end)
onCreatureDisappear(died)

local isActive = TargetBot.isActive

TargetBot.isActive = function()
  if isActive() then return true end
  if not enabled() then return false end
  if now < holdUntil then return true end
  -- "Looting" so aparece quando ha corpo na fila e da para pegar (sem "No cap" / "No space")
  return #TargetBot.Looting.list > 0 and TargetBot.Looting.getStatus() == "Looting"
end
