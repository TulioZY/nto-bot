-- Motor das FUGAS (substitui a logica de fugas que morava no c_loader). Mesmos dados, mesmo comportamento.
--
-- Dados: storageProfiles.fugaSpells (lista, na ordem de prioridade). Cada fuga:
--   spellCast, orangeSpell, onScreen, selfHealth (%), cooldownActive (s), cooldownTotal (s), enabled, index
--   opcoes: enableLifes/amountLifes (vidas), enableRevive (revive), enableMultiple/amountMultiple (usos por ciclo)
--   estado (so em memoria): activeCooldown, totalCooldown (ms, relogio `now`), lifes, count, canReset, alreadyChecked
-- A lista e lida SEMPRE de storageProfiles.fugaSpells (arquivos como o Madara Forms trocam a lista inteira).
--
-- Ganchos opcionais (definidos por arquivos pessoais, ex.: Madara Forms):
--   MadaraAllows(spellCast)        : a fuga vale na forma atual?
--   MadaraEffectActive(spellCast)  : o efeito dessa fuga conta como "ativo"?
--
Fugas = Fugas or {}


local ACTIVE_STOP_MS = 350 -- quanto tempo o combo fica parado quando uma fuga sai
local OFFSET_MS = 250 -- a recarga conta 250 ms a menos (atraso da fala laranja)
local IZANAGI_POS = { x = 1214, y = 686, z = 6 }

local function list()
    return storageProfiles and storageProfiles.fugaSpells or {}
end

local function allows(fuga)
    return not MadaraAllows or MadaraAllows(fuga.spellCast)
end

local function enabledOn()
    return fugaIcon and fugaIcon.title:isOn()
end

local function ready(fuga)
    return not fuga.totalCooldown or fuga.totalCooldown <= now
end

-- ha alguma fuga com efeito ativo agora?
function Fugas.hasActive()
    for _, fuga in ipairs(list()) do
        if fuga.activeCooldown and fuga.activeCooldown >= now
            and (not MadaraEffectActive or MadaraEffectActive(fuga.spellCast)) then
            return true
        end
    end
    return false
end

-- Qual fuga sai agora? A ORDEM DA LISTA e a prioridade, independente da % de HP de cada uma: percorre de cima para baixo
-- e a primeira fuga ligada/valida/pronta e a "da vez". Ela sai quando o HP chega ao limite dela; ate la, as de baixo esperam.
function Fugas.nextInLine()
    for _, fuga in ipairs(list()) do
        if fuga.enabled and allows(fuga) and ready(fuga) then return fuga end
    end
    return nil
end

function Fugas.nextToCast(health, extra)
    local fuga = Fugas.nextInLine()
    if fuga and health <= Spells.threshold(fuga.selfHealth) + (extra or 0) then return fuga end
    return nil
end

-- nenhuma fuga pode sair agora? (todas ligadas estao em recarga/ativas, ou o botao FUGAS esta desligado)
function Fugas.noneAvailable()
    return not enabledOn() or Fugas.nextInLine() == nil
end

-- o combo deve parar? so quando uma fuga vai realmente sair agora
function Fugas.shouldStopCombo()
    if not enabledOn() then return false end
    if Fugas.hasActive() then return false end
    return Fugas.nextToCast(hppercent(), 3) ~= nil
end

-- ---------------------------------------------------------------- lancar a fuga
function Fugas.tick()
    if not enabledOn() or isInPz() then return end
    if Fugas.hasActive() then return end
    local fuga = Fugas.nextToCast(player:getHealthPercent(), 0)
    if fuga then
        stopCombo = now + ACTIVE_STOP_MS
        forceSay(fuga.spellCast)
    end
end

-- ---------------------------------------------------------------- estado das fugas
-- Fala laranja do proprio jogador: comeca o efeito/recarga. O texto e comparado minusculo, sem trim (como sempre foi).
local function onTalk(text)
    for _, fuga in ipairs(list()) do
        if text == fuga.orangeSpell then
            local activeUntil = now + (fuga.cooldownActive or 0) * 1000 - OFFSET_MS
            local totalUntil = now + (fuga.cooldownTotal or 0) * 1000 - OFFSET_MS
            if fuga.enableLifes then
                fuga.activeCooldown = activeUntil
                fuga.totalCooldown = totalUntil
                fuga.lifes = fuga.amountLifes
            end
            if fuga.enableRevive and not fuga.alreadyChecked then
                fuga.totalCooldown = totalUntil
                fuga.activeCooldown = activeUntil
                fuga.alreadyChecked = true
            end
            if fuga.enableMultiple then
                if (fuga.count or 0) > 0 then
                    fuga.count = fuga.count - 1
                    fuga.activeCooldown = activeUntil
                    if fuga.count == 0 then
                        fuga.totalCooldown = totalUntil
                        fuga.canReset = true
                        break
                    end
                end
            end
            if not (fuga.enableLifes or fuga.enableRevive or fuga.enableMultiple) then
                fuga.activeCooldown = activeUntil
                fuga.totalCooldown = totalUntil
                break
            end
        end
    end
end

-- cada "morreu e renasceu" com a fuga ativa gasta uma vida
local function onMessage(mode, text)
    if not text:lower():find("morreu e renasceu", 1, true) then return end
    for _, fuga in ipairs(list()) do
        if fuga.enableLifes and fuga.activeCooldown and fuga.activeCooldown >= now then
            fuga.lifes = math.max(0, (fuga.lifes or 0) - 1)
            if fuga.lifes == 0 then fuga.activeCooldown = nil end
        end
    end
end

-- estado entre usos: quando a fuga volta a ficar pronta, zera vidas / reabastece usos / libera o revive
local function settle(fuga)
    local active, total = fuga.activeCooldown, fuga.totalCooldown
    if active and active > now then
        if fuga.enableLifes and fuga.lifes == 0 then fuga.activeCooldown = nil end
    elseif total and total > now then
        return
    else
        if fuga.enableMultiple and fuga.canReset then
            fuga.count = fuga.amountMultiple or 3
            fuga.canReset = false
        end
        if fuga.enableLifes then fuga.lifes = 0 end
        if fuga.enableRevive then fuga.alreadyChecked = false end
    end
end

function Fugas.settleAll()
    for _, fuga in ipairs(list()) do settle(fuga) end
end

-- Izanagi: chegar na posicao fixa encerra o efeito
local function onPosition(newPos)
    if newPos.x ~= IZANAGI_POS.x or newPos.y ~= IZANAGI_POS.y or newPos.z ~= IZANAGI_POS.z then return end
    for _, fuga in ipairs(list()) do
        if fuga.enableRevive and fuga.spellCast == "izanagi" then
            fuga.activeCooldown = nil
            fuga.alreadyChecked = true
        end
    end
end

-- ---------------------------------------------------------------- ligacao com o bot
Fugas._onTalk, Fugas._onMessage, Fugas._onPosition = onTalk, onMessage, onPosition -- (para os testes)

Spells.onOwnTalk(function(text)
    onTalk(text)
end)

Spells.onMessage(function(mode, text)
    onMessage(mode, text)
end)

onPlayerPositionChange(function(newPos)
    onPosition(newPos)
end)

macro(100, function()
    Fugas.tick()
    Fugas.settleAll()
end)

-- nomes antigos, usados pelo combo, pelo Combo Lab e pelos paineis
function canCastFuga() -- true = ja ha uma fuga ativa
    return Fugas.hasActive()
end

function stopToCast() -- true = uma fuga vai sair agora: o combo espera
    return Fugas.shouldStopCombo()
end

function calculatePercentage(base) -- limite de vida da fuga com o bonus por atacante
    return Spells.threshold(base)
end
