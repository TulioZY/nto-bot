-- Resumo da hunt: tempo, XP (total, por minuto e por hora), monstros mortos e waypoint atual.
-- XP lida da mensagem "You gained N experience points." Monstros = mortes vistas na tela.
-- A contagem comeca no primeiro ganho e zera no botao Zerar ou ao recarregar o bot.

local RECENT = 300000   -- janela do "ultimos 5 min"

local startAt, total, kills, elements = nil, 0, 0, 0
local recent = {}       -- { {at, xp}, ... }
local counted = {}      -- [id do monstro] = quando a morte foi contada

local function reset()
    startAt, total, kills, elements = nil, 0, 0, 0
    recent, counted = {}, {}
end

local function begin()
    if not startAt then startAt = now end
end

onTextMessage(function(mode, text)
    local number = tostring(text or ""):match("[Yy]ou gained ([%d%.,]+) experience point")
    if not number then return end
    local digits = number:gsub("[%.,]", "")
    local xp = tonumber(digits)
    if not xp then return end
    begin()
    total = total + xp
    recent[#recent + 1] = { at = now, xp = xp }
end)

local function death(creature)
    if not creature or not creature:isMonster() then return end
    local id = creature:getId()
    if counted[id] and now - counted[id] < 60000 then return end
    counted[id] = now
    begin()
    kills = kills + 1
end

onCreatureHealthPercentChange(function(creature, percent)
    if percent <= 0 then death(creature) end
end)

onCreatureDisappear(function(creature)
    local hp = creature:getHealthPercent()
    if hp and hp <= 0 then death(creature) end
end)

-- Elementos (IDs 15163 a 15182): conta cada item quando o looting manda pegar do corpo (empilhados contam o monte).
local ELEM_FIRST, ELEM_LAST = 15163, 15182
if TargetBot and TargetBot.Looting and TargetBot.Looting.lootItem and not TargetBot.Looting.elementosContados then
    local original = TargetBot.Looting.lootItem
    TargetBot.Looting.elementosContados = true
    TargetBot.Looting.lootItem = function(containers, item)
        local ok, id = pcall(function() return item:getId() end)
        if ok and id >= ELEM_FIRST and id <= ELEM_LAST and not item.elementoContado then
            item.elementoContado = true
            local okc, amount = pcall(function() return item:getCount() end)
            begin()
            elements = elements + ((okc and amount and amount > 0) and amount or 1)
        end
        return original(containers, item)
    end
end

-- 1234567 -> "1.234.567"
local function thousands(value)
    local text = tostring(math.floor(value + 0.5))
    local count
    repeat text, count = text:gsub("^(%d+)(%d%d%d)", "%1.%2") until count == 0
    return text
end

local function duration(ms)
    local seconds = math.floor(ms / 1000)
    return string.format("%02d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

local function waypoint()
    if not CaveBot or not CaveBot.isOn or not CaveBot.isOn() then return "CaveBot desligado" end
    local list = CaveBot.actionList
    local current = list and list:getFocusedChild()
    if not current then return "-" end
    local text = tostring(current.action)
    if current.action ~= "function" then text = text .. " " .. tostring(current.value):sub(1, 22) end
    return list:getChildIndex(current) .. "/" .. list:getChildCount() .. "  " .. text
end

local function values()
    local elapsed = startAt and (now - startAt) or 0
    while recent[1] and now - recent[1].at > RECENT do table.remove(recent, 1) end
    local last = 0
    for _, entry in ipairs(recent) do last = last + entry.xp end
    -- no primeiro minuto divide por 1 min, para a media nao disparar
    local minutes = math.max(elapsed, 60000) / 60000
    local lastMinutes = math.max(math.min(elapsed, RECENT), 60000) / 60000
    return {
        time = "Tempo: " .. duration(elapsed),
        xp = "XP ganha: " .. thousands(total),
        rate = "XP/min: " .. thousands(total / minutes),
        last = "XP/min (ultimos 5 min): " .. thousands(last / lastMinutes),
        hour = "XP/hora: " .. thousands(total / minutes * 60),
        kills = "Monstros: " .. kills .. "  (" .. string.format("%.1f", kills / minutes) .. "/min)",
        elem = "Elementos: " .. elements .. "  (" .. string.format("%.1f", elements / minutes * 60) .. "/hora)",
        way = "Waypoint: " .. waypoint(),
    }
end

local ROWS = { "time", "xp", "rate", "last", "hour", "kills", "elem", "way" }

local layout = [[
UIWindow
  size: 250 205
  padding: 8
  background-color: #00000099
  draggable: true
  focusable: false
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    font: verdana-11px-rounded
    text: ~~ RESUMO DA HUNT ~~
    color: ]] .. corText .. "\n"
for _, id in ipairs(ROWS) do
    layout = layout .. "\n  Label\n    id: " .. id .. "\n    anchors.top: prev.bottom\n    anchors.left: parent.left\n"
        .. "    anchors.right: parent.right\n    margin-top: 3\n    font: verdana-11px-rounded\n    color: #FFFFFF\n"
end
layout = layout .. [[

  Button
    id: resetButton
    text: Zerar
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    width: 80
    height: 18
    font: verdana-11px-rounded
]]

local window = setupUI(layout, g_ui.getRootWidget())
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, false) end
window:breakAnchors()
storage.huntPos = storage.huntPos or { x = 60, y = 140 }
window:setPosition(storage.huntPos)

local function update()
    local texts = values()
    for _, id in ipairs(ROWS) do window[id]:setText(texts[id]) end
end

window.resetButton.onClick = function()
    reset()
    update()
end

-- botao no lugar reservado pelo finndev/cavebot.lua (aba Cave, abaixo do Alarms / Edit)
local button = setupUI([[
BotSwitch
  anchors.fill: parent
  margin-top: 2
  text: RESUMO HUNT
  text-align: center
  font: verdana-11px-rounded
  image-source:
  background-color: #00000066
  $on:
    color: ]] .. corText .. [[

  $!on:
    color: #FFFFFF
]], huntSlot)

local function show(visible)
    storage.huntVisible = visible
    button:setOn(visible)
    window:setVisible(visible)
    if visible then
        window:raise()
        update()
    end
end

button.onClick = function() show(not storage.huntVisible) end
HuntResumo = { show = show }     -- a Fila diaria abre e fecha o painel nas caves de FARM
show(storage.huntVisible == true)

macro(1000, function()
    if not storage.huntVisible then return end
    update()
    storage.huntPos = { x = window:getX(), y = window:getY() }   -- lembra onde foi arrastado
end)
