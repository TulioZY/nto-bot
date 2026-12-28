addTab(" HP ") -- nome da tab
setDefaultTab(" HP ")

local scriptsPanelName = "extras"
local ui = setupUI([[
Panel
  height: 35

  Button
    id: editScript
    text-align: center
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    height: 27
    font: verdana-11px-rounded
    text: ~~ POTIONS ~~
    color: ]] .. corText .. [[
]])

ui:setId(scriptsPanelName)

-- o rotulo POTIONS acompanha a cor do bot (mesmo se o design trocar a cor depois)
macro(200, function()
    pcall(function() ui.editScript:setColor(corText) end)
end)

if not storage[scriptsPanelName] then
    storage[scriptsPanelName] = {}
end



------------------------ PANEL SLIDE -----------------------

UI.Label()
UI.Label()
UI.Label()

if type(storage.hpitem1) ~= "table" then
    storage.hpitem1 = {on=false, title="HP%", item=266, min=51, max=90}
end
if type(storage.hpitem2) ~= "table" then
    storage.hpitem2 = {on=false, title="HP%", item=3160, min=0, max=50}
end
if type(storage.manaitem1) ~= "table" then
    storage.manaitem1 = {on=false, title="MP%", item=268, min=51, max=90}
end
if type(storage.manaitem2) ~= "table" then
    storage.manaitem2 = {on=false, title="MP%", item=3157, min=0, max=50}
end

-- Prioridade das pots (as de HP e as de chakra dividem o mesmo exhaust):
--   * normal: HP primeiro. Uma pot de chakra so sai quando nenhuma pot de HP quer sair naquele instante, mesmo que a %
--     de uso da pot de chakra esteja acima da de HP.
--   * foco no chakra: se o chakra cai ate 20 %, as pots de chakra passam na frente das de HP ate o chakra voltar a 35 %.
local MANA_FOCUS_ON, MANA_FOCUS_OFF = 20, 35
local infos = {storage.hpitem1, storage.hpitem2, storage.manaitem1, storage.manaitem2}
local enabled = {}          -- pot ligada (a mesma chave do macro de cada pot)
local manaFocus = false

local function percentOf(i)
    if i <= 2 then return player:getHealthPercent() end
    local maximum = player:getMaxMana()
    if not maximum or maximum <= 0 then return 100 end
    return math.min(100, math.floor(100 * (player:getMana() / maximum)))
end

-- esta pot quer sair agora? (ligada e com a % dentro da faixa dela)
local function wants(i)
    local info = infos[i]
    if not (enabled[i] and info) then return false end
    local value = percentOf(i)
    return info.max >= value and value >= info.min
end

local function updateFocus()
    local mana = percentOf(3)
    if manaFocus then
        if mana >= MANA_FOCUS_OFF then manaFocus = false end
    elseif mana <= MANA_FOCUS_ON then
        manaFocus = true
    end
end

for i = 1, 4 do
    local healingInfo = infos[i]
    local healingmacro = macro(20, function()
        updateFocus()
        if SkillPot and SkillPot.blocking() then return end   -- Skill Pot da vez (macros.lua): so ela usa o exhaust
        if not wants(i) then return end
        if i <= 2 then
            if manaFocus and (wants(3) or wants(4)) then return end      -- foco no chakra: espera a pot de chakra
        else
            if not manaFocus and (wants(1) or wants(2)) then return end  -- normal: HP primeiro
        end
        if TargetBot then
            TargetBot.useItem(healingInfo.item, healingInfo.subType, player) -- sync spell with targetbot if available
        else
            local thing = g_things.getThingType(healingInfo.item)
            local subType = g_game.getClientVersion() >= 860 and 0 or 1
            if thing and thing:isFluidContainer() then
                subType = healingInfo.subType
            end
            g_game.useInventoryItemWith(healingInfo.item, player, subType)
        end
    end)
    healingmacro.setOn(healingInfo.on)
    enabled[i] = healingInfo.on and true or false

    UI.DualScrollItemPanel(healingInfo, function(widget, newParams)
        healingInfo = newParams
        infos[i] = newParams
        enabled[i] = (healingInfo.on and healingInfo.item > 100) and true or false
        healingmacro.setOn(healingInfo.on and healingInfo.item > 100)
    end)
end
