-- Regeneracao e formas Bijuu: cura sozinho e mantem a forma bijuu (regeneration / yaiba).
storage.outfitBijuu = { 158, 161, 303, 269, 162, 301, 302, 268, 531 }

local REGEN_SPELL = "big regeneration"
local REGEN_COOLDOWN_MS = 250
local BIJUU_REGEN_SPELL = "bijuu regeneration"
local YAIBA_SPELL = "bijuu yaiba"
local YAIBA_PAUSE_S = 15 -- depois de falar Bijuu Yaiba, espera antes de repetir

local regenExhaust = 0
local yaibaUntil = 0

local function isBijuu()
    local outfit = player:getOutfit().type
    for _, id in ipairs(storage.outfitBijuu) do
        if id == outfit then return true end
    end
    return false
end

onTalk(function(name, level, mode, text)
    if name ~= player:getName() then return end
    if text:lower() == REGEN_SPELL then regenExhaust = now + REGEN_COOLDOWN_MS end
    if text == "Bijuu Yaiba" then yaibaUntil = os.time() + YAIBA_PAUSE_S end
end)

-- cura fora da forma bijuu (a recarga conta pela fala laranja)
macro(1, function()
    if isBijuu() or hppercent() >= 100 then return end
    if regenExhaust <= now then say(REGEN_SPELL) end
end)

-- na forma bijuu: regeneration bijuu e yaiba
macro(1, function()
    if isInPz() or not isBijuu() then return end
    if hppercent() <= 99 then say(BIJUU_REGEN_SPELL) end
    if yaibaUntil < os.time() then say(YAIBA_SPELL) end
end)
