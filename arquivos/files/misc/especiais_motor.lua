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

-- o trap tem varias falas laranja do alvo (trap.speeches); o formato antigo (trap.speech, uma so) continua valendo
local function speechMatches(trap, said)
    if type(trap.speeches) == "table" then
        for _, speech in ipairs(trap.speeches) do
            if clean(speech) == said then return true end
        end
    end
    return type(trap.speech) == "string" and trap.speech ~= "" and clean(trap.speech) == said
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

-- O alvo (player) fala um jutsu laranja especifico: o trap sai NA HORA (dentro do proprio evento da fala, sem esperar o ciclo
-- de nenhuma macro). Sai pela prioridade da Manual Key: nao passa pelo filtro do `say`, e nenhum outro jutsu do bot (combo,
-- retas, buffs...) sai por 600 ms, para nada acertar o alvo antes do trap. Se o servidor nao confirmar (a propria fala do trap
-- nao aparece em ~220 ms, ex.: exhaust de um jutsu que acabou de sair), manda de novo, ate 3 tentativas.
-- (O "Madara Trap Kawa" faz o mesmo com `say` + stopCombo de 300 ms, sem confirmar nem tentar de novo.)
local TRAP_RETRY_MS, TRAP_TRIES = 220, 3
-- A recarga (a "recarga" do formulario, ex.: 20 s) so comeca a contar quando o servidor CONFIRMA o jutsu (a propria fala dele
-- aparece). Ao enviar, a trava e curta (RETRY_LOCK_MS): se todas as tentativas falharem (exhaust, chakra), o bot tenta de novo
-- logo depois em vez de ficar parado a recarga inteira. Sem nenhuma confirmacao a trava sobe para no maximo UNCONFIRMED_LOCK_MS.
local RETRY_LOCK_MS, UNCONFIRMED_LOCK_MS = 1500, 5000
-- A confirmacao e a MENSAGEM LARANJA do proprio jogador (modo 44): so ela aparece quando o jutsu realmente saiu (a fala branca
-- aparece mesmo quando o servidor recusa por exhaust). A mensagem laranja e o proprio comando, ou a que vier depois do "|"
-- no campo do jutsu ("comando | fala laranja"), guardada em entry.orange. Quando ela e igual ao comando, so vale o modo 44.
local ORANGE_MODE = 44
local fastPending = {}   -- mensagem laranja esperada -> { key =, total =, strict = }

local function startFast(spell, orange, key, total, onConfirm)
    local confirm = clean(orange or "") ~= "" and clean(orange) or clean(spell)
    readyAt[key] = now + RETRY_LOCK_MS
    fastPending[confirm] = { key = key, total = total, strict = confirm == clean(spell), onConfirm = onConfirm }
    return confirm
end

local function unconfirmed(confirm, attempt, maxAttempts)   -- depois da ultima tentativa sem confirmacao
    if attempt >= maxAttempts then
        schedule(TRAP_RETRY_MS, function()
            local pending = fastPending[confirm]
            if pending then
                readyAt[pending.key] = now + math.min(math.max((tonumber(pending.total) or 0) * 1000, 1000), UNCONFIRMED_LOCK_MS)
                fastPending[confirm] = nil
            end
        end)
end
end

local function sendTrap(trap, attempt, confirm)
    ManualPrioridade.usar(trap.spell)
    if attempt < TRAP_TRIES then
        schedule(TRAP_RETRY_MS, function()
            if fastPending[confirm] then sendTrap(trap, attempt + 1, confirm) end
        end)
    end
    unconfirmed(confirm, attempt, TRAP_TRIES)
end

onTalk(function(name, level, mode, text)
    if name == player:getName() then
        local spoken = clean(text)
        local pending = fastPending[spoken]
        if pending and (not pending.strict or mode == ORANGE_MODE) then   -- confirmou: o jutsu saiu, agora a recarga conta
            fastPending[spoken] = nil
            if pending.onConfirm then
                pending.onConfirm()   -- jutsu multi uso: conta o uso; a recarga so comeca no ultimo uso (ou depois de 5 s parado)
            else
                readyAt[pending.key] = now + math.max((tonumber(pending.total) or 0) * 1000, 1000)
            end
        end
        return
    end
    if not db.on then return end
    local target = attackedTarget()
    if not target or target:getName() ~= name then return end
    local said = clean(text)
    for _, trap in ipairs(db.traps) do
        local key = "t" .. tostring(trap.id)
        if trap.enabled and speechMatches(trap, said) and ready(key) and withinRange(trap, target) then
            sendTrap(trap, 1, startFast(trap.spell, trap.orange, key, trap.total))
            return
        end
    end
end)

-- ---------------------------------------------------------------- Retas
local NL_DIAG = string.char(10)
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

-- numeros que identificam a outfit atual (o cliente guarda mais de um campo); o painel mostra todos ao clicar em "Atual"
-- Todos os campos numericos da outfit (menos as cores do boneco). Cada forma pode ficar num campo diferente (type, auxType, mount,
-- wings, aura, shader...): a reta vale se o ID dela bater com QUALQUER um deles, e o painel mostra todos ao clicar em "Atual".
local OUTFIT_COLORS = { head = true, body = true, legs = true, feet = true, addons = true }

function Especiais.outfitInfo()
    local ok, outfit = pcall(function() return g_game.getLocalPlayer():getOutfit() end)
    if not (ok and type(outfit) == "table") then ok, outfit = pcall(function() return player:getOutfit() end) end
    local info = {}
    if ok and type(outfit) == "table" then
        for key, value in pairs(outfit) do
            if type(value) == "number" and not OUTFIT_COLORS[key] then info[#info + 1] = { key = tostring(key), value = value } end
        end
        table.sort(info, function(a, b)
            if a.key == "type" then return b.key ~= "type" end
            if b.key == "type" then return false end
            return a.key < b.key
        end)
    end
    return info
end

local function outfitAllows(entry)
    local wanted = tonumber(entry.outfit) or 0
    if wanted <= 0 then return true end
    for _, field in ipairs(Especiais.outfitInfo()) do
        if field.value == wanted then return true end
    end
    return false
end

-- ---- a reta sai junto com o combo, no MEIO ou no FIM dele (nao no comeco), em vez de brigar com ele pelo exhaust
-- O combo manda todos os jutsus prontos a cada ciclo; uma reta solta no meio dessa fila quase sempre perde para algum deles.
-- Aqui a reta espera o combo ter lancado o jutsu da posicao escolhida (meio = metade da lista de jutsus ligados, fim = o
-- ultimo) e sai logo depois, segurando o combo por um instante para ter o exhaust livre. Sem combo ligado (ou combo de um
-- jutsu so) sai na hora; e se o combo nunca chegar nessa posicao, sai depois de COMBO_WAIT_MS para nao ficar sem usar.
local COMBO_GATE_MS, COMBO_WAIT_MS, RETA_HOLD_MS = 800, 3000, 350
local comboLast = { index = 0, at = -10000 }

local function comboEnabledSpells()
    local list, enabled = storageProfiles and storageProfiles.comboSpells or {}, {}
    for _, spell in ipairs(list) do
        if spell.enabled then enabled[#enabled + 1] = spell end
    end
    return enabled
end

Spells.onOwnTalk(function(text)   -- confirmacao laranja de um jutsu do combo: guarda em que posicao do combo estamos
    local lowered = tostring(text):lower()
    for index, spell in ipairs(comboEnabledSpells()) do
        if spell.orangeSpell and spell.orangeSpell ~= "" and lowered == tostring(spell.orangeSpell):lower() then
            comboLast.index, comboLast.at = index, now
        end
    end
end)

local armedSince, armedLast = {}, {}

local function comboGateOpen(reta, key)
    local mode = reta.sync or "meio"
    if mode == "livre" or not (Combo and Combo.enabled and Combo.enabled()) then return true end
    local count = #comboEnabledSpells()
    if count < 2 then return true end
    if now - (armedLast[key] or -10000) > 400 then armedSince[key] = now end   -- recomecou a espera
    armedLast[key] = now
    local cutoff = mode == "fim" and count or math.ceil(count / 2)
    if comboLast.index >= cutoff and now - comboLast.at <= COMBO_GATE_MS then return true end
    return now - armedSince[key] >= COMBO_WAIT_MS
end

local function sendReta(spell, attempt, confirm)
    stopCombo = math.max(stopCombo or 0, now + RETA_HOLD_MS)   -- o combo espera: exhaust livre para a reta
    ManualPrioridade.falar(spell)
    if attempt < 3 then
        schedule(220, function()
            if fastPending[confirm] then sendReta(spell, attempt + 1, confirm) end
        end)
    end
    unconfirmed(confirm, attempt, 3)
end

-- vira/anda e usa a reta (V1 + V2). Devolve true quando agiu (virou, andou ou usou) e as outras retas devem esperar.
--   "Mover-se sozinho" LIGADO: so sai com o alvo na mesma linha/coluna (anda para ficar de frente, V2).
--   "Mover-se sozinho" DESLIGADO: nao exige alinhamento exato: vira para o lado em que o alvo esta e usa a reta
--   (so nao sai com o alvo exatamente no mesmo SQM, onde nao ha lado).
local function retaAct(key, spell, total, move, target, mine, theirs, reta)
    local dx, dy = theirs.x - mine.x, theirs.y - mine.y
    faceTarget(dx, dy)
    if move and stepAround(mine, theirs, target) then return true end   -- andando para ficar de frente
    local aligned = (dx == 0) ~= (dy == 0)
    if not (aligned or (not move and not (dx == 0 and dy == 0))) then return false end
    local side = dominantDirection(dx, dy)
    if not aligned and player:getDirection() ~= side then turn(side) end   -- fora da linha: o V1 nao vira, entao vira aqui
    if facing() == side and (not reta or comboGateOpen(reta, key)) then
        local confirm = startFast(spell, reta and reta.orange, key, total)
        armedLast[key] = nil
        sendReta(spell, 1, confirm)
    end
    return true
end

-- Diagnostico para o botao "Por que nao sai?" do painel: confere, uma a uma, as condicoes que o macro das retas confere.
function Especiais.explainReta(reta)
    local lines = {}
    local function check(ok, good, bad)
        if not ok then lines[#lines + 1] = "FALHA: " .. bad end   -- so as falhas (cabem no quadro de ajuda)
        return ok
    end
    check(db.on == true, "botao JUTSUS ESPECIAIS ligado", "botao JUTSUS ESPECIAIS DESLIGADO (ligue na aba Main)")
    check(reta.enabled ~= false, "reta ligada (ON)", "reta esta OFF na lista")
    check(not (ManualPrioridade and ManualPrioridade.ativa()), "nenhuma Manual Key em uso", "Manual Key em uso agora (a reta espera)")
    local target = attackedTarget()
    if not check(target ~= nil, "alvo atacado", "sem alvo atacado (ataque o alvo antes de clicar)") then return table.concat(lines, NL_DIAG) end
    local mine, theirs = player:getPosition(), target:getPosition()
    if not check(mine and theirs and mine.z == theirs.z, "mesmo andar", "alvo em outro andar") then return table.concat(lines, NL_DIAG) end
    local health = target:getHealthPercent()
    check(health <= (tonumber(reta.hp) or 100), "HP do alvo " .. health .. "% (limite " .. tostring(reta.hp) .. "%)",
        "HP do alvo " .. health .. "% esta ACIMA do limite " .. tostring(reta.hp) .. "%")
    local outfit = player:getOutfit().type
    check(outfitAllows(reta), "outfit " .. outfit .. " vale", "outfit atual " .. outfit .. ", a reta exige " .. tostring(reta.outfit))
    local wait = math.ceil(((readyAt["r" .. tostring(reta.id)] or 0) - now) / 1000)
    check(wait <= 0, "fora de recarga", "em recarga ainda " .. wait .. " s")
    local far = distance(mine, theirs)
    check(far <= (tonumber(reta.dist) or 2), "alvo a " .. far .. " sqm (alcance " .. tostring(reta.dist) .. ")",
        "alvo a " .. far .. " sqm, alem do alcance " .. tostring(reta.dist))
    local dx, dy = theirs.x - mine.x, theirs.y - mine.y
    local mode = reta.sync or "meio"
    if mode ~= "livre" and Combo and Combo.enabled and Combo.enabled() and #comboEnabledSpells() >= 2 then
        local count = #comboEnabledSpells()
        local cutoff = mode == "fim" and count or math.ceil(count / 2)
        lines[#lines + 1] = "AVISO: a reta espera o combo chegar no " .. (mode == "fim" and "FIM" or "MEIO") .. " (jutsu " .. cutoff
            .. " de " .. count .. " do combo); se ele nao chegar em " .. math.floor(COMBO_WAIT_MS / 1000) .. " s, ela sai mesmo assim"
    end
    local aligned = (dx == 0) ~= (dy == 0)
    local loose = not reta.move   -- sem "Mover-se sozinho" a reta nao exige alinhamento exato
    local stacked = dx == 0 and dy == 0
    check(aligned or (loose and not stacked), "alvo na posicao certa (dx=" .. dx .. ", dy=" .. dy .. ")",
        stacked and "alvo no MESMO SQM que voce (ligue Mover-se sozinho para dar um passo)"
        or ("alvo FORA da linha/coluna (dx=" .. dx .. ", dy=" .. dy .. "): com Mover-se sozinho ligado a reta so sai alinhada"))
    if aligned or (loose and not stacked) then
        check(facing() == dominantDirection(dx, dy), "virado para o alvo", "voce esta virado para " .. facing() .. " e o alvo esta para " .. dominantDirection(dx, dy))
    end
    if #lines == 0 then return "Tudo certo: todas as condicoes estao OK, a reta deveria sair agora. Se nao sair, o servidor recusou (exhaust ou nome do jutsu errado: use Testar)." end
    return table.concat(lines, NL_DIAG)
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
            if retaAct("r" .. tostring(reta.id), reta.spell, reta.total, move, target, mine, theirs, reta) then return end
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
            if not entry.sequencia then   -- entrada criada antes (jutsu vazio): passa a mostrar o jutsu e vira "sequencia"
                entry.sequencia, entry.spellCast = true, stack.spell
                pcall(Jutsus.save)
            end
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

-- Item no ALVO: igual a macro [.] do Nuibari (macros.lua): modo de perseguicao ligado e usewith pelo ID do item no alvo.
-- A recarga do item vem da mensagem do servidor "Aguarde N segundos para usar ... novamente" (como o contador "Nuibari: OK!");
-- sem mensagem vale o "Recarga" do Jutsu 2. Item em MIM continua achando o item na mochila e usando nele.
--
-- Com a MENSAGEM DE CONFIRMACAO preenchida (um trecho do texto que o jogo mostra quando o item e usado de verdade), o bot fica
-- TENTANDO usar o item (a cada ITEM_RETRY_MS, enquanto a tecla esta segurada) e so comeca a contar a recarga quando esse trecho
-- aparece em qualquer chat/mensagem do jogo. Se aparecer "Aguarde N segundos...", o item esta em recarga: para de tentar e
-- espera esse tempo. Sem trecho preenchido, uma tentativa por "Recarga" (o contador comeca ao tentar).
local ITEM_RETRY_MS = 150
local itemTries = {}   -- key -> { at =, confirm =, cooldown = } (ultima tentativa, para ligar as mensagens a ela)
local lastItemKey = nil

local function sendItem(id, onTarget, target)
    ManualPrioridade.ate = now + ManualPrioridade.janela
    stopCombo = math.max(stopCombo or 0, ManualPrioridade.ate)
    if onTarget then
        local okMode, mode = pcall(function() return g_game.getChaseMode() end)
        if not (okMode and mode == 1) then pcall(function() g_game.setChaseMode(1) end) end   -- so liga se ainda nao esta ligado
        usewith(id, target)
    else
        local item = findItem(id)
        if item then g_game.useWith(item, player) else usewith(id, player) end
    end
end

local function itemStep(stack, key, onTarget, target)
    if not ready(key) then return end
    local id = tonumber(stack.itemId) or 0
    local cooldown = tonumber(stack.secondCd) or 0
    local confirm = clean(stack.confirmText or "")
    if confirm == "" then   -- sem trecho de confirmacao: uma tentativa por recarga
        readyAt[key] = now + math.max(cooldown * 1000, 800)
        itemTries[key] = { at = now, confirm = "", cooldown = cooldown }
        lastItemKey = key
        sendItem(id, onTarget, target)
        return
    end
    local tried = itemTries[key]
    if tried and now - tried.at < ITEM_RETRY_MS then return end
    itemTries[key] = { at = now, confirm = confirm, cooldown = cooldown }
    lastItemKey = key
    sendItem(id, onTarget, target)
end

local function itemMessage(text)   -- qualquer mensagem/chat do jogo: confirmacao do item ou aviso de recarga
    if type(text) ~= "string" or not lastItemKey then return end
    local lowered = text:lower()
    local seconds = lowered:match("aguarde (%d+) segundos? para usar .- novamente")
    if seconds then
        readyAt[lastItemKey] = now + tonumber(seconds) * 1000
        return
    end
    for key, tried in pairs(itemTries) do
        if tried.confirm ~= "" and now - tried.at <= 3000 and lowered:find(tried.confirm, 1, true) then
            readyAt[key] = now + math.max(tried.cooldown * 1000, 800)   -- usou de verdade: agora a recarga conta
            itemTries[key] = nil
        end
    end
end

onTextMessage(function(mode, text) itemMessage(text) end)
onTalk(function(name, level, mode, text) itemMessage(text) end)

-- contador na tela do item (um por Stack com item), no estilo do "Nuibari: OK!": verde = pronto, vermelho = segundos que faltam.
-- Segure Ctrl e arraste para mover.
local ITEM_WIDGET = "UIWidget\n  background-color: black\n  opacity: 0.8\n  padding: 0 5\n  focusable: true\n  phantom: false\n  draggable: true\n"
local itemWidgets = {}

local function itemWidgetFor(stack)
    local widget = itemWidgets[stack.id]
    if widget then return widget end
    widget = setupUI(ITEM_WIDGET, g_ui.getRootWidget())
    local name = "especialItem" .. tostring(stack.id)
    storage.widgetPos = storage.widgetPos or {}
    storage.widgetPos[name] = storage.widgetPos[name] or {}
    local saved = storage.widgetPos[name]
    if not (saved.x and saved.y) then   -- primeira vez: nasce no centro da tela (facil de achar)
        local okRoot, cx, cy = pcall(function()
            local root = g_ui.getRootWidget()
            return math.floor(root:getWidth() / 2 - 60), math.floor(root:getHeight() / 2 + 30)
        end)
    saved.x, saved.y = okRoot and cx or 400, okRoot and cy or 330
    end
    widget:setPosition({ x = saved.x, y = saved.y })
    widget.onDragEnter = function(self, mousePos)
        if not Spells.ctrlDown() then return false end
        self:breakAnchors()
        self.movingReference = { x = mousePos.x - self:getX(), y = mousePos.y - self:getY() }
        return true
    end
    widget.onDragMove = function(self, mousePos)
        local parentRect = self:getParent():getRect()
        local x = math.min(math.max(parentRect.x, mousePos.x - self.movingReference.x), parentRect.x + parentRect.width - self:getWidth())
        local y = math.min(math.max(parentRect.y - self:getParent():getMarginTop(), mousePos.y - self.movingReference.y), parentRect.y + parentRect.height - self:getHeight())
        self:move(x, y)
        storage.widgetPos[name] = { x = x, y = y }
        return true
    end
    itemWidgets[stack.id] = widget
    return widget
end

macro(200, function()
    for _, stack in ipairs(db.stacks) do
        local wantsItem = stack.enabled and stack.showItem ~= false and (stack.second == "item" or stack.second == "itemAlvo")
        local widget = itemWidgets[stack.id]
        if wantsItem then
            widget = widget or itemWidgetFor(stack)
            local label = (stack.onScreen or stack.spell or "Item") .. " item"
            local left = ((readyAt["s" .. tostring(stack.id) .. "b"] or 0) - now) / 1000
            if left > 0 then
                widget:setColor("red")
                widget:setText(label .. ": " .. math.ceil(left) .. "s ")
            else
                widget:setColor("green")
                widget:setText(label .. ": OK! ")
            end
            widget:show()
        elseif widget then
            widget:hide()
        end
    end
end)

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
        itemStep(stack, second, kind == "itemAlvo", target)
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
--
-- MULTI USO (entry.multi, entry.uses): a "recarga" base (entry.total) so comeca a contar depois do jutsu ser usado `uses` vezes.
-- Se o jutsu fica mais de MULTI_WINDOW_MS parado sem completar os usos, a recarga ja comeca a contar (o jogo funciona assim):
-- ela passa a valer a partir do fim dessa janela de 5 s. Cada uso conta quando a mensagem laranja do jutsu aparece.
local MULTI_WINDOW_MS, MULTI_GAP_MS = 5000, 700
local multiState = {}   -- key -> { count =, last =, cooldownUntil = }   (cooldownUntil = fim da recarga base; 0 = sem recarga)

local function multiExpire(entry, key)
    local state = multiState[key]
    if state and state.count > 0 and now - state.last > MULTI_WINDOW_MS then
        state.cooldownUntil = state.last + MULTI_WINDOW_MS + math.max((tonumber(entry.total) or 0) * 1000, 1000)
        readyAt[key] = math.max(readyAt[key] or 0, state.cooldownUntil)
        state.count = 0
    end
end

local function multiConfirmed(entry, key)
    local state = multiState[key]
    if not state then
        state = { count = 0, last = 0, cooldownUntil = 0 }
        multiState[key] = state
    end
    state.count = state.count + 1
    state.last = now
    if state.count >= math.max(2, tonumber(entry.uses) or 2) then   -- ultimo uso: a recarga comeca agora
        state.cooldownUntil = now + math.max((tonumber(entry.total) or 0) * 1000, 1000)
        readyAt[key] = state.cooldownUntil
        state.count = 0
    else
        readyAt[key] = now + MULTI_GAP_MS   -- ainda ha usos: o proximo pode sair logo
    end
end

macro(100, function()
    if not db.on or #db.outros == 0 or isInPz() then return end
    local target = attackedTarget()
    if not target then return end
    local health = player:getHealthPercent()
    for _, entry in ipairs(db.outros) do
        local key = "o" .. tostring(entry.id)
        if entry.multi then multiExpire(entry, key) end
        if entry.enabled and health <= Spells.threshold(tonumber(entry.hp) or 30) and ready(key) and withinRange(entry, target) then
            if entry.multi then
                local confirm = startFast(entry.spell, entry.orange, key, entry.total, function() multiConfirmed(entry, key) end)
                sendTrap(entry, 1, confirm)
                return
            elseif cast(key, entry.spell, entry.total) then
                return
            end
        end
    end
end)

-- Contador do Time Spell dos jutsus multi uso: NAO mostra a recarga diminuindo enquanto ainda ha usos pela frente; so conta a
-- recarga base depois do ultimo uso (ou de 5 s parado). O numero entre colchetes ao lado do nome sao as CARGAS que restam
-- (ex.: "Susano [2]": mais 2 usos antes da recarga). Em recarga mostra [0]; quando a recarga acaba, volta a todas as cargas.
macro(100, function()
    local all = TimeSpellConfig and TimeSpellConfig.spells
    if not all then return end
    for _, entry in ipairs(db.outros) do
        if entry.multi then
            local counter = all[entry.spell]
            if counter and counter.especialId == entry.id then
                local key = "o" .. tostring(entry.id)
                multiExpire(entry, key)
                local state = multiState[key] or { count = 0, last = 0, cooldownUntil = 0 }
                local uses = math.max(2, tonumber(entry.uses) or 2)
                local charges, cooldown
                if state.count > 0 then
                    charges, cooldown = uses - state.count, 0       -- usando: sem contagem de recarga
                elseif (state.cooldownUntil or 0) > now then
                    charges, cooldown = 0, state.cooldownUntil      -- recarga base correndo
                else
                    charges, cooldown = uses, 0                     -- tudo pronto
                end
                counter.totalCd = cooldown
                counter.activeCd = 0   -- o contador mostra so cargas/recarga (sem o tempo ativo por cima)
                counter.onScreen = (entry.onScreen or entry.spell) .. " [" .. charges .. "]"
            end
        end
    end
end)
