-- Botao FUGAS (aba Main), texto de informacoes e texto de recarga de cada fuga.
-- O painel de edicao esta em paineis/fugas.lua; as regras de uso em fugas_motor.lua.
local isOn = storage['iconScripts']

fugaIcon = createLoaderWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: FUGAS
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded

  CheckBox
    id: showInfos
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: title.bottom
    margin-top: 3
    text: Show Info
]])

fugaIcon.title:setOn(isOn.fugaMacro)
fugaIcon.title.onClick = function(widget)
    isOn.fugaMacro = not isOn.fugaMacro
    widget:setOn(isOn.fugaMacro)
    Jutsus.save()
end

fugaIcon.showInfos:setChecked(isOn.showInfos)
fugaIcon.showInfos.onClick = function(widget)
    isOn.showInfos = not isOn.showInfos
    widget:setChecked(isOn.showInfos)
end

-- ---------------------------------------------------------------- texto de recarga na tela
Fugas = Fugas or {}

-- recria os textos (um por fuga); chamado depois de qualquer alteracao da lista
function Fugas.refreshCounters(list)
    Jutsus.rebuildCounters(fugaSpellsWidgets, list or storageProfiles.fugaSpells)
end
Fugas.refreshCounters()

storage.widgetPos = storage.widgetPos or {};
informationWidget = {};

local widgetNames = {
    'showText',
}

for i, widgetName in ipairs(widgetNames) do
    informationWidget[widgetName] = createLoaderWidget(widgetConfig, g_ui.getRootWidget())
end

local function attachInfoWidgetDrag(key)
    informationWidget[key].onDragEnter = function(widget, mousePos)
        if not Spells.ctrlDown() then
            return false
        end
        widget:breakAnchors()
        widget.movingReference = { x = mousePos.x - widget:getX(), y = mousePos.y - widget:getY() }
        return true
    end

    informationWidget[key].onDragMove = function(widget, mousePos, moved)
        local parentRect = widget:getParent():getRect()
        local x = math.min(math.max(parentRect.x, mousePos.x - widget.movingReference.x), parentRect.x + parentRect.width - widget:getWidth())
        local y = math.min(math.max(parentRect.y - widget:getParent():getMarginTop(), mousePos.y - widget.movingReference.y), parentRect.y + parentRect.height - widget:getHeight())
        widget:move(x, y)
        return true
    end

    informationWidget[key].onDragLeave = function(widget, pos)
        storage.widgetPos[key] = {}
        storage.widgetPos[key].x = widget:getX();
        storage.widgetPos[key].y = widget:getY();
        return true
    end
end

for key, value in pairs(informationWidget) do
    attachInfoWidgetDrag(key)
    informationWidget[key]:setPosition(
        storage.widgetPos[key] or {0, 50}
    )
end

local toShow = informationWidget['showText'];

-- situacao das fugas em palavras: segue a mesma regra do macro de fuga
local function fugaStatus()
    if not fugaIcon.title:isOn() then return "Fugas desligadas" end
    local active, nextOne, waiting = nil, nil, nil
    for _, value in ipairs(storageProfiles.fugaSpells) do
        if value.enabled and value.selfHealth and (not MadaraAllows or MadaraAllows(value.spellCast)) then
            local name = tostring(value.onScreen or value.spellCast or "?")
            if value.onScreen then name = firstLetterUpper(value.onScreen) end
            if value.activeCooldown and value.activeCooldown >= now then
                active = active or { name = name, left = value.activeCooldown - now }
            elseif not value.totalCooldown or value.totalCooldown <= now then
                -- a proxima e a primeira pronta NA ORDEM DA LISTA (a mesma que o motor usa), nao a de maior %
                if not nextOne then nextOne = { name = name, percent = Spells.threshold(value.selfHealth) } end
            elseif not waiting or value.totalCooldown - now < waiting.left then
                waiting = { name = name, left = value.totalCooldown - now }
            end
        end
    end
    if active then return "Fuga ativa: " .. active.name .. " (" .. math.ceil(active.left / 1000) .. "s)" end
    if nextOne then return "Proxima fuga: " .. nextOne.name .. " com " .. nextOne.percent .. "% de vida" end
    if waiting then return "Fugas em recarga: " .. waiting.name .. " volta em " .. math.ceil(waiting.left / 1000) .. "s" end
    return nil
end

macro(math.max(500, (storage.scrollBars1 or {}).macroDelay or 500), function()   -- so texto: 500 ms no minimo
    if isOn.showInfos then
        local text = 'Inimigos: ' .. Spells.attackerCount()
        local status = fugaStatus()
        if status then text = text .. ' | ' .. status end
        toShow:show()
        toShow:setText(text)
else
    toShow:hide();
end
end);

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
macro(100, function()
    if not (fugaSpellsWidgets and storageProfiles.fugaSpells) then return; end

    for index, spellConfig in ipairs(storageProfiles.fugaSpells) do
        local widget = fugaSpellsWidgets[spellConfig.index];
        if widget then
            local textToSet = firstLetterUpper(spellConfig.onScreen)
            local color = 'green'
            if spellConfig.activeCooldown and spellConfig.activeCooldown > now then
                textToSet = textToSet .. ': ' .. formatRemainingTime(spellConfig.activeCooldown)
                color = '#00FFFF'
            elseif spellConfig.totalCooldown and spellConfig.totalCooldown > now then
                textToSet = textToSet .. ': ' .. formatRemainingTime(spellConfig.totalCooldown)
                color = '#ff007b'
            else
                textToSet = textToSet .. ': 0s'
            end
            if spellConfig.enableMultiple and (spellConfig.count or 0) > 0 then
                textToSet = '' .. spellConfig.count .. ' | ' .. textToSet
            end
            if spellConfig.enableLifes and (spellConfig.lifes or 0) > 0 then
                textToSet = '' .. spellConfig.lifes .. ' | ' .. textToSet
            end
            widget:setText(textToSet)
            widget:setColor(color)
        end
    end
end);



----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
