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
-- ordem do painel: ... Danger, tabela de mobs, Show target editor (e o editor), Looting e os botoes de loot
pcall(function()
    panel:moveChildToIndex(panel.listPanel, 6)
    panel:moveChildToIndex(panel.configButton, 7)
    panel:moveChildToIndex(panel.editor, 8)
end)
panel:moveChildToIndex(button, 9)   -- logo abaixo do editor de alvos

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
  size: 250 214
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
    margin-top: 18
    text: ID item 1:
    font: verdana-11px-rounded

  BotItem
    id: slot1
    anchors.verticalCenter: label1.verticalCenter
    anchors.right: parent.right

  TextEdit
    id: edit1
    anchors.verticalCenter: label1.verticalCenter
    anchors.left: parent.left
    anchors.right: slot1.left
    margin-left: 70
    margin-right: 6

  Label
    id: label2
    anchors.top: label1.bottom
    anchors.left: parent.left
    margin-top: 28
    text: ID item 2:
    font: verdana-11px-rounded

  BotItem
    id: slot2
    anchors.verticalCenter: label2.verticalCenter
    anchors.right: parent.right

  TextEdit
    id: edit2
    anchors.verticalCenter: label2.verticalCenter
    anchors.left: parent.left
    anchors.right: slot2.left
    margin-left: 70
    margin-right: 6

  BotSwitch
    id: onSwitch
    anchors.top: slot2.bottom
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

if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, false) end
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
panel:moveChildToIndex(espButton, panel:getChildIndex(button) + 1)   -- logo abaixo do botao Looting

local function digits(widget)
    local text = tostring(widget:getText()):gsub("%s", "")
    if not text:match("^%d+$") then return nil end
    local id = tonumber(text)
    if id < 1 then return nil end
    return id
end

-- quadrado ao lado do campo de ID: mostra o item digitado e aceita arrastar um item para preencher o campo
local function bindSlot(slot, edit, onText)
    local syncing = false
    local function show()
        local id = digits(edit)
        syncing = true
        slot:setItemId((id and id >= 100 and id <= 65535) and id or 0)
        syncing = false
    end
    edit.onTextChange = function(_, text)
        if onText then onText(text) end
        if not syncing then show() end
    end
    slot.onItemChange = function(widget)
        if syncing then return end
        local id = widget:getItemId()
        syncing = true
        edit:setText(id > 0 and tostring(id) or "")
        syncing = false
    end
    show()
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
panel:moveChildToIndex(elemButton, panel:getChildIndex(espButton) + 1)   -- logo abaixo do Loot especifico
elemButton:setVisible(false)   -- substituido pelas Categorias de loot (loot_categorias.lua)
storage.lootElementos = false

local function refreshOnly()
    if espIds then
        looting.onlyIds = espIds
    elseif storage.lootElementos then
        looting.onlyIds = elemIds
    else
        looting.onlyIds = LootCat and LootCat.onlyIds() or nil   -- categorias de loot / filtro da task (loot_categorias.lua)
    end
    -- Task automatica ligada e nenhuma task em andamento: os IDs de task nao sao pegos (nem no modo TUDO)
    looting.blockIds = (not espIds and not storage.lootElementos and LootCat and LootCat.blockedIds and LootCat.blockedIds()) or nil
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
bindSlot(window.slot1, window.edit1, function(text) esp.id1 = text apply() end)
bindSlot(window.slot2, window.edit2, function(text) esp.id2 = text apply() end)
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

-- ---------------------------------------------------------------- bags por item
-- Regra "item -> bag": o item looteado vai para a bag desse ID em vez das bags do TargetBot. Item com regra e
-- pego mesmo fora da lista (os modos "especifico" e "so elementos" continuam filtrando). Sem bag ou sem espaco,
-- vai para a bag normal. Salvo por personagem em storage.lootBags.
storage.lootBags = storage.lootBags or {}
local openTries, retryAt, warnedAt = {}, {}, {}

local function rebuildRules()
    local rules = {}
    for _, rule in ipairs(storage.lootBags) do rules[tonumber(rule.item)] = tonumber(rule.bag) end
    -- bag por categoria (loot_categorias.lua): so onde nao ha regra propria do item
    if LootCat then
        for id, bag in pairs(LootCat.bagRules()) do
            if not rules[id] then rules[id] = bag end
        end
    end
    looting.bagRules = rules
end
rebuildRules()
LootOnly = { refresh = refreshOnly, rebuild = rebuildRules }   -- usado por loot_categorias.lua

local function fits(container, item)
    if container:getItemsCount() < container:getCapacity() or container:hasPages() then return true end
    if item:isStackable() then
        for _, other in ipairs(container:getItems()) do
            if other:getId() == item:getId() and other:getCount() < 100 then return true end
        end
    end
    return false
end

local function findItem(container, id)
    for _, item in ipairs(container:getItems()) do
        if item:getId() == id and item:isContainer() then return item end
    end
end

-- devolve a janela da bag especial; "opening" = pediu para abrir uma, esperar; nada = usar a bag normal
local function specialBag(bagId, item)
    local full, inside, parent = false, nil, nil
    for _, container in pairs(g_game.getContainers()) do
        if not container.lootContainer then   -- nunca o corpo que esta sendo looteado
            if container:getContainerItem():getId() == bagId then
                if fits(container, item) then
                    openTries[bagId] = nil
                    return container
                end
                full = true
                local nested = findItem(container, bagId)
                if nested then inside, parent = nested, container end
        end
        end
    end
    if not full then
        for _, container in pairs(g_game.getContainers()) do
            if not container.lootContainer then inside = inside or findItem(container, bagId) end
        end
        if not inside then
            for slot = InventorySlotFirst, InventorySlotLast do
                local worn = getInventoryItem(slot)
                if worn and worn:getId() == bagId then inside = worn break end
            end
        end
    end
    if not inside or now < (retryAt[bagId] or 0) then return nil end
    openTries[bagId] = (openTries[bagId] or 0) + 1
    if openTries[bagId] > 3 then   -- nao abriu: desiste por 30s
        openTries[bagId], retryAt[bagId] = nil, now + 30000
        return nil
    end
    if parent then g_game.open(inside, parent) else g_game.open(inside) end
    looting.wait(500)
    return nil, true
end

local lootItem = looting.lootItem
looting.lootItem = function(lootContainers, item)
    local bagId = looting.bagRules[item:getId()]
    if not bagId then return lootItem(lootContainers, item) end
    local target, opening = specialBag(bagId, item)
    if opening then return end
    if target then return lootItem({ target }, item) end
    if now >= (warnedAt[bagId] or 0) then
        warnedAt[bagId] = now + 10000
        warn("[Loot] bag " .. bagId .. " nao encontrada ou cheia; item " .. item:getId() .. " foi para a bag normal.")
    end
    return lootItem(lootContainers, item)
end

local bagWindow = setupUI([[
UIWindow
  size: 290 400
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
    text: ~~ BAGS POR ITEM ~~
    color: ]] .. accent .. [[


  Label
    id: label1
    anchors.top: header.bottom
    anchors.left: parent.left
    margin-top: 18
    text: ID do item:
    font: verdana-11px-rounded

  BotItem
    id: itemSlot
    anchors.verticalCenter: label1.verticalCenter
    anchors.right: parent.right

  TextEdit
    id: itemEdit
    anchors.verticalCenter: label1.verticalCenter
    anchors.left: parent.left
    anchors.right: itemSlot.left
    margin-left: 76
    margin-right: 6

  Label
    id: label2
    anchors.top: label1.bottom
    anchors.left: parent.left
    margin-top: 28
    text: Vai para bag:
    font: verdana-11px-rounded

  BotItem
    id: bagSlot
    anchors.verticalCenter: label2.verticalCenter
    anchors.right: parent.right

  TextEdit
    id: bagEdit
    anchors.verticalCenter: label2.verticalCenter
    anchors.left: parent.left
    anchors.right: bagSlot.left
    margin-left: 76
    margin-right: 6

  Button
    id: addButton
    anchors.top: bagSlot.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-top: 8
    width: 120
    text: Adicionar regra
    font: verdana-11px-rounded

  Label
    id: message
    anchors.top: addButton.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 4
    height: 28
    text-wrap: true
    text-align: center
    font: verdana-11px-rounded

  ScrollablePanel
    id: listScroll
    anchors.top: message.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: closeButton.top
    margin-top: 4
    margin-right: 18
    margin-bottom: 6
    vertical-scrollbar: listBar
    Panel
      id: rows
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        fit-children: true

  VerticalScrollBar
    id: listBar
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: listScroll.right
    margin-left: 2
    step: 14
    pixels-scroll: true

  Button
    id: closeButton
    text: Fechar
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    width: 80
]], g_ui.getRootWidget())
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(bagWindow, false) end
bagWindow:breakAnchors()
bagWindow:setPosition(storage.lootBagsPos or { x = 120, y = 150 })
bagWindow:hide()
bagWindow.onDragLeave = function(widget)
    storage.lootBagsPos = widget:getPosition()
    return true
end

local RULE_ROW = [[
UIWidget
  height: 36
  margin-bottom: 2
  background-color: #FFFFFF12

  UIItem
    id: icon
    virtual: true
    size: 32 32
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    margin-left: 2

  UIItem
    id: bag
    virtual: true
    size: 32 32
    anchors.left: icon.right
    anchors.verticalCenter: parent.verticalCenter
    margin-left: 4

  Label
    id: name
    anchors.left: bag.right
    anchors.right: remove.left
    anchors.verticalCenter: parent.verticalCenter
    margin-left: 6
    font: verdana-11px-rounded
    text-align: left

  Button
    id: remove
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    margin-right: 4
    size: 62 20
    text: Remover
    font: verdana-11px-rounded
]]

local ruleRows = bagWindow:recursiveGetChildById("rows")

local function note(message, color)
    bagWindow.message:setText(message)
    bagWindow.message:setColor(color or "#FFFFFF")
end

local bagButton
-- colorido quando ha alguma regra; branco sem nenhuma
local function paintButton()
    if bagButton then bagButton:setOn(#storage.lootBags > 0) end
end

local function refreshRules()
    rebuildRules()
    paintButton()
    ruleRows:destroyChildren()
    for position, rule in ipairs(storage.lootBags) do
        local row = setupUI(RULE_ROW, ruleRows)
        row.icon:setItemId(tonumber(rule.item))
        row.bag:setItemId(tonumber(rule.bag))
        row.name:setText(rule.item .. " > " .. rule.bag)
        row.remove.onClick = function()
            table.remove(storage.lootBags, position)
            refreshRules()
            note("Regra do item " .. rule.item .. " removida", "#FFD75E")
        end
    end
end

bindSlot(bagWindow.itemSlot, bagWindow.itemEdit)
bindSlot(bagWindow.bagSlot, bagWindow.bagEdit)

bagWindow.addButton.onClick = function()
    local item, bag = digits(bagWindow.itemEdit), digits(bagWindow.bagEdit)
    if not item or not bag or item < 100 or bag < 100 or item > 65535 or bag > 65535 then
        return note("Preencha o ID do item e o da bag", "#FF6B6B")
    end
    if item == bag then return note("Item e bag nao podem ser iguais", "#FF6B6B") end
    for _, id in ipairs(vBot.lootConainers or {}) do
        if id == bag then return note("Essa bag ja esta nos containers do TargetBot; use outra", "#FF6B6B") end
    end
    local replaced = false
    for _, rule in ipairs(storage.lootBags) do
        if tonumber(rule.item) == item then rule.bag, replaced = bag, true end
    end
    if not replaced then table.insert(storage.lootBags, { item = item, bag = bag }) end
    refreshRules()
    bagWindow.itemEdit:setText("")
    note(replaced and ("Regra do item " .. item .. " atualizada") or ("Item " .. item .. " vai para a bag " .. bag), "#5CFF7A")
end
bagWindow.closeButton.onClick = function() bagWindow:hide() end

bagButton = setupUI([[
BotSwitch
  height: 20
  margin-top: 2
  margin-bottom: 2
  text-align: center
  font: verdana-11px-rounded
  text: BAGS POR ITEM
  $on:
    color: ]] .. accent .. [[

  $!on:
    color: #FFFFFF
]], panel)
paintButton()
panel:moveChildToIndex(bagButton, panel:getChildIndex(elemButton) + 1)
LootOnly.last = bagButton   -- ultimo botao de loot (loot_categorias.lua coloca o seu depois dele)
bagButton:setVisible(false)   -- bag por categoria (loot_categorias.lua); regras antigas ja salvas continuam valendo
bagButton.onClick = function()
    if bagWindow:isVisible() then return bagWindow:hide() end
    refreshRules()
    note(#storage.lootBags .. " regra(s)")
    bagWindow:show()
    bagWindow:raise()
    bagWindow:focus()
end
