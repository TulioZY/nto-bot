-- Medidor de recarga: usa o jutsu repetidamente e mede o tempo entre duas mensagens laranja (usado pelo painel de Combo).
--   CdFinder.start(cast, orange)  comeca (orange vazio = a propria fala do jutsu)
--   CdFinder.stop()               cancela
--   CdFinder.active()             esta medindo? (o combo para enquanto isso)
--   CdFinder.result               ultima recarga medida, em ms (nil se nao mediu)
--   CdFinder.heard                a mensagem laranja que apareceu (detectada sozinha: qualquer fala laranja propria, menos a do Big Speed Up)
CdFinder = CdFinder or { running = false, result = nil, heard = nil }

local cast, watched, firstSeenAt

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
    if heard:gsub(" ", ""):find("bigspeed", 1, true) then return end -- a mensagem do Big Speed Up nao e do jutsu
    CdFinder.heard = heard -- o jutsu esta sendo falado sozinho: qualquer outra mensagem laranja e a dele
    if firstSeenAt then
        CdFinder.result = now - firstSeenAt
        CdFinder.running = false
    else
        firstSeenAt = now
    end
end)
