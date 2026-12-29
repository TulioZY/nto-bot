-- Motor das MANUAL KEYS (substitui a logica de teclas que morava no c_loader). Mesmos dados, mesmo comportamento.
--
-- Dados: storageProfiles.keySpells (lista): keyPress ("T", "Ctrl+Q", "Mouse7"...), spellCast (vazio = so pausa o combo),
--        enabled, onlyWithTarget (so age atacando alvo; ver ManualKeyAllowed no painel de keys).
-- Funcionamento:
--   * tecla desce  -> usa o jutsu na hora (toques rapidos nao se perdem entre um ciclo e outro)
--   * tecla segurada -> repete (macro de 50 ms)
--   * cada uso abre a janela de prioridade (ManualPrioridade): nenhum outro jutsu do bot sai por 600 ms, exceto regeneration
--   * Keys.anyHeld(): alguma tecla manual esta segurada? (o combo para enquanto isso for verdade)
-- Nao age com o chat aberto nem com o botao MANUAL KEYS desligado.
Keys = Keys or {}


local function list()
    return storageProfiles and storageProfiles.keySpells or {}
end

-- a tecla vale agora? (ligada, "so com alvo" atendido, forma do Madara)
local function usable(entry)
    return entry.enabled and (not ManualKeyAllowed or ManualKeyAllowed(entry))
        and (not MadaraAllows or MadaraAllows(entry.spellCast))
end

local function released()
    return keyIcon.title:isOn() and not modules.game_console:isChatEnabled()
end

function Keys.anyHeld()
    for _, entry in ipairs(list()) do
        if usable(entry) and Spells.keyDown(entry.keyPress) then return true end
    end
    return false
end

onKeyDown(function(keys)
    if type(keys) ~= "string" or not released() then return end
    local pressed = keys:lower()
    for _, entry in ipairs(list()) do
        if usable(entry) and tostring(entry.keyPress):lower() == pressed then
            ManualPrioridade.usar(entry.sequencia and "" or entry.spellCast)   -- sequencia (Stack dos Jutsus Especiais): so pausa o combo
        end
    end
end)

macro(50, function()
    if not released() then return end
    for _, entry in ipairs(list()) do
        if usable(entry) and Spells.keysDown(entry.keyPress) then
            ManualPrioridade.usar(entry.sequencia and "" or entry.spellCast)   -- sequencia (Stack dos Jutsus Especiais): so pausa o combo
        end
    end
end)

-- nome antigo, usado pelo combo e pelo Combo Lab
function isAnySelectedKeyPressed()
    return Keys.anyHeld()
end
