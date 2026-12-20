-- Motor do COMBO nativo.
--
-- Dados: storageProfiles.comboSpells (lista, de cima para baixo = ordem de uso). Cada jutsu:
--   spellCast (fala), orangeSpell (fala laranja que confirma o uso), onScreen, cooldown (ms), distance (SQM), enabled, index
--   estado (so em memoria): cooldownSpells (ms, relogio `now`)
-- A lista e lida SEMPRE de storageProfiles.comboSpells (perfis/formas trocam a lista inteira).
--
-- Quem manda em cada ciclo (100 ms):
--   1. Combo Lab (comboLabFront, em combo_lab_ponte): se o laboratorio ou o combo aplicado cuidou do ciclo, o motor nao age.
--   2. ComboPriority.run (painel de Combo): prioridade/condicoes por perfil e por jutsu; se agiu, o laco simples nao roda.
--   3. Laco simples: cada jutsu ligado, dentro da distancia e sem recarga, e falado (em ordem).
--
-- Combo.canAct() e a unica definicao de "o combo pode agir agora"; o motor, o Combo Lab e o combo aplicado usam ela.
Combo = Combo or {}

local function list()
    return storageProfiles and storageProfiles.comboSpells or {}
end

-- botao COMBO ligado?
function Combo.enabled()
    return storage.iconScripts.comboMacro == true
end

-- Nada impede o combo agora: nenhuma fuga vai sair, nenhuma Manual Key segurada, `stopCombo` vencido, a ferramenta
-- "achar CD" parada e o jogador atacando alguem. (O botao COMBO nao conta: o Combo Lab ensaia com o botao desligado.)
function Combo.canAct()
    return not stopToCast() and not isAnySelectedKeyPressed()
        and not (stopCombo and stopCombo >= now)
        and not CdFinder.active()
        and g_game.isAttacking()
end

-- Mob sempre; player so com emblema de inimigo (0/3), ou de time (1) com ATACAR TIME ligado.
function Combo.validTarget(target)
    if not target:isPlayer() then return true end
    local emblem = target:getEmblem()
    return emblem == 0 or emblem == 3 or (storage.atacarTime and emblem == 1)
end

function Combo.tick()
    if not (Combo.enabled() and Combo.canAct()) then return end
    local target = g_game.getAttackingCreature()
    if not target or not Combo.validTarget(target) then return end
    local targetPos = target:getPosition()
    if not targetPos then return end
    local distance = getDistanceBetween(player:getPosition(), targetPos)

    if ComboPriority and ComboPriority.run and ComboPriority.run(distance, target) then return end
    for _, spell in ipairs(list()) do
        if spell.enabled and distance <= spell.distance and (not spell.cooldownSpells or spell.cooldownSpells <= now) then
            say(spell.spellCast)
        end
    end
end

function Combo.run()
    if comboLabFront() then return end
    Combo.tick()
end

-- Fala laranja do proprio jogador: comeca a recarga do jutsu. Nao conta enquanto o Combo Lab esta no comando.
local function onTalk(text)
    if storageProfiles.comboLabRotation ~= nil then return end
    local lab = ComboLabRuntime
    if lab and (lab.editing or lab.active or lab.buffWait) then return end
    for _, spell in ipairs(list()) do
        if text == spell.orangeSpell then spell.cooldownSpells = now + spell.cooldown end
    end
end
Combo._onTalk = onTalk -- (para os testes)

Spells.onOwnTalk(onTalk)
macro(100, Combo.run)
