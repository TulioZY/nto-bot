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

-- usado pelo Auto Hagoromo para desligar e religar o looting com o botao atualizado
LootingSwitch = {
  isOn = function() return not storage.lootOff end,
  set = function(on)
    storage.lootOff = not on
    show()
  end,
}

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


-- ---------------------------------------------------------------- loot especifico (ate 2 IDs)
-- Ligado: o looting pega SOMENTE os IDs digitados (ignora a lista de itens e "todos os itens").
-- Desligado: volta ao looting normal. Os IDs ficam salvos neste personagem.
storage.lootEsp = storage.lootEsp or {}
local esp = storage.lootEsp

local accent = corText or "#F072DC"
local window = setupUI([[
UIWindow
  size: 220 190
  padding: 10
  background-color: #000000CC
  draggable: true
  focusable: true
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    font: verdana-11px-rounded
    text: ~~ LOOT ESPECIFICO ~~
    color: ]] .. accent .. [[


  Label
    id: label1
    anchors.top: header.bottom
    anchors.left: parent.left
    margin-top: 12
    text: ID item 1:
    font: verdana-11px-rounded

  TextEdit
    id: edit1
    anchors.verticalCenter: label1.verticalCenter
    anchors.left: parent.left
    anchors.right: parent.right
    margin-left: 80

  Label
    id: label2
    anchors.top: label1.bottom
    anchors.left: parent.left
    margin-top: 14
    text: ID item 2:
    font: verdana-11px-rounded

  TextEdit
    id: edit2
    anchors.verticalCenter: label2.verticalCenter
    anchors.left: parent.left
    anchors.right: parent.right
    margin-left: 80

  BotSwitch
    id: onSwitch
    anchors.top: edit2.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 8
    height: 20
    text: LOOTAR SO ESSES
    text-align: center
    font: verdana-11px-rounded
    image-source:
    background-color: #00000066
    $on:
      color: ]] .. accent .. [[

    $!on:
      color: #FFFFFF

  Label
    id: info
    anchors.top: onSwitch.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 4
    height: 28
    text-wrap: true
    font: verdana-11px-rounded
    color: #FFFFFF

  Button
    id: closeButton
    text: Fechar
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    width: 80
]], g_ui.getRootWidget())

window:breakAnchors()
window:setPosition(esp.pos or { x = 90, y = 130 })
window:hide()

local espButton = setupUI([[
BotSwitch
  height: 20
  margin-top: 2
  margin-bottom: 2
  text-align: center
  font: verdana-11px-rounded
]], panel)
panel:moveChildToIndex(espButton, 7)   -- logo abaixo do botao Looting

local function digits(widget)
  local text = tostring(widget:getText()):gsub("%s", "")
  if not text:match("^%d+$") then return nil end
  local id = tonumber(text)
  if id < 1 then return nil end
  return id
end

-- Elementos (IDs 15163 a 15182): botao "Loot: TUDO / SO ELEMENTOS". Em "SO ELEMENTOS" o looting pega apenas
-- esses itens (passes e o resto ficam no corpo). Em "TUDO" funciona como sempre (lista de itens do TargetBot).
-- O Loot especifico, quando ligado, tem prioridade e desliga este modo. Fica salvo por personagem.
local ELEM_FIRST, ELEM_LAST = 15163, 15182
local espIds = nil
local elemIds = {}
for id = ELEM_FIRST, ELEM_LAST do elemIds[id] = true end

local elemButton = setupUI([[
BotSwitch
  height: 20
  margin-top: 2
  margin-bottom: 2
  text-align: center
  font: verdana-11px-rounded
]], panel)
panel:moveChildToIndex(elemButton, 8)   -- logo abaixo do Loot especifico

local function refreshOnly()
  if espIds then
    looting.onlyIds = espIds
  elseif storage.lootElementos then
    looting.onlyIds = elemIds
  else
    looting.onlyIds = nil
  end
  elemButton:setOn(storage.lootElementos and true or false)
  elemButton:setText(storage.lootElementos and "Loot: SO ELEMENTOS" or "Loot: TUDO")
end

-- aplica o estado: define (ou limpa) a lista que o looting.lua consulta
local function apply()
  local ids, any = {}, false
  for _, id in ipairs({ digits(window.edit1) or 0, digits(window.edit2) or 0 }) do
    if id > 0 then ids[id] = true any = true end
  end
  if esp.on and not any then
    esp.on = false
    window.info:setText("Digite pelo menos 1 ID")
  elseif esp.on then
    window.info:setText("Lootando so os IDs acima")
  else
    window.info:setText("Desligado: looting normal")
  end
  espIds = esp.on and ids or nil
  if esp.on then storage.lootElementos = false end   -- loot especifico tem prioridade
  refreshOnly()
  window.onSwitch:setOn(esp.on and true or false)
  espButton:setOn(esp.on and true or false)
  espButton:setText(esp.on and "Loot especifico: ON" or "Loot especifico: OFF")
end

window.edit1:setText(esp.id1 or "")
window.edit2:setText(esp.id2 or "")
window.edit1:setTooltip("ID do item a lootear (deixe vazio se nao usar)")
window.edit2:setTooltip("Segundo ID, opcional")
window.edit1.onTextChange = function(_, text) esp.id1 = text apply() end
window.edit2.onTextChange = function(_, text) esp.id2 = text apply() end
window.onSwitch.onClick = function()
  esp.on = not esp.on
  apply()
end

local function fechar()
  esp.pos = { x = window:getX(), y = window:getY() }
  window:hide()
end

elemButton.onClick = function()
  storage.lootElementos = not storage.lootElementos
  if storage.lootElementos then esp.on = false end   -- um modo por vez
  apply()
end

window.closeButton.onClick = fechar
espButton.onClick = function()
  if window:isVisible() then return fechar() end
  window:show()
  window:raise()
  window:focus()
end
apply()
