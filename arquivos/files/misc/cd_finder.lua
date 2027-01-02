-- Medidor de recarga: usa o jutsu repetidamente e mede o tempo entre duas mensagens laranja (usado pelo painel de Combo).
--   CdFinder.start(cast, orange)  comeca (orange vazio = a propria fala do jutsu)
--   CdFinder.stop()               cancela
--   CdFinder.active()             esta medindo? (o combo para enquanto isso)
--   CdFinder.result               ultima recarga medida, em ms (nil se nao mediu)
--   CdFinder.heard                ultima mensagem laranja que NAO era a do jutsu medido (so informativa; nunca entra na medida)
CdFinder = CdFinder or { running = false, result = nil, heard = nil }

local cast, watched, firstSeenAt

local function norm(s)
    return ((s or ""):lower():gsub("%s+", ""))
end

function CdFinder.active()
    return CdFinder.running
end

function CdFinder.start(spell, orange)
    cast = spell:lower():trim()
    watched = (orange and orange ~= "") and orange:lower():trim() or cast
    firstSeenAt = nil
    CdFinder.result = nil
    CdFinder.heard = nil
    CdFinder.running = true
end

function CdFinder.stop()
    CdFinder.running = false
end

macro(100, function()
    if CdFinder.running then say(cast) end
end)

-- a primeira mensagem laranja marca o tempo; a segunda fecha a medida
Spells.onOwnTalk(function(text, mode)
    if not CdFinder.running or mode ~= 44 then return end
    if ComboLabRuntime and ComboLabRuntime.editing then return end
    local heard = text:trim()
    -- so conta a mensagem laranja DESTE jutsu; as de outros jutsus (combo, buffs, fugas...) sao ignoradas
    if not norm(heard):find(norm(watched), 1, true) then
        CdFinder.heard = heard
        return
    end
    if firstSeenAt then
        CdFinder.result = now - firstSeenAt
        CdFinder.running = false
    else
        firstSeenAt = now
    end
end)
