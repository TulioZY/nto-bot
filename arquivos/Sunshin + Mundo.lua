setDefaultTab("User")

UI.Label('~~ Sunshin + Mundo ~~'):setColor(corText)
local liga = macro(1000, "Sunshin+Mundo", function() end)
-- ligado por padrao, como antes de ter o botao; depois vale o que o jogador deixar
if storage._macros["Sunshin+Mundo"] == nil then liga.setOn() end

addTextEdit("Spell + Key", storage.itemSpellConfig or "kokuangyo no jutsu, G", function(widget, text)
    storage.itemSpellConfig = text
end)

local isKeyPressed = modules.corelib.g_keyboard.isKeyPressed
local itemId = 7382 -- << Substitua com o ID real do item que você quer usar (ex: uma runa, etc.)

macro(100, function()
    if liga.isOff() then return end
    local config = storage.itemSpellConfig:split(',')
    local spell = config[1] and config[1]:trim()
    local key = config[2] and config[2]:trim()

    if not isKeyPressed(key) then return end

    local target = g_game.getAttackingCreature()
    if not target then return end

    local item = findItem(itemId)
    if not item then
        warn("Item com ID " .. itemId .. " não encontrado.")
        return
    end

    g_game.useWith(item, target)

    schedule(200, function()
        say(spell)
    end)
end)
