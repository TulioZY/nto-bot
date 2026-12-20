---------------------------- CONTROLE DE BUFFS PARA AUTO SAGAS ----------------------------
local togglePhrase = "toggle buffs"

onTalk(function(name, level, mode, text)
    if (name ~= g_game.getCharacterName()) then return; end

    if (text:lower() == togglePhrase:lower()) then
        local worldName = g_game.getWorldName()
        local characterName = g_game.getCharacterName()

        if storage and storage.especiaisConfig and
            storage.especiaisConfig[worldName] and
            storage.especiaisConfig[worldName][characterName] then

            storage.especiaisConfig[worldName][characterName].macroActive =
                not storage.especiaisConfig[worldName][characterName].macroActive

            if spellsCaster and spellsCaster.visibleMacro then
                spellsCaster.visibleMacro:setOn(storage.especiaisConfig[worldName][characterName].macroActive)
            end

            if spellsCaster and spellsCaster.refreshSpells then
                spellsCaster.refreshSpells()
            end
        end
    end
end)



----------------- PUXAR CORPO DO CHÃO PARA O AUTO SAGAS ---------------------


function pickUpItem(itemId)
    -- Pegamos os itens ao redor do jogador (dentro do alcance de 1 sqm)
    for _, tile in ipairs(g_map.getTiles(posz())) do
        if tile:hasCreature() then goto continue end -- Ignora tiles com criaturas
        for _, item in ipairs(tile:getItems()) do
            if item:getId() == itemId then
                local backpack = g_game.getLocalPlayer():getInventoryItem(SlotBack)
                if backpack then
                    g_game.move(item, backpack:getPosition(), 1)
                    return true
                end
            end
        end
        ::continue::
    end
    return false
end

---------------------------- AUTOMACOES CHAMADAS PELA ROTA DE SAGAS ----------------------------
-- Usadas por acoes "function" do perfil Sagas_Automaticas:
--   return SagaShizune.run(retries, "nome do dialogo")
--   SagaBoss.arm("Kimimaru")  ...  return SagaBoss.run(retries, "Kimimaru")
--   return SagaCerebro.run(retries)
-- Em qualquer falha o CaveBot e desligado, toca alarme e a rota fica no mesmo ponto.

local STALE_MS = 3000     -- sem chamadas: CaveBot pausado ou ocupado

local function sagaFail(tag, reason)
    warn('[' .. tag .. '] ' .. reason .. ' CaveBot desligado; a rota ficou neste ponto.')
    pcall(playSound, '/sounds/alarm.ogg')
    CaveBot.setOff()
    return 'retry'
end

local function distance(a, b)
    return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

------------------------------------------ SHIZUNE ------------------------------------------
-- hi -> saudacao -> aperta o botao da janela UMA vez -> fecha.
-- O bot nao le a janela: aperta o botao que estiver nela e nao sabe o resultado.
do
    SagaShizune = { greetedAt = 0, byeAt = 0, state = nil }
    local S = SagaShizune
    local RANGE, FIND_MS, GREET_MS, TRIES = 3, 10000, 5000, 3
    local READY_MS, RESULT_MS, CLOSE_MS = 2500, 3000, 1500

    onTalk(function(name, level, mode, text)
        if mode ~= 51 or not tostring(name):lower():find('shizune', 1, true) then return end
        local said = tostring(text):lower()
        if said:find('querendo alguma', 1, true) then S.greetedAt = now end
        if said:find('good bye', 1, true) then S.byeAt = now end
    end)

    local function findShizune()
        local origin = player:getPosition()
        for _, creature in ipairs(getSpectators()) do
            local position = creature:getPosition()
            if creature:isNpc() and creature:getName():lower():find('shizune', 1, true) and position
                and position.z == origin.z and distance(origin, position) <= RANGE then
                return creature
            end
        end
        return nil
    end

    local function shizuneModule()
        local ok, m = pcall(function() return modules.game_npc end)
        if ok and m and type(m.shizuneDoAction) == 'function' and type(m.shizuneClose) == 'function' then return m end
        return nil
    end

    local function fail(reason)
        S.state = nil
        return sagaFail('Saga Shizune', reason)
    end

    local function go(state, phase)
        state.phase, state.since = phase, now
    end

    function S.run(retries, label)
        label = label or 'dialogo'
        local state = S.state
        if state and state.label == label and state.pressed and now - state.last > STALE_MS then
            -- Pausado depois de apertar: nunca apertar de novo no mesmo dialogo.
            S.state = nil
            return true
        end
        if not state or retries == 0 or state.label ~= label or now - state.last > STALE_MS then
            state = { label = label, tries = 0, pressed = false, last = now }
            go(state, 'find')
            S.state = state
        end
        state.last = now
        CaveBot.delay(200)

        local m = shizuneModule()
        if state.phase == 'find' then
            if not m then return fail('Funcoes da Shizune nao acessiveis.') end
            local npc = findShizune()
            if npc then
                state.tries = state.tries + 1
                NPC.say('hi ' .. npc:getName())
                go(state, 'greet')
            elseif now - state.since > FIND_MS then
                return fail('Shizune nao encontrada a ate ' .. RANGE .. ' sqm.')
            end
        elseif state.phase == 'greet' then
            if S.greetedAt >= state.since then
                go(state, 'ready')
            elseif now - state.since > GREET_MS then
                if state.tries >= TRIES then return fail('A Shizune nao respondeu ao hi.') end
                NPC.say('bye')
                go(state, 'find')
            end
        elseif state.phase == 'ready' then
            if S.byeAt > state.since or not findShizune() then
                if state.tries >= TRIES then return fail('A janela da Shizune fechou antes da acao.') end
                go(state, 'find')
            elseif now - state.since >= READY_MS then
                state.pressed = true           -- marcado antes: no maximo um aperto
                local ok, err = pcall(m.shizuneDoAction)
                if not ok then return fail('Erro ao apertar o botao: ' .. tostring(err) .. '.') end
                info('[Saga Shizune] botao apertado: ' .. label)
                go(state, 'result')
            end
        elseif state.phase == 'result' then
            if now - state.since >= RESULT_MS then
                pcall(m.shizuneClose)
                go(state, 'close')
            end
        elseif state.phase == 'close' then
            if now - state.since >= CLOSE_MS then
                S.state = nil
                return true
            end
        end
        return 'retry'
    end
end

------------------------------------ CHEFE + PORTAL -------------------------------------
-- Kimimaru e Pain Nagato: ao morrer o chefe, entra no portal que surge no sqm da morte.
-- A entrada NAO depende de onde o CaveBot esta na rota: na morte o CaveBot e segurado,
-- a caminhada em curso e cancelada e um macro proprio leva o personagem ao portal.
-- Diario em storage\saga_log.txt.
do
    SagaBoss = { fight = nil, done = nil, lines = {} }
    local B = SagaBoss
    local PORTAL_ID = 5022
    local PORTAL_DELAY = 350        -- o portal aparece logo depois da morte
    local NEVER_MS = 6000           -- portal nunca visto
    local LOST_MS = 1500            -- portal visto e sumiu
    local ENTER_LIMIT = 20000
    local KILL_LIMIT = 5 * 60000
    local STEP_MS = 400
    local MAX_MISSES = 3
    local DONE_MS = 10 * 60000      -- por quanto tempo uma vitoria continua valendo

    local function note(text)
        info('[Saga Boss] ' .. text)
    end

    local function at(position)
        return position.x .. ',' .. position.y .. ',' .. position.z
    end

    -- Em que acao da rota o CaveBot esta (so para o diario).
    local function routeAt()
        local ok, text = pcall(function()
            local list = CaveBot.actionList
            local child = list:getFocusedChild()
            return 'acao ' .. list:getChildIndex(child) .. ' "' .. tostring(child:getText()):sub(1, 40) .. '"'
        end)
        return ok and text or 'acao ?'
    end

    -- Ja venci este chefe e estou do outro lado do portal?
    local function alreadyThrough(name)
        local done = B.done
        if not done or done.name ~= name or now - done.at > DONE_MS then return false end
        local position = player:getPosition()
        return position.z ~= done.from.z or distance(position, done.from) > 30
    end

    function B.arm(name)
        if alreadyThrough(name) then
            note('arm ignorado: ja passei por ' .. name .. ' | ' .. routeAt())
            return
        end
        B.fight = { name = name, armedAt = now, misses = 0, armPos = player:getPosition() }
        B.done = nil
        note('esperando a morte de ' .. name .. ' | ' .. routeAt())
    end

    local function targetBotOn()
        return TargetBot and TargetBot.isOn and TargetBot.isOn() == true
    end

    -- Impede o CaveBot de continuar andando enquanto o portal e usado.
    local function holdCaveBot()
        CaveBot.delay(600)
        if CaveBot.resetWalking then CaveBot.resetWalking() end
    end

    local function bossDied(creature)
        local fight = B.fight
        if not fight or fight.dead or creature:getName() ~= fight.name then return end
        local position = creature:getPosition()
        if not position then return end
        holdCaveBot()
        fight.restoreTargetBot = targetBotOn()
        if TargetBot then TargetBot.setOff() end   -- nao perseguir os outros
        g_game.cancelAttackAndFollow()
        g_game.stop()                              -- larga a caminhada em curso
        fight.dead = { pos = { x = position.x, y = position.y, z = position.z }, at = now }
        note(fight.name .. ' morreu em ' .. at(fight.dead.pos) .. ' | eu em ' .. at(player:getPosition()))
    end

    onCreatureHealthPercentChange(function(creature, percent)
        if percent <= 0 then bossDied(creature) end
    end)

    -- Reserva: o aviso de vida 0 as vezes nao chega; o sumico do corpo tambem vale.
    onCreatureDisappear(function(creature)
        local hp = creature:getHealthPercent()
        if hp and hp <= 0 then bossDied(creature) end
    end)

    local function tileIds(position)
        local tile = g_map.getTile(position)
        if not tile then return 'sem tile' end
        local ids = {}
        for _, item in ipairs(tile:getItems()) do ids[#ids + 1] = tostring(item:getId()) end
        return table.concat(ids, ',')
    end

    local function hasPortal(position)
        local tile = g_map.getTile(position)
        if not tile then return false end
        for _, item in ipairs(tile:getItems()) do
            if item:getId() == PORTAL_ID then return true end
        end
        return false
    end

    -- Primeiro o sqm da morte e vizinhos; so entao os tiles carregados (1x por segundo).
    local function findPortal(fight)
        local dead = fight.dead.pos
        if fight.portal and hasPortal(fight.portal) then return fight.portal end
        fight.portal = nil
        for radius = 0, 2 do
            for dx = -radius, radius do
                for dy = -radius, radius do
                    local position = { x = dead.x + dx, y = dead.y + dy, z = dead.z }
                    if math.max(math.abs(dx), math.abs(dy)) == radius and hasPortal(position) then
                        fight.portal = position
                        return position
                    end
                end
            end
        end
        if now >= (fight.nextScan or 0) then
            fight.nextScan = now + 1000
            for _, tile in ipairs(g_map.getTiles(dead.z)) do
                local position = tile:getPosition()
                if distance(position, dead) <= 7 and hasPortal(position) then
                    fight.portal = position
                    return position
                end
            end
        end
        return nil
    end

    local function walkInto(portal)
        local origin = player:getPosition()
        local dx, dy = portal.x - origin.x, portal.y - origin.y
        if dx == 0 and dy == 0 then
            g_game.walk(2)             -- em cima sem teleportar: sai para entrar de novo
        elseif math.abs(dx) + math.abs(dy) == 1 then
            if dx == 1 then g_game.walk(1) elseif dx == -1 then g_game.walk(3)
            elseif dy == 1 then g_game.walk(2) else g_game.walk(0) end
        elseif not autoWalk(portal, 20, { ignoreNonPathable = true }) then
            -- sem caminho calculado: um passo na direcao do portal
            if math.abs(dx) >= math.abs(dy) then g_game.walk(dx > 0 and 1 or 3)
            else g_game.walk(dy > 0 and 2 or 0) end
        end
    end

    local function succeed(fight)
        if fight.restoreTargetBot and TargetBot then TargetBot.setOn() end
        B.done = { name = fight.name, at = now, from = fight.dead.pos }
        B.fight = nil
        note('teleportado para ' .. at(player:getPosition()) .. '; rota segue | ' .. routeAt())
    end

    -- Perdeu o portal: volta a esperar o chefe renascer, em vez de travar.
    local function miss(fight, reason)
        note(reason .. ' | itens no sqm da morte: ' .. tileIds(fight.dead.pos))
        if fight.misses + 1 >= MAX_MISSES then
            B.fight = nil
            return sagaFail('Saga Boss', 'Falhei ' .. MAX_MISSES .. ' vezes no portal de ' .. fight.name .. '.')
        end
        if fight.restoreTargetBot and TargetBot then TargetBot.setOn() end
        B.fight = { name = fight.name, armedAt = now, misses = fight.misses + 1 }
        note('esperando ' .. fight.name .. ' renascer')
    end

    local function drive()
        local fight = B.fight
        if not fight or not fight.dead then return end
        holdCaveBot()
        if targetBotOn() then TargetBot.setOff() end
        local position = player:getPosition()

        -- Teleportou: salto de posicao entre dois ciclos ou ja longe de onde o chefe morreu.
        local previous = fight.last
        fight.last = { x = position.x, y = position.y, z = position.z }
        if (previous and (previous.z ~= position.z or distance(previous, position) > 10))
            or position.z ~= fight.dead.pos.z or distance(position, fight.dead.pos) > 30 then
            return succeed(fight)
        end

        local elapsed = now - fight.dead.at
        if elapsed < PORTAL_DELAY then return end
        local portal = findPortal(fight)
        if portal then
            if not fight.seenAt then note('portal em ' .. at(portal)) end
            fight.seenAt = now
            if elapsed > ENTER_LIMIT then return miss(fight, 'nao consegui entrar no portal') end
            if now >= (fight.nextStep or 0) then
                fight.nextStep = now + STEP_MS
                walkInto(portal)
            end
        elseif fight.seenAt then
            -- pode ter sumido da tela por eu ter entrado: o salto acima decide primeiro
            if now - fight.seenAt > LOST_MS then return miss(fight, 'o portal sumiu') end
        elseif elapsed > NEVER_MS then
            return miss(fight, 'nao achei portal ' .. PORTAL_ID)
        end
    end

    macro(100, drive)

    function B.run(retries, name)
        -- Vale para qualquer repeticao da acao enquanto estiver do outro lado.
        if alreadyThrough(name) then
            B.fight = nil
            note('rota liberada | ' .. routeAt())
            return true
        end
        if not B.fight or B.fight.name ~= name then B.arm(name) end
        local fight = B.fight
        -- Teleportei sem ver a morte (portal usado pela rota ou evento perdido): libera a rota.
        local here, from = player:getPosition(), fight.dead and fight.dead.pos or fight.armPos
        if from and (here.z ~= from.z or distance(here, from) > 30) then
            B.done = { name = name, at = now, from = from }
            if fight.restoreTargetBot and TargetBot then TargetBot.setOn() end
            B.fight = nil
            note('teleporte detectado na rota; rota liberada em ' .. at(here))
            return true
        end
        CaveBot.delay(200)
        if not fight.dead and now - fight.armedAt > KILL_LIMIT then
            B.fight = nil
            return sagaFail('Saga Boss', 'Nao vi a morte de ' .. name .. '.')
        end
        return 'retry'
    end
end

--------------------------------------- 1 CEREBRO ---------------------------------------
-- Mata um monstro por vez (TargetBot desligado), abre so aquele corpo e pega 1 cerebro.
do
    SagaCerebro = { state = nil }
    local C = SagaCerebro
    local BRAIN_ID = 5808
    local BRAIN_MOB = 'prisioneira'   -- fora do TargetBot: so esta rotina ataca
    local RANGE = 7
    local TOTAL_LIMIT = 5 * 60000

    local function note(text)
        info('[Saga Cerebro] ' .. text)
    end

    local function containerKey(container)
        local item = container:getContainerItem()
        return container:getId() .. ':' .. tostring(item and item:getId())
    end

    local function itemsText(container)
        local parts = {}
        for _, item in ipairs(container:getItems()) do
            parts[#parts + 1] = item:getId() .. 'x' .. math.max(1, item:getCount())
        end
        return table.concat(parts, ', ')
    end

    -- So as bags que ja estavam abertas antes de abrir qualquer corpo.
    local function isBag(state, container)
        return state.bags ~= nil and state.bags[containerKey(container)] == true
    end

    -- NAO usar itemAmount: ele conta todos os conteineres abertos, inclusive o corpo.
    local function bagCount(state)
        local total = 0
        local function add(item)
            if item and item:getId() == BRAIN_ID then total = total + math.max(1, item:getCount()) end
        end
        for slot = 1, 10 do add(player:getInventoryItem(slot)) end
        for _, container in pairs(g_game.getContainers()) do
            if isBag(state, container) then
                for _, item in ipairs(container:getItems()) do add(item) end
            end
        end
        return total
    end

    -- Abre a mochila das costas se nada estiver aberto (sem bag aberta nao ha o que conferir).
    local function ensureBag(state)
        for _ in pairs(g_game.getContainers()) do return true end
        local back = player:getInventoryItem(3)
        if back and now >= (state.nextBag or 0) then
            state.nextBag = now + 1500
            g_game.open(back)
        end
        return false
    end

    local function closeCorpse(state)
        if state.corpse then pcall(g_game.close, state.corpse) end
        state.corpse = nil
    end

    onContainerOpen(function(container)
        local state = C.state
        if not state or state.phase ~= 'loot' or state.corpse then return end
        local item = container:getContainerItem()
        if item and item:getId() == state.corpseId then state.corpse = container end
    end)

    onCreatureHealthPercentChange(function(creature, percent)
        local state = C.state
        if not state or state.phase ~= 'kill' or percent > 0 or creature:getId() ~= state.targetId then return end
        state.killed = true
    end)

    local function go(state, phase)
        state.phase, state.since = phase, now
    end

    local function monsters()
        local origin, list = player:getPosition(), {}
        for _, creature in ipairs(getSpectators()) do
            local position = creature:getPosition()
            if creature:isMonster() and creature:getName():lower() == BRAIN_MOB
                and position and position.z == origin.z
                and distance(origin, position) <= RANGE and creature:getHealthPercent() > 0 then
                list[#list + 1] = { creature = creature, distance = distance(origin, position) }
            end
        end
        table.sort(list, function(a, b) return a.distance < b.distance end)
        return list
    end

    -- Destino do cerebro: uma bag aberta com espaco; senao a mochila das costas.
    local function destination(state)
        for _, container in pairs(g_game.getContainers()) do
            if isBag(state, container) and container:getItemsCount() < container:getCapacity() then
                return container:getSlotPosition(container:getItemsCount())
            end
        end
        return nil            -- todas as bags abertas estao cheias
    end

    local function finish()
        if C.state then closeCorpse(C.state) end
        C.state = nil
        g_game.cancelAttackAndFollow()
    end

    local function fail(reason)
        finish()
        return sagaFail('Saga Cerebro', reason)
    end

    local function pickTarget(state)
        local list = monsters()
        if #list == 0 then return end
        local target = list[1].creature
        state.targetId, state.target, state.killed = target:getId(), target, false
        state.lastPos, state.lastHp, state.lastSeen = target:getPosition(), target:getHealthPercent(), now
        g_game.setChaseMode(1)
        g_game.attack(target)
        go(state, 'kill')
    end

    local function kill(state)
        local alive = nil
        for _, entry in ipairs(monsters()) do
            if entry.creature:getId() == state.targetId then alive = entry.creature end
        end
        if alive then
            state.lastPos, state.lastHp, state.lastSeen = alive:getPosition(), alive:getHealthPercent(), now
        end
        if state.killed or (not alive and state.lastHp <= 30) then
            note('prisioneira morta; indo ao corpo')
            g_game.cancelAttackAndFollow()
            state.corpsePos = { x = state.lastPos.x, y = state.lastPos.y, z = state.lastPos.z }
            state.opens = 0
            go(state, 'open')
        elseif not alive then
            if now - state.lastSeen > 2000 then go(state, 'pick') end
        elseif now >= (state.nextAttack or 0) then
            state.nextAttack = now + 1000
            local current = g_game.getAttackingCreature()
            if not current or current:getId() ~= state.targetId then g_game.attack(alive) end
        end
    end

    local function open(state)
        local origin = player:getPosition()
        if distance(origin, state.corpsePos) > 1 then
            if now >= (state.nextStep or 0) then
                state.nextStep = now + 600
                autoWalk(state.corpsePos, 10, { ignoreNonPathable = true, precision = 1 })
            end
            if now - state.since > 8000 then go(state, 'pick') end
            return
        end
        if now - state.since < 500 then return end   -- corpo aparece
        local tile = g_map.getTile(state.corpsePos)
        local corpse = nil
        if tile then
            for _, item in ipairs(tile:getItems()) do
                if item:isContainer() then corpse = item break end
            end
        end
        if corpse then
            state.corpseId, state.corpse = corpse:getId(), nil
            state.opens = state.opens + 1
            go(state, 'loot')
            g_game.open(corpse)
        elseif now - state.since > 4000 then
            go(state, 'pick')
        end
    end

    local function loot(state)
        if not state.corpse then
            if now - state.since > 1500 then
                if state.opens >= 3 then go(state, 'pick') else state.phase, state.since = 'open', now - 600 end
            end
            return nil
        end
        if now - state.since < 300 then return nil end
        note('corpo aberto: ' .. itemsText(state.corpse))
        for _, item in ipairs(state.corpse:getItems()) do
            if item:getId() == BRAIN_ID then
                local target = destination(state)
                if not target then return 'full' end
                note('movendo 1 cerebro para a bag')
                g_game.move(item, target, 1)        -- somente 1
                go(state, 'moved')
                return nil
            end
        end
        note('corpo sem o item ' .. BRAIN_ID)
        closeCorpse(state)
        go(state, 'pick')
    end

    function C.run(retries)
        local state = C.state
        if not state or retries == 0 or now - state.last > 60000 then
            state = { startedAt = now, last = now }
            go(state, 'pick')
            C.state = state
        end
        state.last = now
        CaveBot.delay(200)
        if TargetBot and TargetBot.isOn and TargetBot.isOn() then TargetBot.setOff() end
        if not ensureBag(state) then
            if now - state.startedAt > 10000 then return fail('Nao consegui abrir a mochila.') end
            return 'retry'
        end

        if not state.bags then
            state.bags = {}
            for _, container in pairs(g_game.getContainers()) do
                state.bags[containerKey(container)] = true
                note('bag considerada: ' .. tostring(containerKey(container)) .. ' -> ' .. itemsText(container))
            end
        end

        if bagCount(state) >= 1 then
            note('cerebro na bag; seguindo para o bau')
            finish()
            return true
        end
        if now - state.startedAt > TOTAL_LIMIT then return fail('Nenhum cerebro em 5 minutos.') end

        if state.phase == 'pick' then
            pickTarget(state)
        elseif state.phase == 'kill' then
            kill(state)
        elseif state.phase == 'open' then
            open(state)
        elseif state.phase == 'loot' then
            if loot(state) == 'full' then return fail('Bag cheia: nao ha espaco para o cerebro.') end
        elseif state.phase == 'moved' then
            if now - state.since > 1500 then       -- nao chegou na bag
                note('o cerebro nao chegou na bag; tentando outra prisioneira')
                closeCorpse(state)
                go(state, 'pick')
            end
        end
        return 'retry'
    end
end


------------------------------------------ KAKASHI ------------------------------------------
--   return SagaKakashi.run(retries, "nome do dialogo", "accept" | "deliver_talisma" | ...)
-- A acao e enviada explicitamente (nao depende do botao da tela). O texto da saudacao
-- nao e conhecido: vale qualquer fala dele; sem fala, segue mesmo assim e avisa.
do
    SagaKakashi = { greetedAt = 0, state = nil }
    local K = SagaKakashi
    local RANGE, FIND_MS, GREET_MS = 3, 10000, 4000
    local READY_MS, RESULT_MS, CLOSE_MS = 2500, 3000, 1500
    local ACTIONS = { accept = true, deliver_talisma = true, deliver_essence = true, deliver_money = true }
    local STALE_MS = 3000

    local function isKakashi(name)
        local lower = tostring(name):lower()
        return lower:find('kakashi', 1, true) ~= nil and lower:find('senpai', 1, true) == nil
    end

    onTalk(function(name, level, mode, text)
        if mode ~= 51 or not isKakashi(name) then return end
        if not tostring(text):lower():find('good bye', 1, true) then K.greetedAt = now end
    end)

    local function findKakashi()
        local origin = player:getPosition()
        for _, creature in ipairs(getSpectators()) do
            local position = creature:getPosition()
            if creature:isNpc() and isKakashi(creature:getName()) and position and position.z == origin.z
                and math.max(math.abs(position.x - origin.x), math.abs(position.y - origin.y)) <= RANGE then
                return creature
            end
        end
        return nil
    end

    local function kakashiModule()
        local ok, m = pcall(function() return modules.game_npc end)
        if ok and m and type(m.kakashiAction) == 'function' then return m end
        return nil
    end

    local function fail(reason)
        K.state = nil
        warn('[Saga Kakashi] ' .. reason .. ' CaveBot desligado; a rota ficou neste ponto.')
        pcall(playSound, '/sounds/alarm.ogg')
        CaveBot.setOff()
        return 'retry'
    end

    local function go(state, phase)
        state.phase, state.since = phase, now
    end

    function K.run(retries, label, action)
        if not ACTIONS[action] then return fail('Acao desconhecida: ' .. tostring(action) .. '.') end
        local state = K.state
        if state and state.label == label and state.sent and now - state.last > STALE_MS then
            K.state = nil      -- pausado depois de enviar: nunca enviar de novo
            return true
        end
        if not state or retries == 0 or state.label ~= label or now - state.last > STALE_MS then
            state = { label = label, sent = false, last = now }
            go(state, 'find')
            K.state = state
        end
        state.last = now
        CaveBot.delay(200)

        local m = kakashiModule()
        if state.phase == 'find' then
            if not m then return fail('Funcao kakashiAction nao acessivel.') end
            local npc = findKakashi()
            if npc then
                NPC.say('hi ' .. npc:getName())
                go(state, 'greet')
            elseif now - state.since > FIND_MS then
                return fail('Kakashi nao encontrado a ate ' .. RANGE .. ' sqm.')
            end
        elseif state.phase == 'greet' then
            if K.greetedAt >= state.since then
                go(state, 'ready')
            elseif now - state.since > GREET_MS then
                info('[Saga Kakashi] sem fala depois do hi; enviando mesmo assim: ' .. label)
                go(state, 'ready')
            end
        elseif state.phase == 'ready' then
            if now - state.since >= READY_MS then
                if not findKakashi() then return fail('Longe do Kakashi antes da acao.') end
                state.sent = true          -- marcado antes: no maximo um envio
                local ok, err = pcall(m.kakashiAction, action)
                if not ok then return fail('Erro ao enviar ' .. action .. ': ' .. tostring(err) .. '.') end
                info('[Saga Kakashi] enviado ' .. action .. ': ' .. label)
                go(state, 'result')
            end
        elseif state.phase == 'result' then
            if now - state.since >= RESULT_MS then
                if type(m.closeKakashi) == 'function' then pcall(m.closeKakashi) end
                NPC.say('bye')
                go(state, 'close')
            end
        elseif state.phase == 'close' then
            if now - state.since >= CLOSE_MS then
                K.state = nil
                return true
            end
        end
        return 'retry'
    end
end
