TargetBot.Looting = {}
TargetBot.Looting.list = {} -- list of containers to loot

local ui
local items = {}
local containers = {}
local itemsById = {}
local containersById = {}
local dontSave = false

TargetBot.Looting.setup = function()
    ui = UI.createWidget("TargetBotLootingPanel")
    UI.Container(TargetBot.Looting.onItemsUpdate, true, nil, ui.items)
    UI.Container(TargetBot.Looting.onContainersUpdate, true, nil, ui.containers)
    ui.everyItem.onClick = function()
        ui.everyItem:setOn(not ui.everyItem:isOn())
        TargetBot.save()
    end
    ui.maxDangerPanel.value.onTextChange = function()
        local value = tonumber(ui.maxDangerPanel.value:getText())
        if not value then
            ui.maxDangerPanel.value:setText(0)
        end
        if dontSave then return end
        TargetBot.save()
    end
    ui.minCapacityPanel.value.onTextChange = function()
        local value = tonumber(ui.minCapacityPanel.value:getText())
        if not value then
            ui.minCapacityPanel.value:setText(0)
        end
        if dontSave then return end
        TargetBot.save()
    end
end

TargetBot.Looting.onItemsUpdate = function()
    if dontSave then return end
    TargetBot.save()
    TargetBot.Looting.updateItemsAndContainers()
end

TargetBot.Looting.onContainersUpdate = function()
    if dontSave then return end
    TargetBot.save()
    TargetBot.Looting.updateItemsAndContainers()
end

TargetBot.Looting.update = function(data)
    dontSave = true
    TargetBot.Looting.list = {}
    ui.items:setItems(data['items'] or {})
    ui.containers:setItems(data['containers'] or {})
    ui.everyItem:setOn(data['everyItem'])
    ui.maxDangerPanel.value:setText(data['maxDanger'] or 10)
    ui.minCapacityPanel.value:setText(data['minCapacity'] or 100)
    TargetBot.Looting.updateItemsAndContainers()
    dontSave = false
    --vBot
    vBot.lootConainers = {}
    vBot.lootItems = {}
    for i, item in ipairs(containers) do   -- ja considera as bags das Categorias de loot (bagOverride)
        table.insert(vBot.lootConainers, item['id'])
    end
    for i, item in ipairs(ui.items:getItems()) do
        table.insert(vBot.lootItems, item['id'])
    end
end

TargetBot.Looting.save = function(data)
    data['items'] = ui.items:getItems()
    data['containers'] = ui.containers:getItems()
    data['maxDanger'] = tonumber(ui.maxDangerPanel.value:getText())
    data['minCapacity'] = tonumber(ui.minCapacityPanel.value:getText())
    data['everyItem'] = ui.everyItem:isOn()
end

TargetBot.Looting.updateItemsAndContainers = function()
    items = ui.items:getItems()
    containers = ui.containers:getItems()
    itemsById = {}
    containersById = {}
    for i, item in ipairs(items) do
        itemsById[item.id] = 1
    end
    for i, container in ipairs(containers) do
        containersById[container.id] = 1
    end
    -- Categorias de loot (loot_categorias.lua): as bags de loot vem de la; o painel antigo so serve de reserva
    local own = TargetBot.Looting.bagOverride and TargetBot.Looting.bagOverride()
    if own and own[1] then
        containers, containersById = {}, {}
        for _, id in ipairs(own) do
            containers[#containers + 1] = { id = id, count = 1 }
            containersById[id] = 1
        end
    end
    vBot.lootConainers = {}
    for _, container in ipairs(containers) do table.insert(vBot.lootConainers, container.id) end
end

-- "lootear tudo": definido pelas Categorias de loot (modo TUDO); sem elas vale o botao antigo "Loot every item"
local function lootAll()
    if TargetBot.Looting.lootAll ~= nil then return TargetBot.Looting.lootAll == true end
    return ui.everyItem:isOn()
end

-- painel e dados antigos (para o loot_categorias.lua migrar uma vez e esconder os campos)
TargetBot.Looting.legacy = function()
    return ui, ui.items:getItems(), ui.containers:getItems(), ui.everyItem:isOn()
end

local waitTill = 0
local waitingForContainer = nil
local openingEntry = nil -- entrada da fila do corpo que esta sendo aberto
local status = ""
local lastFoodConsumption = 0

-- ---------------------------------------------------------------- fila de corpos (melhorias)
-- * um corpo por tile na fila (count = quantos mobs morreram ali); corpo em cima de corpo: loota o de cima, depois abre o de baixo
--   (direto; se o servidor nao deixar, move o corpo ja lootado para um SQM livre ao lado)
-- * a ordem usa o tamanho do caminho (nao a distancia em linha reta)
-- * a fila NUNCA descarta corpo ainda nao lootado: so sai quando foi lootado, quando o corpo sumiu do tile (conferido na tela),
--   depois de 10 min (o corpo decai sozinho) ou apos 6 rodadas de 30 tentativas sem conseguir chegar
local ENTRY_MAX_AGE = 600000
-- corpo coberto por outro corpo: limites para nao ficar abrindo e fechando o mesmo corpo se o de cima nao sair do lugar
local COVER_MOVE_MAX = 3        -- tentativas de arrastar o corpo de cima
local COVER_MOVE_WAIT_MS = 4500 -- o servidor demora (3 s ou mais) para mover: espera isso antes de contar a tentativa como falha
local COVER_STUCK_MS = 25000    -- tempo total preso neste tile; passado isso desiste do corpo de baixo e segue
local OPEN_WAIT_MS = 1200       -- tempo esperando a janela do corpo abrir antes de contar falha / pedir de novo (lag do servidor)
local COVER_MEMORY_MS = 120000  -- tile onde o corpo de baixo ja foi dado como perdido: nao tenta de novo por um tempo
local badCover = {}              -- ["x,y,z"] = quando desistiu
local lastCoverMove = 0
local lastOpenCall = 0
local dumpedTile = {}
local function tileKey(p) return p.x .. "," .. p.y .. "," .. p.z end
-- diagnostico: so na maquina de desenvolvimento (dev.txt na pasta do bot). Grava as ultimas linhas em storage/looting_log.txt
local logLines, logPending = {}, false
local function devlog(text)
    if not (Bot and Bot.dev) then return end
    logLines[#logLines + 1] = os.date("%H:%M:%S") .. " " .. text
    if #logLines > 300 then table.remove(logLines, 1) end
    if not logPending then
        logPending = true
        schedule(1500, function()
            logPending = false
            pcall(g_resources.writeFileContents, configDir .. "/storage/looting_log.txt", table.concat(logLines, "\r\n"))
        end)
    end
end
local capNoted = false
local lastOrder, lastClean = 0, 0
local currentEntry = nil

local function sameTile(a, b) return a.x == b.x and a.y == b.y and a.z == b.z end

-- containers do tile, de cima para baixo: { item =, stack = }
local function corpsesOn(tile)
    local out = {}
    local ok, things = pcall(function() return tile:getThings() end)
    if not ok or type(things) ~= "table" then return out end
    for index = #things, 1, -1 do
        local thing = things[index]
        if thing and thing:isContainer() then out[#out + 1] = { item = thing, stack = index } end
    end
    return out
end

local function pathCost(where)
    local me = player:getPosition()
    local ok, path = pcall(findPath, me, where, 40, { ignoreNonPathable = true, ignoreCreatures = true, ignoreCost = true, precision = 1 })
    if ok and type(path) == "table" then return #path end
    return math.max(math.abs(me.x - where.x), math.abs(me.y - where.y)) + 20
end

local function refreshOrder()
    if now - lastOrder < 1000 then return end
    lastOrder = now
    local me = player:getPosition()
    for _, entry in ipairs(TargetBot.Looting.list) do
        entry.dist = entry.pos.z == me.z and pathCost(entry.pos) or 9999
    end
end

local function removeEntry(entry)
    for index, other in ipairs(TargetBot.Looting.list) do
        if other == entry then table.remove(TargetBot.Looting.list, index) break end
    end
    if currentEntry == entry then currentEntry = nil end
end

-- housekeeping a cada 2 s: so tira o que realmente nao existe mais
local function cleanList()
    if now - lastClean < 2000 then return end
    lastClean = now
    local me = player:getPosition()
    for index = #TargetBot.Looting.list, 1, -1 do
        local entry = TargetBot.Looting.list[index]
        local drop = now - (entry.added or now) > ENTRY_MAX_AGE
        if not drop and entry.pos.z == me.z and math.abs(entry.pos.x - me.x) <= 6 and math.abs(entry.pos.y - me.y) <= 4 then
            local tile = g_map.getTile(entry.pos)
            if tile and #corpsesOn(tile) == 0 and not (openingEntry == entry) then drop = true end   -- decaiu ou outro player pegou
        end
        if drop then
            if currentEntry == entry then currentEntry = nil end
            table.remove(TargetBot.Looting.list, index)
        end
    end
end

-- proxima entrada: mesmo andar, dentro do alcance, fora da pausa de retentativa; perto primeiro (lootLast) ou longe primeiro
local function nextEntry()
    local me = player:getPosition()
    local maxRange = storage.extras.looting or 40
    local best
    for _, entry in ipairs(TargetBot.Looting.list) do
        if entry.pos.z == me.z and (entry.retryAt or 0) <= now
            and math.max(math.abs(me.x - entry.pos.x), math.abs(me.y - entry.pos.y)) <= maxRange then
            local d = entry.dist or 0
            if not best or (storage.extras.lootLast and d < (best.dist or 0)) or (not storage.extras.lootLast and d > (best.dist or 0)) then
                best = entry
            end
        end
    end
    return best
end

-- vizinhos livres (sem criatura; sem outro corpo primeiro) para afastar um corpo ja lootado, em ordem de preferencia.
-- Cada nova tentativa usa o proximo da lista (o servidor pode recusar um SQM e aceitar outro).
local function freeNeighbors(center)
    local list = {}
    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                local where = { x = center.x + dx, y = center.y + dy, z = center.z }
                local tile = g_map.getTile(where)
                if tile and tile:isWalkable() and #tile:getCreatures() == 0 then
                    list[#list + 1] = { pos = where, score = #corpsesOn(tile) == 0 and 0 or 1 }
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.score < b.score end)
    return list
end

TargetBot.Looting.getStatus = function()
    return status
end

-- usado pelas "Bags por item" (aLoot.lua) enquanto uma bag especial abre
TargetBot.Looting.wait = function(ms)
    waitTill = now + ms
end

TargetBot.Looting.process = function(targets, dangerLevel)
    if (not items[1] and not lootAll() and not TargetBot.Looting.onlyIds
        and not (TargetBot.Looting.bagRules and next(TargetBot.Looting.bagRules))) or not containers[1] then
        status = ""
        return false
    end
    if dangerLevel > tonumber(ui.maxDangerPanel.value:getText()) then
        status = "High danger"
        return false
    end
    if player:getFreeCapacity() < tonumber(ui.minCapacityPanel.value:getText()) then
        -- a fila NAO e mais apagada: os corpos esperam ate haver capacidade. O aviso vale so no 1o ciclo (como antes),
        -- para o CaveBot nao ficar parado.
        status = capNoted and "" or "No cap"
        capNoted = true
        return false
    end
    capNoted = false
    cleanList()
    refreshOrder()
    local loot = nextEntry()
    currentEntry = loot
    if loot == nil then
        status = ""
        return false
    end

    if waitTill > now then
        return true
    end
    local containers = g_game.getContainers()
    local lootContainers = TargetBot.Looting.getLootContainers(containers)

    -- check if there's container for loot and has empty space for it
    if not lootContainers[1] then
        -- there's no space, don't loot
        status = "No space"
        return false
    end

    status = "Looting"

    for index, container in pairs(containers) do
        if container.lootContainer then
            TargetBot.Looting.lootContainer(lootContainers, container)
            return true
        end
    end

    local pos = player:getPosition()
    local dist = math.max(math.abs(pos.x-loot.pos.x), math.abs(pos.y-loot.pos.y))
    if loot.tries > 30 then
        -- nao conseguiu chegar: pausa 8 s e tenta de novo (descarta so depois de 6 rodadas)
        loot.tries, loot.retryAt, loot.cycles = 0, now + 8000, (loot.cycles or 0) + 1
        if loot.cycles >= 6 then removeEntry(loot) end
        return true
    end

    local tile = g_map.getTile(loot.pos)
    if dist >= 3 or not tile then
        loot.tries = loot.tries + 1
        TargetBot.walkTo(loot.pos, 20, { ignoreNonPathable = true, precision = 2 })
        return true
    end

    local corpses = corpsesOn(tile)
    loot.done = loot.done or {}
    -- tile onde ja se desistiu do corpo de baixo: so o corpo de cima (o mais novo) e tentado
    local remembered = badCover[tileKey(loot.pos)]
    if remembered and now - remembered < COVER_MEMORY_MS then
        for index = 2, #corpses do loot.done[corpses[index].stack] = true end
    end
    local target
    for _, corpse in ipairs(corpses) do
        if not loot.done[corpse.stack] then target = corpse break end
    end
    if not target then
        removeEntry(loot)          -- todos os corpos deste tile ja foram lootados (ou sumiram)
        return true
    end

    -- a abertura anterior nao deu certo (o container nao abriu)?
    if loot.openAt and now - loot.openAt > OPEN_WAIT_MS then
        loot.openFails = (loot.openFails or 0) + 1
        loot.openAt = nil
    end

    -- marcas de corpos lootados que nao estao mais no tile (foram arrastados ou decairam) saem da lista
    for stack in pairs(loot.done) do
        local present = false
        for _, corpse in ipairs(corpses) do if corpse.stack == stack then present = true break end end
        if not present then loot.done[stack] = nil end
    end

    -- corpo coberto por outro corpo ja lootado: tenta abrir direto; se falhar 2 vezes, afasta o de cima.
    -- Se nao ha SQM livre ao lado, ou o corpo de cima nao saiu depois de COVER_MOVE_MAX tentativas / COVER_STUCK_MS,
    -- desiste do corpo de baixo (marca como feito) e o looting continua.
    local cover = corpses[1]
    local covered = cover ~= nil and cover.stack ~= target.stack
    if loot.moveAt and not covered then
        -- o corpo de cima saiu do tile depois de arrastado: volta a abrir o de baixo normalmente
        devlog("corpo de cima saiu do tile " .. tileKey(loot.pos) .. " (" .. math.floor((now - loot.moveAt) / 100) / 10 .. " s depois do arrasto)")
        loot.moveAt, loot.moveTries, loot.coverSince, loot.openFails, loot.openAt = nil, 0, nil, 0, nil
    end
    if covered and (loot.openFails or 0) >= 2 then
        if dist > 1 then
            loot.tries = loot.tries + 1
            TargetBot.walkTo(loot.pos, 20, { ignoreNonPathable = true, precision = 1 })
            return true
        end
        loot.coverSince = loot.coverSince or now
        -- arrasto pedido ha pouco: o servidor demora, espera antes de decidir se falhou (nao pede de novo)
        if loot.moveAt and now - loot.moveAt < COVER_MOVE_WAIT_MS then return true end
        local candidates = freeNeighbors(loot.pos)
        local okMove, notMoveable = pcall(function() return cover.item:isNotMoveable() end)
        if okMove and notMoveable then
            devlog("corpo de cima nao pode ser arrastado (imovel); desistindo do corpo de baixo")
        end
        if #candidates == 0 or (okMove and notMoveable) or (loot.moveTries or 0) >= COVER_MOVE_MAX
            or now - loot.coverSince > COVER_STUCK_MS then
            devlog("desistiu do corpo de baixo em " .. tileKey(loot.pos) .. " (sqm livres=" .. #candidates
                .. ", tentativas=" .. (loot.moveTries or 0) .. ", ha " .. math.floor((now - loot.coverSince) / 1000) .. " s)")
            badCover[tileKey(loot.pos)] = now
            loot.done[target.stack] = true   -- desiste deste corpo
            loot.openFails, loot.openAt, loot.moveTries, loot.coverSince, loot.moveAt = 0, nil, 0, nil, nil
            return true
        end
        local choice = candidates[((loot.moveTries or 0) % #candidates) + 1]
        loot.moveTries = (loot.moveTries or 0) + 1
        loot.moveAt = now
        lastCoverMove = now
        devlog("arrastando corpo de cima (id " .. cover.item:getId() .. ", pilha " .. cover.stack .. ") de " .. tileKey(loot.pos)
            .. " para " .. tileKey(choice.pos) .. " (tentativa " .. loot.moveTries .. "); espera " .. COVER_MOVE_WAIT_MS / 1000 .. " s")
        local okCall, err = pcall(function() g_game.move(cover.item, choice.pos, 1) end)
        if not okCall then devlog("g_game.move falhou: " .. tostring(err)) end
        loot.openAt = nil   -- openFails continua >= 2: segue no ramo do arrasto ate o corpo de cima sair
        waitTill = now + 500
        return true
    end

    -- seguranca: o container nao abre de jeito nenhum (6 falhas seguidas): desiste deste corpo e segue
    if (loot.openFails or 0) >= 6 then
        loot.done[target.stack] = true
        loot.openFails, loot.openAt = 0, nil
        return true
    end

    -- ainda esperando a janela do corpo que acabou de ser pedido: nao pede de novo (antes pedia a cada 200 ms e a falha
    -- de abertura nunca era contada, porque o relogio da falha era reiniciado a cada pedido)
    if waitingForContainer and loot.openAt and now - loot.openAt <= OPEN_WAIT_MS then return true end
    loot.openingStack = target.stack
    loot.openAt = now
    openingEntry = loot
    lastOpenCall = now
    if Bot and Bot.dev and not dumpedTile[tileKey(loot.pos)] then
        dumpedTile[tileKey(loot.pos)] = true
        local parts = {}
        local okThings, things = pcall(function() return tile:getThings() end)
        if okThings and type(things) == "table" then
            for index, thing in ipairs(things) do
                parts[#parts + 1] = index .. ":" .. thing:getId() .. (thing:isCreature() and "c" or "") .. (thing:isContainer() and "B" or "")
            end
        end
        devlog("coisas no tile " .. tileKey(loot.pos) .. " (indice:id; c=criatura, B=container): " .. table.concat(parts, " ") .. " | eu em " .. tileKey(player:getPosition()))
    end
    devlog("abrindo corpo pilha " .. target.stack .. " (id " .. target.item:getId() .. ") de " .. #corpses .. " no tile " .. tileKey(loot.pos)
        .. " | falhas de abertura=" .. (loot.openFails or 0))
    g_game.open(target.item)
    waitTill = now + (storage.extras.lootDelay or 200)
    waitingForContainer = target.item:getId()

    return true
end

TargetBot.Looting.getLootContainers = function(containers)
    local lootContainers = {}
    local openedContainersById = {}
    local toOpen = nil
    for index, container in pairs(containers) do
        openedContainersById[container:getContainerItem():getId()] = 1
        if containersById[container:getContainerItem():getId()] and not container.lootContainer then
            if container:getItemsCount() < container:getCapacity() or container:hasPages() then
                table.insert(lootContainers, container)
            else -- it's full, open next container if possible
                for slot, item in ipairs(container:getItems()) do
                    if item:isContainer() and containersById[item:getId()] then
                        toOpen = {item, container}
                        break
                    end
            end
            end
        end
    end
    if not lootContainers[1] then
        if toOpen then
            g_game.open(toOpen[1], toOpen[2])
            waitTill = now + 500 -- wait 0.5s
            return lootContainers
        end
        -- check containers one more time, maybe there's any loot container
        for index, container in pairs(containers) do
            if not containersById[container:getContainerItem():getId()] and not container.lootContainer then
                for slot, item in ipairs(container:getItems()) do
                    if item:isContainer() and containersById[item:getId()] then
                        g_game.open(item)
                        waitTill = now + 500 -- wait 0.5s
                        return lootContainers
                    end
                end
            end
        end
        -- can't find any lootContainer, let's check slots, maybe there's one
        for slot = InventorySlotFirst, InventorySlotLast do
            local item = getInventoryItem(slot)
            if item and item:isContainer() and not openedContainersById[item:getId()] then
                -- container which is not opened yet, let's open it
                g_game.open(item)
                waitTill = now + 500 -- wait 0.5s
                return lootContainers
            end
        end
    end
    return lootContainers
end

TargetBot.Looting.lootContainer = function(lootContainers, container)
    -- loot items
    local nextContainer = nil
    -- loot especifico (aLoot.lua): so os IDs escolhidos, ignora a lista e "todos os itens"
    local only = TargetBot.Looting.onlyIds
    for i, item in ipairs(container:getItems()) do
        local wanted
        if only then wanted = only[item:getId()]
        else wanted = itemsById[item:getId()] or (TargetBot.Looting.bagRules and TargetBot.Looting.bagRules[item:getId()]) end
        if item:isContainer() and not wanted then
            nextContainer = item
        elseif wanted or (not only and lootAll() and not item:isContainer()) then
            item.lootTries = (item.lootTries or 0) + 1
            if item.lootTries <= 10 then -- 10 tentativas de 0.3s (servidor com lag); depois pula
                return TargetBot.Looting.lootItem(lootContainers, item)
            end
        elseif storage.foodItems and storage.foodItems[1] and lastFoodConsumption + 5000 < now then
            for _, food in ipairs(storage.foodItems) do
                if item:getId() == food.id then
                    g_game.use(item)
                    lastFoodConsumption = now
                    return
                end
            end
        end
    end

    -- no more items to loot, open next container
    if nextContainer then
        nextContainer.lootTries = (nextContainer.lootTries or 0) + 1
        if nextContainer.lootTries < 2 then -- max 0.6s to open it
            g_game.open(nextContainer, container)
            waitTill = now + 300 -- give it 0.3s to open
            waitingForContainer = nextContainer:getId()
            return
        end
    end

    -- looting finished, remove container from list
    container.lootContainer = false
    g_game.close(container)
    -- a fila pode ter sido reordenada enquanto o corpo estava aberto
    if container.lootEntry then
        local entry = container.lootEntry
        entry.done = entry.done or {}
        if container.lootStack then entry.done[container.lootStack] = true end
        entry.count = (entry.count or 1) - 1
        entry.tries, entry.openFails, entry.openAt = 0, 0, nil
        if entry.count <= 0 then removeEntry(entry) end    -- ainda ha corpo neste tile: a entrada fica para o proximo
    else
        removeEntry(currentEntry or TargetBot.Looting.list[1])
    end
end

onTextMessage(function(mode, text)
    if Bot and Bot.dev and (now - lastCoverMove < 3000 or now - lastOpenCall < 1500) then devlog("mensagem do servidor: " .. tostring(text)) end
    if TargetBot.isOff() then return end
    if #TargetBot.Looting.list == 0 then return end
    if string.find(text:lower(), "you are not the owner") then -- if we are not the owners of corpse then its a waste of time to try to loot it
        removeEntry(openingEntry or currentEntry)
    end
end)

TargetBot.Looting.lootItem = function(lootContainers, item)
    if item:isStackable() then
        local count = item:getCount()
        for _, container in ipairs(lootContainers) do
            for slot, citem in ipairs(container:getItems()) do
                if item:getId() == citem:getId() and citem:getCount() < 100 then
                    g_game.move(item, container:getSlotPosition(slot - 1), count)
                    waitTill = now + 300 -- give it 0.3s to move item
                    return
                end
            end
        end
    end

    local container = lootContainers[1]
    -- pilha nova: move o monte inteiro (itens que nao empilham seguem 1 a 1)
    local amount = item:isStackable() and item:getCount() or 1
    g_game.move(item, container:getSlotPosition(container:getItemsCount()), amount)
    waitTill = now + 300 -- give it 0.3s to move item
end

onContainerOpen(function(container, previousContainer)
    if now - lastOpenCall < 3000 then
        devlog("janela aberta id " .. container:getContainerItem():getId() .. " | esperava " .. tostring(waitingForContainer))
    end
    if container:getContainerItem():getId() == waitingForContainer then
        container.lootContainer = true
        container.lootEntry = openingEntry
        container.lootStack = openingEntry and openingEntry.openingStack
        if openingEntry then openingEntry.openAt = nil end
        waitingForContainer = nil
    end
end)

onCreatureDisappear(function(creature)
    if isInPz() then return end
    if not TargetBot.isOn() then return end
    if not creature:isMonster() then return end
    local config = TargetBot.Creature.calculateParams(creature, {}) -- return {craeture, config, danger, priority}
    if not config.config or config.config.dontLoot then
        return
    end
    local pos = player:getPosition()
    local mpos = creature:getPosition()
    local name = creature:getName()
    if pos.z ~= mpos.z or math.max(math.abs(pos.x-mpos.x), math.abs(pos.y-mpos.y)) > 6 then return end
    schedule(20, function() -- check in 20ms if there's container (dead body) on that tile
        if not containers[1] then return end
        local tile = g_map.getTile(mpos)
        if not tile then return end
        local container = tile:getTopUseThing()
        if not container or not container:isContainer() then return end
        -- outro mob morreu no mesmo SQM: soma um corpo na entrada existente (nao cria entrada repetida)
        for _, entry in ipairs(TargetBot.Looting.list) do
            if sameTile(entry.pos, mpos) then
                entry.count, entry.tries, entry.retryAt = (entry.count or 1) + 1, 0, 0
                container:setMarked('#000088')
                return
            end
        end
        if TargetBot.Looting.list[30] then return end -- too many items to loot
        if not findPath(player:getPosition(), mpos, 6, {ignoreNonPathable=true, ignoreCreatures=true, ignoreCost=true}) then return end
        table.insert(TargetBot.Looting.list, {pos=mpos, creature=name, container=container:getId(), added=now, tries=0, count=1, done={}})
        lastOrder = 0
        container:setMarked('#000088')
    end)
end)
