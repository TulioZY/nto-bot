----------------------------------------------------[[Pz Time/Pk Time vBot Integration]]--------------------------------------------------------------------

local storage = storage

local pzTime = 15
os = os or modules.os

if type(storage.battleTracking) ~= "table" or storage.battleTracking[2] ~= player:getId() or (not os and storage.battleTracking[1] - now > pzTime * 60 * 1000) then
    storage.battleTracking = {0, player:getId(), {}}
end

onTextMessage(function(mode, text)
    text = text:lower()
    if text:find("o assassinato de") or text:find("was not justified") or text:find("o assassinato do") then
        storage.battleTracking[1] = not os and now + (pzTime * 60 * 1000) or os.time() + (pzTime * 60)
        return
    end
    if not text:find("due to your") and not text:find("you deal") then return end
    local spectators = getSpecs or getSpectators
    for _, spec in ipairs(spectators()) do
        local specName = spec:getName():lower()
        if spec:isPlayer() and text:find(specName) then
            storage.battleTracking[3][specName] = {timeBattle = not os and now + 60000 or os.time() + 60, playerId = spec:getId()}
            break
        end
    end
end)

math.mod = math.mod or function(base, modulus)
    return base % modulus
end

local function doFormatMin(v)
    v = v > 1000 and v / 1000 or v
    local mins = 00
    if v >= 60 then
        mins = string.format("%02.f", math.floor(v / 60))
    end
    local seconds = string.format("%02.f", math.abs(math.floor(math.mod(v, 60))))
    return mins .. ":" .. seconds
end

-- Cria o label no topo do vBot
local pkTimeLabel = modules.game_bot.botWindow:recursiveGetChildById("pkTimeLabel")
if not pkTimeLabel then
    pkTimeLabel = modules.game_bot.botWindow
    pkTimeLabel:setId("pkTimeLabel")
    pkTimeLabel:setText("PK Time: 00:00")
    pkTimeLabel:setFont("verdana-11px-rounded")
    pkTimeLabel:setColor("green")
    pkTimeLabel:setMarginTop(4)
    pkTimeLabel:setMarginLeft(2)
end

if g_game.getWorldName() == "Katon" then -- FIX NTO SPLIT
    function getSpecs()
        local specs = {}
        for _, tile in pairs(g_map.getTiles(posz())) do
            local creatures = tile:getCreatures()
            if (#creatures > 0) then
                for i = 1, #creatures do
                    table.insert(specs, creatures[i])
                end
            end
        end
        return specs
    end
    function getPlayerByName(name)
        name = name:lower():trim()
        for _, spec in ipairs(getSpecs()) do
            if spec:getName():lower() == name then
                return spec
            end
        end
    end
end

pkTimeMacro = macro(1000, function()
    local time = os and os.time() or now
    if isInPz() then storage.battleTracking[1] = 0 end
    for specName, value in pairs(storage.battleTracking[3]) do
        if (os and value.timeBattle >= time) or (not os and value.timeBattle >= time and value.timeBattle - 60000 <= time) then
            local playerSearch = getPlayerByName(specName, true)
            if playerSearch then
                if playerSearch:getId() == value.playerId then
                    if playerSearch:getHealthPercent() == 0 then
                        storage.battleTracking[1] = not os and time + (pzTime * 60 * 1000) or time + (pzTime * 60)
                        storage.battleTracking[3][specName] = nil
                    end
                else
                    storage.battleTracking[3][specName] = nil
                end
            end
        else
            storage.battleTracking[3][specName] = nil
        end
    end

    if pkTimeLabel then
        if storage.battleTracking[1] < time then
            pkTimeLabel:setText("PK Time: 00:00")
            pkTimeLabel:setColor("green")
        else
            pkTimeLabel:setText("PK Time: " .. doFormatMin(storage.battleTracking[1] - time))
            pkTimeLabel:setColor("red")
        end
    end
end)
