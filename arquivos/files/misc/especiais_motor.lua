-- JUTSUS ESPECIAIS: automacoes de jutsu que os paineis comuns (combo, fugas, buffs, keys) nao cobrem.
-- Botao na aba Main (botao direito abre o painel, em paineis/especiais.lua). Dados em storage.jutsusEspeciais:
--   traps (Traps/Mundos): spell, onScreen, total (recarga s), active (dura s), onlyTarget, dist (usar so com o alvo a ate X sqm),
--          speech (fala laranja do alvo que dispara o jutsu), enabled. A tecla fica no painel Manual Keys e o contador no
--          Time Spell (o painel cria/atualiza/remove os dois; as entradas criadas aqui levam especialId = id do trap).
--   retas: spell, total (recarga s), hp (usa com o alvo a X% de vida ou menos), dist (alcance em sqm), outfit (so com esta
--          outfit; 0 = qualquer), move (anda ate ficar de frente), moveWho ("players" ou "ambos"), enabled.
--   stacks: como trap (sem fala) + 2o passo em sequencia: second ("reta"|"mundo"|"item"|"itemAlvo"), secondSpell ou itemId,
--          secondCd (recarga do 2o, s), switch (a ate X sqm do alvo troca do stack para o 2o passo). A tecla (Manual Keys,
--          sem jutsu: so pausa o combo) segura a sequencia: longe = stack; perto = 2o passo.
--   outros: jutsu tipo fuga que so existe com alvo: spell, onScreen, total, active, hp (MEU hp% ate), dist (alvo a ate X sqm).
--          Independente do painel de Fugas (nao entra na fila nem trava as outras fugas).
-- Este arquivo so tem o motor; o botao liga/desliga as partes automaticas (fala do alvo, retas e outros).
Especiais = Especiais or {}

storage.jutsusEspeciais = storage.jutsusEspeciais or {}
local db = storage.jutsusEspeciais
if type(db.traps) ~= "table" then db.traps = {} end
if type(db.retas) ~= "table" then db.retas = {} end
if type(db.stacks) ~= "table" then db.stacks = {} end
if type(db.outros) ~= "table" then db.outros = {} end
if db.on == nil then db.on = false end
Especiais.db = db

function Especiais.newId()
    local top = 0
    for _, list in ipairs({ db.traps, db.retas, db.stacks, db.outros }) do
        for _, entry in ipairs(list) do top = math.max(top, tonumber(entry.id) or 0) end
    end
    return top + 1
end

-- ---------------------------------------------------------------- botao (aba Main)
especiaisIcon = createLoaderWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: JUTSUS ESPECIAIS
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])
especiaisIcon.title:setOn(db.on == true)
especiaisIcon.title.onClick = function(widget)
    db.on = not db.on
    widget:setOn(db.on)
end

-- ---------------------------------------------------------------- utilidades
local function trim(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function clean(text) return (trim(text):lower():gsub("%s+", " ")) end

local function attackedTarget()
    local ok, target = pcall(function()
        if g_game.isAttacking() then return g_game.getAttackingCreature() end
    end)
    return ok and target or nil
end

local function distance(a, b)
    return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

-- o alvo esta a ate `entry.dist` sqm? (sem alvo ou em outro andar: nao da para medir, vale)
local function withinRange(entry, target)
    local limit = tonumber(entry.dist)
    if not target or not limit then return true end
    local mine, theirs = player:getPosition(), target:getPosition()
    if not mine or not theirs or mine.z ~= theirs.z then return true end
    return distance(mine, theirs) <= limit
end

local readyAt = {}   -- "t<id>" / "r<id>": quando o jutsu pode sair de novo (relogio `now`)

local function ready(key) return (readyAt[key] or 0) <= now end

local function cast(key, spell, cooldown)
    if ManualPrioridade and ManualPrioridade.ativa() then return false end   -- uma Manual Key esta em uso: tenta no proximo ciclo
    readyAt[key] = now + math.max((tonumber(cooldown) or 0) * 1000, 1000)
    stopCombo = math.max(stopCombo or 0, now + 350)
    forceSay(spell)
    return true
end

local function find(list, id)
    for _, entry in ipairs(list) do
        if entry.id == id then return entry end
    end
    return nil
end

-- ---------------------------------------------------------------- Traps / Mundos
-- Chamada pelo ManualKeyAllowed (keys.lua) para as teclas criadas por este painel: trap desligado ou alvo alem do alcance
-- = a tecla nao faz nada.
function EspeciaisKeyAllowed(entry)
    local trap = find(db.traps, entry.especialId) or find(db.stacks, entry.especialId)
    if not trap then return true end
    if not trap.enabled then return false end
    return withinRange(trap, attackedTarget())
end

-- o alvo (player) fala um jutsu laranja especifico: solta o trap (igual ao "Madara Trap Kawa", mas configuravel)
onTalk(function(name, level, mode, text)
    if not db.on or name == player:getName() then return end
    local target = attackedTarget()
    if not target or target:getName() ~= name then return end
    local said = clean(text)
    for _, trap in ipairs(db.traps) do
        if trap.enabled and trap.speech and trap.speech ~= "" and clean(trap.speech) == said
            and ready("t" .. tostring(trap.id)) and withinRange(trap, target) then
            cast("t" .. tostring(trap.id), trap.spell, trap.total)
            return
        end
    end
end)

-- ---------------------------------------------------------------- Retas
-- Virar e andar usam as macros Face Target V1 e V2 (Asuma, servidor teste), adaptadas:
--   V1 (sempre): vira para o alvo quando ele esta perto da linha/coluna (nao se ele esta longe na diagonal).
--   V2 ("Mover-se sozinho"): quando o alvo esta no mesmo SQM ou colado na diagonal, da um passo para o alvo ficar a 1 SQM
--      de frente (um passo por vez; se o passo nao deslocar, tenta o outro lado livre).
local OFFSETS = {
    [0] = { 0, -1 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { -1, 0 },
    [4] = { 1, -1 }, [5] = { 1, 1 }, [6] = { -1, 1 }, [7] = { -1, -1 },
}
local CARDINAL, DIAGONAL = { 2, 0, 1, 3 }, { 5, 6, 4, 7 }
local STEP_RETRY_MS = 450
local pendingStep, nextStepAt = nil, 0

local function dominantDirection(dx, dy)
    if math.abs(dy) >= math.abs(dx) then return dy > 0 and 2 or 0 end
    return dx > 0 and 1 or 3
end

local function facing()
    local dir = player:getDirection()
    if dir > 3 then return dir < 6 and 1 or 3 end   -- diagonais contam como leste/oeste
    return dir
end

-- V1: vira para o alvo (so quando ele esta numa faixa de 1 SQM da linha/coluna, ate 7 SQM)
local function faceTarget(dx, dy)
    local ax, ay = math.abs(dx), math.abs(dy)
    if (ay >= 2 and ax >= 2) or ax > 7 or ay > 7 then return end
    if dx == 0 and dy == 0 then return end
    local dir = dominantDirection(dx, dy)
    if player:getDirection() ~= dir then turn(dir) end
end

local function chooseStep(mine, directions, previous)   -- primeiro lado livre da lista (depois do que falhou)
    local start = 1
    for i, dir in ipairs(directions) do
        if dir == previous then start = i + 1 break end
    end
    for i = 0, #directions - 1 do
        local dir = directions[(start - 1 + i) % #directions + 1]
        local offset = OFFSETS[dir]
        local tile = g_map.getTile({ x = mine.x + offset[1], y = mine.y + offset[2], z = mine.z })
        if tile and tile:isWalkable() and not tile:hasCreature() then return dir end
    end
    return nil
end

-- V2: so age com o alvo no mesmo SQM ou na diagonal colada. Devolve true enquanto resolve isso (a reta espera).
local function stepAround(mine, theirs, target)
    local dx, dy = theirs.x - mine.x, theirs.y - mine.y
    local stacked = dx == 0 and dy == 0
    local corner = math.abs(dx) == 1 and math.abs(dy) == 1
    if pendingStep and (mine.x ~= pendingStep.x or mine.y ~= pendingStep.y or mine.z ~= pendingStep.z
        or dx ~= pendingStep.dx or dy ~= pendingStep.dy or target ~= pendingStep.target) then
        pendingStep = nil
    end
    if not stacked and not corner then return false end
    if now < nextStepAt then return true end
    if type(player.isWalking) == "function" and player:isWalking() then return true end
    local previous = pendingStep and pendingStep.dir
    local dir
    if stacked then
        dir = chooseStep(mine, CARDINAL, previous) or chooseStep(mine, DIAGONAL, previous)
    else   -- cada uma das duas opcoes deixa o alvo num eixo, a 1 SQM
        local horizontal = dx > 0 and 1 or 3
        local vertical = dy > 0 and 2 or 0
        dir = chooseStep(mine, dy > 0 and { horizontal, vertical } or { vertical, horizontal }, previous)
    end
    if dir == nil then
        pendingStep = nil
        return false
    end
    pendingStep = { x = mine.x, y = mine.y, z = mine.z, dx = dx, dy = dy, target = target, dir = dir }
    nextStepAt = now + STEP_RETRY_MS
    pcall(g_game.walk, dir, false)
    return true
end

local function outfitAllows(entry)
    local wanted = tonumber(entry.outfit) or 0
    return wanted <= 0 or player:getOutfit().type == wanted
end

-- vira/anda e usa a reta (V1 + V2). Devolve true quando agiu (virou, andou ou usou) e as outras retas devem esperar.
local function retaAct(key, spell, total, move, target, mine, theirs)
    local dx, dy = theirs.x - mine.x, theirs.y - mine.y
    faceTarget(dx, dy)
    if move and stepAround(mine, theirs, target) then return true end   -- andando para ficar de frente
    if (dx == 0) ~= (dy == 0) then   -- na mesma linha/coluna
        if facing() == dominantDirection(dx, dy) then cast(key, spell, total) end
        return true
    end
    return false
end

macro(100, function()
    if not db.on or #db.retas == 0 then return end
    if ManualPrioridade and ManualPrioridade.ativa() then return end   -- voce esta usando uma Manual Key
    local target = attackedTarget()
    if not target then return end
    local mine, theirs = player:getPosition(), target:getPosition()
    if not mine or not theirs or mine.z ~= theirs.z then return end
    local health = target:getHealthPercent()
    for _, reta in ipairs(db.retas) do
        if reta.enabled and health <= (tonumber(reta.hp) or 100) and outfitAllows(reta) and ready("r" .. tostring(reta.id))
            and distance(mine, theirs) <= (tonumber(reta.dist) or 2) then
            local move = reta.move and (target:isPlayer() or reta.moveWho == "ambos")
            if retaAct("r" .. tostring(reta.id), reta.spell, reta.total, move, target, mine, theirs) then return end
            -- sem alinhamento: tenta a proxima reta da lista
        end
    end
end)

-- ---------------------------------------------------------------- Stacks
-- Tecla segurada (Manual Keys, entrada sem jutsu criada pelo painel): alvo longe = usa o stack; alvo perto = 2o passo
-- (reta: vira/anda e usa; mundo: fala o jutsu; item: usa o item na bolsa/equipamento). Sem alvo nao faz nada (stack e sempre em alvo). Usa a prioridade da Manual Key (nenhum outro jutsu do bot sai no meio).
local function keyHeld(stack)
    for _, entry in ipairs((storageProfiles and storageProfiles.keySpells) or {}) do
        if entry.especialId == stack.id and entry.enabled and entry.keyPress and entry.keyPress ~= "" then
            return Spells.keysDown(entry.keyPress)
        end
    end
    return false
end

local function castManual(key, spell, cooldown)
    if not ready(key) then return end
    readyAt[key] = now + math.max((tonumber(cooldown) or 0) * 1000, 800)
    ManualPrioridade.usar(spell)
end

local function findItem(id)
    for slot = 1, 10 do
        local item = player:getInventoryItem(slot)
        if item and item:getId() == id then return item end
    end
    for _, container in pairs(g_game.getContainers()) do
        for _, item in ipairs(container:getItems()) do
            if item:getId() == id then return item end
        end
    end
    return nil
end

local function useItem(key, id, cooldown, onTarget, target)
    if not ready(key) then return end
    local item = findItem(id)
    if not item then return end
    readyAt[key] = now + math.max((tonumber(cooldown) or 0) * 1000, 800)
    ManualPrioridade.ate = now + ManualPrioridade.janela
    stopCombo = math.max(stopCombo or 0, ManualPrioridade.ate)
    g_game.useWith(item, onTarget and target or player)
end

local function runStack(stack)
    local key = "s" .. tostring(stack.id)
    local target = attackedTarget()
    if not target then return end   -- stack e sempre usado em alvo
    if not withinRange(stack, target) then return end
    local mine, theirs = player:getPosition(), target:getPosition()
    if not mine or not theirs or mine.z ~= theirs.z then return end
    if not stack.second or stack.second == "none" then   -- sem Jutsu 2: so o stack
        castManual(key, stack.spell, stack.total)
        return
    end
    if distance(mine, theirs) > (tonumber(stack.switch) or 2) then   -- longe: stack
        castManual(key, stack.spell, stack.total)
        return
    end
    local second = key .. "b"   -- perto: 2o passo
    local kind = stack.second
    if kind == "mundo" then
        castManual(second, stack.secondSpell, stack.secondCd)
    elseif kind == "item" or kind == "itemAlvo" then
        useItem(second, tonumber(stack.itemId) or 0, stack.secondCd, kind == "itemAlvo", target)
    else
        if not ready(second) then return end
        ManualPrioridade.ate = now + ManualPrioridade.janela   -- mantem o combo e os outros jutsus parados enquanto vira/anda
        stopCombo = math.max(stopCombo or 0, ManualPrioridade.ate)
        local dx, dy = theirs.x - mine.x, theirs.y - mine.y
        faceTarget(dx, dy)
        if stepAround(mine, theirs, target) then return end
        if (dx == 0) ~= (dy == 0) and facing() == dominantDirection(dx, dy) then
            castManual(second, stack.secondSpell, stack.secondCd)
        end
    end
end

macro(50, function()
    if #db.stacks == 0 or not (keyIcon and keyIcon.title:isOn()) then return end
    if modules.game_console:isChatEnabled() then return end
    for _, stack in ipairs(db.stacks) do
        if stack.enabled and keyHeld(stack) then
            runStack(stack)
            return
        end
    end
end)

-- ---------------------------------------------------------------- Outros
-- Jutsu de fuga que so existe com alvo: sai quando o MEU hp% fica no limite (mais o bonus por atacante, como as fugas) e ha
-- alvo ao alcance. Nao passa pela lista/barreira do painel de Fugas: nao espera outra fuga nem trava as demais.
macro(100, function()
    if not db.on or #db.outros == 0 or isInPz() then return end
    local target = attackedTarget()
    if not target then return end
    local health = player:getHealthPercent()
    for _, entry in ipairs(db.outros) do
        local key = "o" .. tostring(entry.id)
        if entry.enabled and health <= Spells.threshold(tonumber(entry.hp) or 30) and ready(key) and withinRange(entry, target) then
            if cast(key, entry.spell, entry.total) then return end
        end
    end
end)
