-- Botao BUFFS (aba Main), dados dos buffs do personagem e contadores na tela.
-- Quem usa os buffs (laco, recarga, desenho dos contadores) esta em buffs_motor.lua; a edicao esta em paineis/buffs.lua.
--
-- Dados: storage.especiaisConfig[mundo][personagem] = { macroActive, spells = { [mensagem laranja] = buff } }
-- Lista de uso: spellsCaster.spells[tipo] = buffs do tipo, na ordem de prioridade (spellsCaster.refreshSpells() a recria).
os = os or modules.os

local START_POS = { x = 50, y = 50 } -- onde o contador aparece se nunca foi arrastado
local TYPE_BUFF = "Buffs"

-- ---------------------------------------------------------------- mensagens e texto
message = modules.game_bot.message
info = function(text) return message("info", tostring(text)) end
warn = function(text) return message("warn", tostring(text)) end
warning = warn
error = function(text) return message("error", tostring(text)) end

-- "big regeneration" -> "BigRegeneration" (espacos somem, cada palavra comeca em maiuscula): texto dos contadores
function string:ucwords()
    local separators = { [" "] = true, [":"] = true, [""] = true }
    local result = ""
    for position = 1, #self do
        local char = self:sub(position, position):lower():trim()
        if separators[self:sub(position - 1, position - 1)] then char = char:upper() end
        result = result .. char
    end
    return result:trim()
end

-- ---------------------------------------------------------------- dados do personagem
local characterName, worldName = Bot.characterName, Bot.worldName

storage.especiaisConfig = storage.especiaisConfig or {}
storage.especiaisConfig[worldName] = storage.especiaisConfig[worldName] or {}
if storage.especiaisConfig[characterName] then -- formato antigo: sem o nivel do mundo
    storage.especiaisConfig[worldName][characterName] = storage.especiaisConfig[characterName]
    storage.especiaisConfig[characterName] = nil
end
storage.especiaisConfig[worldName][characterName] = storage.especiaisConfig[worldName][characterName] or {}

local config = storage.especiaisConfig[worldName][characterName]
if config.macroActive == nil then config.macroActive = true end
config.spells = config.spells or {}
if type(config.selected) ~= "table" then config.selected = {} end
config.selected.config = config.selected.config or characterName
config.selected.type = config.selected.type or TYPE_BUFF

for name, buff in pairs(config.spells) do
    if not buff.index then
        config.spells[name] = nil -- sem posicao: registro quebrado
    elseif not buff.castSpellName then
        buff.castSpellName = name
    end
    if buff.showTimer == nil then buff.showTimer = true end
end

-- Personagem novo: ja comeca com o Kekkei Genkai (todos tem), recarga/duracao 61 s, mensagem laranja "buff" e
-- "garantir pelo ML" em 25. So uma vez por personagem: se o jogador apagar, nao volta.
if not config.padraoAplicado then
    config.padraoAplicado = true
    local hasBuffs = false
    for _ in pairs(config.spells) do hasBuffs = true break end
    if not hasBuffs then
        config.spells["buff"] = {
            castSpellName = "buff", spellName = "kekkei genkai", cooldownTotal = 61, activeTotal = 61,
            key = "AUTO", enabled = true, showTimer = true, index = 1, type = TYPE_BUFF, mlCheck = true, mlMax = 25,
        }
    end
end

-- ---------------------------------------------------------------- botao BUFFS
spellsCaster = createLoaderWidget([[
Panel
  height: 17
  BotSwitch
    id: macro
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: BUFFS
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

spellsCaster.config = config -- usado pelo motor de buffs
spellsCaster.widgets = {} -- contadores na tela, por mensagem laranja
spellsCaster.visibleMacro = spellsCaster.macro

spellsCaster.visibleMacro.onClick = function(widget)
    config.macroActive = not config.macroActive
    widget:setOn(config.macroActive)
    spellsCaster.refreshSpells()
end

if not pcall(function() spellsCaster.visibleMacro:setOn(config.macroActive) end) then return reload() end

-- ---------------------------------------------------------------- contadores na tela
local function destroyWidgets()
    for key, widget in pairs(spellsCaster.widgets) do
        widget:destroy()
        spellsCaster.widgets[key] = nil
    end
end

-- contador parado: nao pega o mouse (so com Ctrl solto, ver doSetMouseMove)
spellsCaster.doRemoveMouseMove = function(key)
    local widget = spellsCaster.widgets[key]
    widget.onDragEnter = nil
    widget.onDragMove = nil
    widget:setFocusable(false)
    widget:setPhantom(true)
    widget:setDraggable(false)
    widget:setOpacity(0.7)
end

-- contador solto: pode ser arrastado; a posicao fica salva no buff
spellsCaster.doSetMouseMove = function(key)
    local widget = spellsCaster.widgets[key]
    widget:setFocusable(true)
    widget:setPhantom(false)
    widget:setDraggable(true)
    widget:setOpacity(1)

    widget.onDragEnter = function(self, mousePos)
        self:breakAnchors()
        self.movingReference = { x = mousePos.x - self:getX(), y = mousePos.y - self:getY() }
        return true
    end

    widget.onDragMove = function(self, mousePos)
        local parentRect = self:getParent():getRect()
        local x = math.min(math.max(parentRect.x, mousePos.x - self.movingReference.x),
            parentRect.x + parentRect.width - self:getWidth())
        local y = math.min(math.max(parentRect.y - self:getParent():getMarginTop(), mousePos.y - self.movingReference.y),
            parentRect.y + parentRect.height - self:getHeight())
        self:move(x, y)
        config.spells[key].pos = { x = x, y = y }
        return true
    end
end

local function setupWidget(key)
    local widget = createLoaderWidget([[
UIWidget
  background-color: black
  padding: 0 5
  text-auto-resize: true
]], g_ui.getRootWidget())
    spellsCaster.widgets[key] = widget
    spellsCaster.doRemoveMouseMove(key)
    widget.pressed = false
    widget:setPosition(config.spells[key].pos or START_POS)
end

-- ---------------------------------------------------------------- lista de uso
-- Recria os contadores e a lista de uso (spellsCaster.spells[tipo], na ordem de prioridade; a posicao vira 1..n).
-- Chamado depois de qualquer alteracao dos buffs ou do botao BUFFS.
spellsCaster.refreshSpells = function()
    destroyWidgets()
    if not config.macroActive then return end

    local groups = {}
    for name, buff in pairs(config.spells) do
        local type = buff.type or TYPE_BUFF
        groups[type] = groups[type] or {}
        table.insert(groups[type], buff)
        if buff.enabled and buff.showTimer then setupWidget(name) end
    end
    for _, buffs in pairs(groups) do
        table.sort(buffs, function(a, b) return a.index < b.index end)
        for position, buff in ipairs(buffs) do buff.index = position end
    end
    groups[TYPE_BUFF] = groups[TYPE_BUFF] or {}
    spellsCaster.spells = groups
end
spellsCaster.refreshSpells()
