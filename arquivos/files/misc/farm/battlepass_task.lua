-- Battle Pass: tasks de abate e de entrega de itens automaticas.
-- Rota de cada mob: cavebot_configs/TASK<NomeDoMob>.cfg (ex.: "Supreme Sand" -> TASKSupremeSand).
-- Grave so label:inicio (saida da cidade), label:hunt (uma volta na cave) e label:voltar (retorno);
-- o restante (bless, kamui, conferencia de viagem, fim da task) e acrescentado ao iniciar.
-- Entrega: farma na rota do mob que dropa o item (tabela DELIVER) ate entregue + mochila atingir a quantia
-- e volta; se ja tiver tudo nao vai a cave. Clicar em Entregar no passe e manual.
-- Na task o loot e filtrado pelas Categorias de loot (so o item da entrega + categorias SEMPRE).
-- Dungeons, guild e gold nunca sao automatizadas.
setDefaultTab("Macros")

storage.bpTask = storage.bpTask or {}
local db = storage.bpTask
db.counters = db.counters or {}
local counters = db.counters

local TOWN = { x = 1026, y = 916, z = 7 }
local HOSPITAL = { x = 1077, y = 913, z = 7 }
local KAMUI = { x = 1863, y = 264, z = 6 }
local AREA_MARGIN = 30
local ROWS = 8
local AUTO = "Automatico (todas)"
local COLORS = { white = "#FFFFFF", gray = "#C8C8C8", green = "#6CFF6C", red = "#FF5C5C", orange = "#FF9F43",
    yellow = "#FFD75E", blue = "#7FC8FF", purple = "#D2A8FF" }

-- item pedido na missao de entrega -> mob que dropa. Sem "sword", sem acento e sem plural (ver itemKey)
local DELIVER = {
    ["elite anbu mask"] = "Anbu",
    ["asa de morcego"] = "Keshin",
    ["nukenin talisma"] = "Nukenin",
    ["nukenin talisman"] = "Nukenin",
    ["anbu armor"] = "Anbu",
    ["kamon eye"] = "kamon",
    ["dual slayer"] = "Gamaguren",
    ["dual slayer eletric"] = "Shinobi Skys",
    ["kimimaro tunic"] = "Iranki",
    ["dark leg"] = "Venom Snake",
}
local REFRESH_MS = 60000     -- entrega: pede ao passe a contagem da mochila
local STALL_MS = 1200000     -- entrega: 20 min sem contar item = avisa

local active = {}     -- missoes de abate e entrega acompanhadas
local engaged = {}    -- [id do monstro] = quando foi meu alvo
local counted = {}    -- [id do monstro] = quando a morte foi contada
local areas = {}      -- [perfil] = area da cave
local travelTries = {}
local startedAt = now
local lastTick = now
local nextStartAt = 0
local window = nil
local listKey = nil      -- opcoes atuais da lista de tasks
local fillingList = false

-- ---------------------------------------------------------------- missoes
local function readMissions()
    local bp = modules.game_battlepass and modules.game_battlepass.BattlePassRml
    local state = bp and bp.S
    local list = state and state.missions
    if type(list) ~= "table" then return nil end
    local result = {}
    for _, mission in pairs(list) do
        if type(mission) == "table" then result[#result + 1] = mission end
    end
    if #result == 0 then return nil end
    return result
end

-- ja existe rota TASK<nome> ? (sem diferenciar maiusculas e espacos)
local function hasRoute(name)
    local function plain(text) return (text:lower():gsub("[^%a%d]", "")) end
    local wanted = "task" .. plain(name)
    for _, file in ipairs(g_resources.listDirectoryFiles(configDir .. "/cavebot_configs", false, false) or {}) do
        local profile = tostring(file):match("([^/]+)%.cfg$")
        if profile and plain(profile) == wanted then return true end
    end
    return false
end

local function itemKey(name)
    local words = {}
    local plain = name:lower():gsub("\195\163", "a"):gsub("\227", "a")
    for word in plain:gmatch("[%a%d]+") do
        if word ~= "sword" then words[#words + 1] = (#word > 2 and word:gsub("s$", "") or word) end
    end
    return table.concat(words, " ")
end

-- "Entregue 20 Elite Anbu Mask" -> nome do item
local function deliverItem(mission)
    if mission.kind ~= "deliver" then return nil end
    local item = tostring(mission.txt or ""):match("^%s*Entregue%s+[%d%.]+x?%s+(.-)%s*$")
    if item and item ~= "" then return item end
end

-- "Derrote 5000 Supreme Sand" / "Derrote 1x Kakuzo" -> nome do monstro
local function monsterName(mission)
    local item = deliverItem(mission)
    if item then return DELIVER[itemKey(item)], item end
    if mission.kind ~= "kill" then return nil end
    local name = tostring(mission.txt or ""):match("^%s*Derrote%s+[%d%.]+x?%s+(.-)%s*$")
    if not name or name == "" or name:lower():find("dungeon", 1, true) then return nil end
    -- o passe as vezes escreve no plural ("Derrote 200 Bandits"); o monstro e a rota ficam no singular
    if name:sub(-1):lower() == "s" and not hasRoute(name) and hasRoute(name:sub(1, -2)) then
        name = name:sub(1, -2)
    end
    return name
end

local function log(entry) end

local function refresh()
    local missions = readMissions()
    if not missions then return false end
    local list, keys = {}, {}
    for _, mission in ipairs(missions) do
        local name, item = monsterName(mission)
        if name then
            local key = tostring(mission.id) .. "|" .. tostring(mission.txt) .. "|" .. tostring(mission.resetAt)
            keys[key] = true
            local st = tostring(mission.st)
            if st == "prog" or st == "ready" or (st == "done" and counters[key]) then
                local delivered = tonumber(mission.cur) or 0
                local bag = item and (tonumber(mission.bag) or 0) or 0
                local cur = delivered + bag     -- entrega: o que ja foi entregue mais o que esta na mochila
                local data = counters[key]
                if not data then
                    data = { base = cur, jogo = cur, alvo = 0, tela = 0 }
                    counters[key] = data
                end
                local entry = { key = key, name = name, item = item, delivered = delivered, bag = bag, goal = tonumber(mission.goal) or 0, st = st, data = data }
                if data.jogo ~= cur then
                    data.jogo = cur
                    log(entry)
                end
                list[#list + 1] = entry
            end
        end
    end
    local old = {}
    for key in pairs(counters) do
        if not keys[key] then old[#old + 1] = key end
    end
    for _, key in ipairs(old) do counters[key] = nil end
    active = list
    return true
end

BPTask = {}

-- a task so esta concluida quando o proprio passe confirma (contagem do jogo). A contagem propria (alvo) conta
-- abates que o servidor pode nao creditar; ela serve de aviso, nunca de conclusao (senao a task era trocada faltando abates).
local function isDone(entry)
    local data = entry.data
    if entry.st ~= "prog" or data.jogo >= entry.goal then return true, "jogo" end
    if not entry.item and data.alvo >= entry.goal - data.base and not data.warnedOwn then
        data.warnedOwn = true
        warn("[BP task] contagem propria " .. data.alvo .. "/" .. entry.goal .. ", mas o passe marca " .. data.jogo .. ": continuo ate o passe confirmar.")
    end
    return false
end

local function findEntry(name)
    local wanted = name:lower()
    local found = nil
    for _, entry in ipairs(active) do
        if entry.name:lower() == wanted then
            -- mesmo mob em duas missoes (abate e entrega): a pendente manda
            if not isDone(entry) then return entry end
            found = found or entry
        end
    end
    return found
end

-- "running", "done", "none" ou "loading"
function BPTask.status(name)
    local loaded = refresh()
    local entry = findEntry(name)
    if entry then
        local done, by = isDone(entry)
        return done and "done" or "running", entry, by
    end
    if not loaded then return "loading" end
    return "none"
end

-- ---------------------------------------------------------------- rotas
local function normalize(text)
    return (tostring(text):lower():gsub("[^%a%d]", ""))
end

local function expectedProfile(name)
    local parts = {}
    for word in name:gmatch("[%a%d]+") do
        parts[#parts + 1] = word:sub(1, 1):upper() .. word:sub(2)
    end
    return "TASK" .. table.concat(parts)
end

local function findProfile(name)
    local wanted = "task" .. normalize(name)
    for _, file in ipairs(g_resources.listDirectoryFiles(configDir .. "/cavebot_configs", false, false)) do
        local profile = tostring(file):match("([^/]+)%.cfg$")
        if profile and normalize(profile) == wanted then return profile end
    end
end

local function readProfile(profile)
    return (g_resources.readFileContents(configDir .. "/cavebot_configs/" .. profile .. ".cfg"):gsub("\r\n", "\n"))
end

-- separa a rota em acoes (blocos function inteiros) e o rodape config/extensions
local function parseRoute(text)
    local actions, tail, block = {}, {}, nil
    local inTail = false
    for line in (text .. "\n"):gmatch("(.-)\n") do
        if inTail then
            tail[#tail + 1] = line
        elseif block then
            block.lines[#block.lines + 1] = line
            if line == "]]" then block = nil end
        elseif line:find("^config:") or line:find("^extensions:") then
            inTail = true
            tail[#tail + 1] = line
        elseif line:match("%S") then
            local kind, value = line:match("^(%a+):(.*)$")
            if not kind then return nil, "linha nao reconhecida: " .. line end
            local action = { kind = kind:lower(), value = value, lines = { line } }
            if value == "[[" then block = action end
            actions[#actions + 1] = action
        end
    end
    return actions, tail
end

local function position(action)
    if not action or action.kind ~= "goto" then return nil end
    local x, y, z = action.value:match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
    if not x then return nil end
    return { x = tonumber(x), y = tonumber(y), z = tonumber(z) }
end

local function gap(a, b)
    return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

local function labelIndex(actions, label)
    for i, action in ipairs(actions) do
        if action.kind == "label" and action.value:lower() == label then return i end
    end
end

local function routeArea(profile)
    if areas[profile] then return areas[profile] end
    local actions = parseRoute(readProfile(profile))
    if not actions then return nil end
    local first, last = labelIndex(actions, "hunt"), labelIndex(actions, "voltar")
    if not first or not last then return nil end
    local area = nil
    for i = first + 1, last - 1 do
        local pos = position(actions[i])
        if pos then
            if not area then area = { x1 = pos.x, x2 = pos.x, y1 = pos.y, y2 = pos.y, z = {} } end
            area.x1, area.x2 = math.min(area.x1, pos.x), math.max(area.x2, pos.x)
            area.y1, area.y2 = math.min(area.y1, pos.y), math.max(area.y2, pos.y)
            area.z[pos.z] = true
        end
    end
    if not area then return nil end
    area.x1, area.x2 = area.x1 - AREA_MARGIN, area.x2 + AREA_MARGIN
    area.y1, area.y2 = area.y1 - AREA_MARGIN, area.y2 + AREA_MARGIN
    areas[profile] = area
    return area
end

local function near(pos, point, range)
    return pos.z == point.z and gap(pos, point) <= range
end

local function where(profile)
    local pos = player:getPosition()
    if not pos then return "?" end
    if near(pos, TOWN, 12) then return "town" end
    if near(pos, HOSPITAL, 20) then return "hospital" end
    local area = profile and routeArea(profile)
    if area and area.z[pos.z] and pos.x >= area.x1 and pos.x <= area.x2 and pos.y >= area.y1 and pos.y <= area.y2 then
        return "cave"
    end
    if gap(pos, KAMUI) <= 150 then return "kamui" end
    return "?"
end

local function append(out, lines)
    for _, line in ipairs(lines) do out[#out + 1] = line end
end

local function appendFunction(out, ...)
    out[#out + 1] = "function:[["
    append(out, { ... })
    out[#out + 1] = "]]"
end

-- copia o trecho acrescentando a conferencia depois de cada viagem por NPC
local function appendSection(out, actions, first, last, counter)
    local i, previous = first, nil
    while i <= last do
        local action = actions[i]
        if action.kind == "npcsay" then
            local stop = i
            while stop < last and (actions[stop + 1].kind == "npcsay" or actions[stop + 1].kind == "delay") do
                stop = stop + 1
            end
            local arrival = nil
            if previous then
                local j = stop + 1
                while j <= last and actions[j].kind == "goto" do
                    local pos = position(actions[j])
                    if pos and gap(pos, previous) > 40 then
                        arrival = j
                        break
                    end
                    j = j + 1
                end
            end
            local label = nil
            if arrival then
                counter.n = counter.n + 1
                label = "bpNPC" .. counter.n
                out[#out + 1] = "label:" .. label
            end
            for k = i, stop do append(out, actions[k].lines) end
            if arrival then
                local point = position(actions[arrival])
                out[#out + 1] = "delay:1500"
                appendFunction(out, "return BPRoute.arrive({x=" .. point.x .. ", y=" .. point.y .. ", z=" .. point.z
                    .. "}, \"" .. label .. "\", retries)")
                i = arrival   -- descarta waypoints gravados antes do teleporte completar
            else
                i = stop + 1
            end
        else
            append(out, action.lines)
            previous = position(action) or previous
            i = i + 1
        end
    end
end

-- monta a rota completa a partir da gravacao; devolve o texto ou nil e o motivo
function BPTask.prepare(text, name)
    local actions, tail = parseRoute((text:gsub("\r\n", "\n")))
    if not actions then return nil, tail end
    local first, hunt, back = labelIndex(actions, "inicio"), labelIndex(actions, "hunt"), labelIndex(actions, "voltar")
    if not (first and hunt and back) then return nil, "faltam os labels inicio, hunt e voltar" end
    if first ~= 1 or not (first < hunt and hunt < back) then
        return nil, "a ordem deve ser label:inicio, label:hunt, label:voltar"
    end
    local start = nil
    for i = first + 1, hunt - 1 do
        start = start or position(actions[i])
    end
    if not start or start.z ~= TOWN.z or gap(start, TOWN) > 30 then return nil, "a rota nao comeca em 1026,916,7" end
    local loopEnd = back - 1
    if actions[loopEnd].kind == "gotolabel" and actions[loopEnd].value:lower() == "hunt" then loopEnd = loopEnd - 1 end
    local huntGotos = 0
    for i = hunt + 1, loopEnd do
        if position(actions[i]) then huntGotos = huntGotos + 1 end
    end
    if huntGotos < 2 then return nil, "o trecho hunt precisa ter a volta da cave" end
    local finish = nil
    for i = #actions, back + 1, -1 do
        finish = finish or position(actions[i])
    end
    if not finish or finish.z ~= TOWN.z or gap(finish, TOWN) > 30 then return nil, "o retorno nao termina em 1026,916,7" end

    local mob = string.format("%q", name)
    local out, counter = { "label:inicio" }, { n = 0 }
    appendFunction(out, "return BPRoute.start(" .. mob .. ")")
    out[#out + 1] = "label:Hospital"
    append(out, BPBlocks.hospital)
    appendFunction(out, "if getDistanceBetween(player:getPosition(), {x=1025, y=915, z=7}) <= 10 then",
        "  gotoLabel(\"viagem\")", "end", "return true")
    out[#out + 1] = "delay:2000"
    out[#out + 1] = "gotolabel:Hospital"
    out[#out + 1] = "label:viagem"
    appendFunction(out, "return BPRoute.beforeTravel(" .. mob .. ")")
    appendSection(out, actions, first + 1, hunt - 1, counter)
    out[#out + 1] = "label:hunt"
    appendFunction(out, "TargetBot.setOn()", "return true")
    for i = hunt + 1, loopEnd do append(out, actions[i].lines) end
    append(out, BPBlocks.kamuiCheck)
    appendFunction(out, "return BPRoute.lap(" .. mob .. ")")
    out[#out + 1] = "label:voltar"
    appendFunction(out, "TargetBot.setOff()", "return true")
    appendSection(out, actions, back + 1, #actions, counter)
    if finish.x ~= TOWN.x or finish.y ~= TOWN.y then out[#out + 1] = "goto:1026,916,7" end
    appendFunction(out, "return BPRoute.finish(" .. mob .. ")")
    out[#out + 1] = "label:Kamui"
    append(out, BPBlocks.kamuiPath)
    out[#out + 1] = "delay:2000"
    out[#out + 1] = "gotolabel:inicio"
    if #tail == 0 then tail = { "config:{\"walkDelay\":10,\"ping\":100,\"useDelay\":400,\"mapClickDelay\":100}" } end
    append(out, tail)
    return table.concat(out, "\n")
end

local function ensurePrepared(profile, name)
    local raw = g_resources.readFileContents(configDir .. "/cavebot_configs/" .. profile .. ".cfg")
    if raw:find("BPRoute.", 1, true) then return true end
    local text, problem = BPTask.prepare(raw, name)
    if not text then return false, problem end
    if Bot.dev then g_resources.writeFileContents(configDir .. "/storage/bp_original_" .. profile .. ".txt", raw) end
    g_resources.writeFileContents(configDir .. "/cavebot_configs/" .. profile .. ".cfg", text .. "\n")   -- so LF: o bot nao le CR
    areas[profile] = nil
    warn("[BP task] rota " .. profile .. " preparada.")
    return true, nil, true   -- o arquivo mudou
end

-- ---------------------------------------------------------------- controle
local function say(message)
    db.message, db.alert = message, false
end

local function halt(reason)
    db.running = false
    BPTask.runState = "failed"   -- lido pela Fila diaria
    say(reason)
    db.alert = true
    warn("[BP task] " .. reason)
end

-- ritmo real: abates por tempo com o bot rodando (hunt, viagens, mortes e bless), ultimos 60 min.
-- Guardado por missao, entao Parar/Iniciar e recarregar o bot nao zeram.
local SAMPLE_MS = 60000    -- uma amostra por minuto
local SAMPLES = 60
local MIN_MS = 300000      -- so estima depois de 5 min rodando

local function pace(key)
    db.pace = db.pace or {}
    if db.pace.key ~= key then db.pace = { key = key, ms = 0, list = {} } end
    return db.pace
end

local function trackPace(entry, elapsed)
    local data = pace(entry.key)
    data.ms = data.ms + elapsed
    local last = data.list[#data.list]
    if not last or data.ms - last.ms >= SAMPLE_MS then
        data.list[#data.list + 1] = { ms = data.ms, cur = entry.data.jogo }
        while #data.list > SAMPLES + 1 do table.remove(data.list, 1) end
    end
end

-- abates por minuto e quantos minutos a conta cobre; nil enquanto nao da para estimar
local function paceRate(entry)
    local data = db.pace
    if not data or data.key ~= entry.key or not data.list[1] then return nil end
    local span, kills = data.ms - data.list[1].ms, entry.data.jogo - data.list[1].cur
    if span < MIN_MS or kills <= 0 then return nil end
    return kills / (span / 60000), math.floor(span / 60000)
end

local function startSession(entry, profile)
    db.current = { name = entry.name, profile = profile, key = entry.key, jogo = entry.data.jogo,
        alvo = entry.data.alvo, huntMs = 0 }
end

-- missoes de abate em andamento que ja tem rota gravada
local function eligible()
    local result, seen = {}, {}
    for _, entry in ipairs(active) do
        local wanted = entry.name:lower()
        if not seen[wanted] and not isDone(entry) then
            local profile = findProfile(entry.name)
            if profile then
                seen[wanted] = true
                result[#result + 1] = { entry = entry, profile = profile }
            end
        end
    end
    return result
end

-- a task escolhida na lista; no automatico, a primeira disponivel
local function nextTask()
    for _, item in ipairs(eligible()) do
        if not db.selected or item.entry.name == db.selected then return item.entry, item.profile end
    end
end

-- com uma task rodando a escolha fica travada ate Parar
local function locked()
    if db.running then return true end
    local profile = CaveBot.getCurrentProfile()
    return CaveBot.isOn() and profile ~= nil and profile:lower():sub(1, 4) == "task"
end

-- o personagem esta perto de algum waypoint da rota (mesmo andar)? Entao o inicio da rota (BPRoute.start) retoma dali,
-- como depois de reiniciar o bot dentro da cave: nao precisa voltar para Konoha.
local KNOWN_ROUTE_RANGE = 20
local function onKnownRoute(profile)
    local ok, result = pcall(function()
        local pos = player:getPosition()
        if not pos then return false end
        for _, action in ipairs(parseRoute(readProfile(profile)) or {}) do
            local point = position(action)
            if point and point.z == pos.z and gap(point, pos) <= KNOWN_ROUTE_RANGE then return true end
        end
        return false
    end)
    return ok and result == true
end

-- Iniciar (ou a Fila) fora da cidade: entre as tasks do dia (em andamento, com rota gravada), a que o personagem esta
-- fazendo e a que tem uma rota passando por onde ele esta (cave dela ou ate 20 sqm de um waypoint). Respeita a task escolhida.
local function taskHere()
    for _, item in ipairs(eligible()) do
        if not db.selected or item.entry.name == db.selected then
            if where(item.profile) == "cave" or onKnownRoute(item.profile) then return item.entry, item.profile end
        end
    end
end

-- a lista do CaveBot em memoria e a rota do BP (tem as funcoes BPRoute.*)?
local function routeLoaded()
    local list = CaveBot.actionList
    for _, child in ipairs(list and list:getChildren() or {}) do
        if tostring(child.value):find("BPRoute.", 1, true) then return true end
    end
    return false
end

local function launch(entry, profile)
    local ready, problem, changed = ensurePrepared(profile, entry.name)
    if not ready then return halt("rota " .. profile .. " invalida: " .. problem) end
    local place = where(profile)
    -- cidade, cave, hospital e Kamui o inicio da rota ja trata; fora deles, perto de qualquer waypoint da rota tambem retoma
    if place ~= "town" and place ~= "cave" and place ~= "hospital" and place ~= "kamui" and not onKnownRoute(profile) then
        return halt("personagem longe da rota e de Konoha: va ate 1026,916,7 (ou para perto da rota) e inicie novamente.")
    end
    if not db.current or db.current.key ~= entry.key then startSession(entry, profile) end
    db.running, db.state = true, "hunting"
    BPTask.runState = "running"
    travelTries = {}
    say("Executando " .. profile)
    warn("[BP task] iniciando " .. entry.name .. " (" .. entry.data.jogo .. "/" .. entry.goal .. ").")
    CaveBot.setCurrentProfile(profile)   -- escolhe o perfil e carrega o arquivo (ja preparado) do disco
    -- rota recem-preparada: trocar de perfil ja carrega o arquivo novo, sem reiniciar o bot (reiniciar fazia os macros
    -- do bot antigo darem erro). So se a lista carregada nao for a rota nova usa o caminho antigo: recarregar o bot.
    -- setCurrentProfile so marca o perfil; o CaveBot carrega o arquivo logo depois, entao espera ate 4 s antes de decidir
    -- recarregar (checar na hora sempre falhava e reiniciava o bot a toa, com erros dos macros antigos).
    if changed and not routeLoaded() then
        local waited = 0
        local function check()
            if routeLoaded() or not db.running then return end
            waited = waited + 250
            if waited < 4000 then return schedule(250, check) end
            CaveBot.setOff()
            db.running, db.resume = false, { at = now }
            BPTask.runState = nil
            say("Rota preparada. Recarregando o bot...")
            warn("[BP task] a lista do CaveBot nao trocou sozinha; recarregando o bot.")
            reload()
        end
        schedule(250, check)
    end
end

-- o passe so reconta a mochila quando a janela esta aberta ou a missao rastreada; pede a contagem
local lastAsk = -REFRESH_MS
local stall = nil

local function askBag(force)
    if not force and now - lastAsk < REFRESH_MS then return end
    local missions = readMissions()
    if not missions then return end
    for _, mission in ipairs(missions) do
        if mission.kind == "deliver" and mission.st == "prog" then
            lastAsk = now
            local bp = modules.game_battlepass and modules.game_battlepass.BattlePassRml
            if bp and type(bp.requestMisRefresh) == "function" then pcall(bp.requestMisRefresh) end
            return
        end
    end
end

local function watchLoot(entry, hunting)
    if not entry.item or not hunting or isDone(entry) then stall = nil return end
    if not stall or stall.key ~= entry.key or stall.cur ~= entry.data.jogo then
        stall = { key = entry.key, cur = entry.data.jogo, ms = 0, at = now }
        return
    end
    stall.ms = stall.ms + math.min(now - stall.at, 2000)
    stall.at = now
    if stall.ms >= STALL_MS then
        stall.ms = 0
        say("Nenhum " .. entry.item .. " contado em 20 min: confira o loot.")
        db.alert = true
        warn("[BP task] " .. db.message)
        pcall(playSound, "/sounds/alarm.ogg")
    end
end

function BPTask.isRunning()
    return db.running == true
end

-- item da entrega em andamento -> ID (usado pelas categorias de loot: na task so o item pedido e pego)
local TASK_ITEM_ID = {
    ["elite anbu mask"] = 3339, ["asa de morcego"] = 5894, ["nukenin talisma"] = 9635, ["nukenin talisman"] = 9635,
    ["anbu armor"] = 3281, ["kamon eye"] = 5898, ["dual slayer"] = 792, ["dual slayer eletric"] = 793,
    ["kimimaro tunic"] = 8021, ["dark leg"] = 7386,
}

-- nome do item da task em andamento (nil se for task de abate) e o ID dele (nil se ainda nao esta na tabela)
function BPTask.currentItem()
    if not db.running or not db.current then return nil end
    for _, entry in ipairs(active) do
        if entry.key == db.current.key then
            return entry.item, entry.item and TASK_ITEM_ID[itemKey(entry.item)] or nil
        end
    end
end

-- entre uma task e a proxima o BP desliga o CaveBot por uns segundos (ao terminar na cidade) e depois inicia a seguinte
-- ou conclui: a Fila diaria nao pode ler isso como parada manual
function BPTask.betweenTasks()
    return db.running == true and db.state == "idle"
end

-- reiniciou o bot no meio de um Iniciar (a rota foi preparada): o proprio BP retoma sozinho em instantes
function BPTask.pendingResume()
    return db.resume ~= nil
end

-- o CaveBot ja esta numa rota TASK (ex.: reiniciou o bot dentro da cave) mas o BP nao esta supervisionando?
function BPTask.routeIsOn()
    local profile = CaveBot.getCurrentProfile()
    return CaveBot.isOn() and profile ~= nil and profile:lower():sub(1, 4) == "task"
end

-- assume a rota que ja esta rodando como sessao do BP (usado pela Fila diaria): segue de onde estava, sem voltar a Konoha
function BPTask.adoptRoute()
    if db.running then return true end
    if not BPTask.routeIsOn() or not refresh() then return false end
    local profile = CaveBot.getCurrentProfile()
    for _, item in ipairs(eligible()) do
        if item.profile == profile then
            if not db.current or db.current.key ~= item.entry.key then startSession(item.entry, profile) end
            db.running, db.state = true, "hunting"
            BPTask.runState = "running"
            say("Continuando " .. profile .. " (assumida pela fila).")
            warn("[BP task] continuando " .. item.entry.name .. " (" .. item.entry.data.jogo .. "/" .. item.entry.goal .. ").")
            return true
        end
    end
    return false
end

-- Multi-cliente: progresso da task que esta sendo feita agora (nome, quanto o passe marca, meta)
function BPTask.currentProgress()
    -- so enquanto esta de fato fazendo a task: caçando com o CaveBot ligado e a task ainda nao concluida pelo passe
    if not db.running or not db.current or db.state ~= "hunting" or CaveBot.isOff() then return nil end
    local entry = findEntry(db.current.name)
    if not entry or entry.st ~= "prog" or entry.data.jogo >= entry.goal then return nil end
    return entry.name, entry.data.jogo, entry.goal
end

-- pode comecar daqui? cidade / hospital / Kamui, ou dentro da cave (ou da rota) de uma das tasks do dia
function BPTask.canStartHere()
    if where(nil) ~= "?" then return true end
    refresh()
    return taskHere() ~= nil
end

function BPTask.start()
    askBag(true)
    if locked() then
        if BPTask.queued and BPTask.adoptRoute() then return end   -- Fila diaria com a rota ja rodando: continua dela
        BPTask.runState = "failed"
        return say("Clique em Parar antes de iniciar outra task.")
    end
    if not refresh() then
        BPTask.runState = "failed"
        return say("Missoes ainda nao carregadas.")
    end
    db.current = nil
    local entry, profile
    if where(nil) == "?" then entry, profile = taskHere() end   -- dentro de uma cave: continua a task dela
    if not entry then entry, profile = nextTask() end
    if not entry then
        db.running = false
        BPTask.runState = "done"   -- nada a fazer
        if db.selected then return say(db.selected .. " nao esta disponivel.") end
        return say("Nenhuma task em andamento com rota gravada.")
    end
    launch(entry, profile)
end

function BPTask.stop()
    BPTask.runState = "stopped"
    db.running = false
    db.resume = nil
    CaveBot.setOff()
    say("Parado.")
end

BPRoute = {}

-- Perdido no meio da rota (ex.: escapou de um cerco de monstros com uma fuga e nao esta onde a rota espera): em vez de
-- desligar o CaveBot e alarmar no meio dos monstros (e morrer parado), liga o TargetBot para se defender e recomeca da
-- deteccao de local (label inicio). Ate 3 tentativas em 10 min; fora de Konoha. Depois disso desliga como antes, mas
-- com o TargetBot ligado para o personagem nao ficar apanhando sem reagir.
local recoveries = {}
local RECOVER_MAX, RECOVER_WINDOW = 3, 600000

local function tryRecover(reason, tag)
    local fresh = {}
    for _, at in ipairs(recoveries) do
        if now - at < RECOVER_WINDOW then fresh[#fresh + 1] = at end
    end
    recoveries = fresh
    local pos = player:getPosition()
    local safe = isInPz() or (pos and near(pos, TOWN, 12))
    if not safe and #recoveries < RECOVER_MAX then
        recoveries[#recoveries + 1] = now
        warn("[" .. tag .. "] " .. reason .. " Tentando se reencontrar na rota (" .. #recoveries .. "/" .. RECOVER_MAX .. ").")
        TargetBot.setOn()
        CaveBot.resetWalking()
        CaveBot.gotoLabel("inicio")
        return true
    end
    if not safe then TargetBot.setOn() end
    return false
end

local function routeFail(reason)
    if tryRecover(reason, "BP task") then return true end
    halt(reason .. " CaveBot desligado.")
    pcall(playSound, "/sounds/alarm.ogg")
    CaveBot.setOff()
    return "retry"
end

-- itens ja na mochila esperando o clique em Entregar
local function toDeliver(entry)
    return entry and entry.item and entry.st == "prog" and entry.bag > 0 and entry.delivered + entry.bag >= entry.goal
end

function BPRoute.finish(name)
    if FilaDiaria and FilaDiaria.skipping() then FilaDiaria.skipArrived() end   -- passo pulado: terminou aqui
    local status, entry, by = BPTask.status(name)
    if toDeliver(entry) then
        warn("[BP task] " .. entry.item .. " completo na mochila: clique em Entregar no Battle Pass.")
    end
    if entry then log(entry) end
    warn("[BP task] " .. name .. " finalizada na cidade" .. (by and (" (" .. by .. ")") or "") .. ".")
    TargetBot.setOn()
    CaveBot.setOff()
    if db.running then
        db.state = "idle"
        nextStartAt = now + 3000
        say(name .. " finalizada.")
    end
    return true
end

-- Qualquer waypoint (goto) da rota inteira conta como local conhecido: ida, cave, volta, hospital,
-- Kamui, descanso... Retoma a rota a partir do waypoint mais proximo, no mesmo andar.
local RESUME_RANGE = 20

local function resumeAtNearest(pos)
    local list = CaveBot.actionList
    local children = list and list:getChildren() or {}
    local best, bestDistance = nil, RESUME_RANGE + 1
    for index, child in ipairs(children) do
        if child.action == "goto" then
            local x, y, z = tostring(child.value):match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
            if x and tonumber(z) == pos.z then
                local distance = math.max(math.abs(tonumber(x) - pos.x), math.abs(tonumber(y) - pos.y))
                if distance < bestDistance then best, bestDistance = index, distance end
            end
        end
    end
    if not best or not children[best - 1] then return false end
    -- o CaveBot avanca uma linha depois desta acao: foca a anterior para executar esse waypoint em seguida
    list:focusChild(children[best - 1])
    return true
end

-- Ao reiniciar o bot a posicao ou o perfil podem demorar a carregar: so desliga depois de START_WAIT.
local startWait, START_WAIT = nil, 10000

function BPRoute.start(name)
    travelTries = {}
    local status = BPTask.status(name)
    if status == "loading" then
        CaveBot.delay(500)
        return "retry"
    end
    local place = where(findProfile(name))
    if place ~= "?" then startWait = nil end
    if place == "kamui" then CaveBot.gotoLabel("Kamui") return true end
    -- na cave sempre entra no loop: o fim da volta decide continuar ou voltar
    if place == "cave" then CaveBot.gotoLabel("hunt") return true end
    if place == "hospital" then CaveBot.gotoLabel("Hospital") return true end
    if place == "town" then
        if status ~= "running" then return BPRoute.finish(name) end
        CaveBot.gotoLabel("viagem")
        return true
    end
    local at = player:getPosition()
    if at and resumeAtNearest(at) then
        startWait = nil
        return true
    end
    startWait = startWait or now
    if now - startWait < START_WAIT then
        CaveBot.delay(500)
        return "retry"
    end
    startWait = nil
    return routeFail("personagem fora dos locais conhecidos da rota" ..
        (at and (" (" .. at.x .. "," .. at.y .. "," .. at.z .. ")") or "") .. ".")
end

function BPRoute.beforeTravel(name)
    if BPTask.status(name) ~= "running" then return BPRoute.finish(name) end
    return true
end

function BPRoute.arrive(point, label, retries)
    if near(player:getPosition(), point, 10) then
        travelTries[label] = 0
        return true
    end
    if retries < 6 then
        CaveBot.delay(500)
        return "retry"
    end
    travelTries[label] = (travelTries[label] or 0) + 1
    if travelTries[label] >= 3 then return routeFail("a viagem pelo NPC falhou 3 vezes.") end
    CaveBot.gotoLabel(label)
    return true
end

function BPRoute.lap(name)
    if where(findProfile(name)) ~= "cave" then
        CaveBot.gotoLabel("inicio")
        return true
    end
    local status = BPTask.status(name)
    if status == "done" or status == "none" then
        warn("[BP task] " .. name .. " concluida: voltando para a cidade.")
        say("Task concluida, voltando para a cidade.")
        CaveBot.gotoLabel("voltar")
    else
        CaveBot.gotoLabel("hunt")
    end
    return true
end

-- ---------------------------------------------------------------- contagem
macro(100, function()
    local target = g_game.getAttackingCreature()
    if target and target:isMonster() then engaged[target:getId()] = now end
end)

local function death(creature)
    if not creature or not creature:isMonster() then return end
    local id = creature:getId()
    if counted[id] then return end
    local name = creature:getName():lower()
    for _, entry in ipairs(active) do
        if not entry.item and entry.st == "prog" and entry.name:lower() == name then
            counted[id] = now
            entry.data.tela = entry.data.tela + 1
            local target = g_game.getAttackingCreature()
            if engaged[id] or (target and target:getId() == id) then
                entry.data.alvo = entry.data.alvo + 1
            end
            return
        end
    end
end

onCreatureHealthPercentChange(function(creature, percent)
    if percent <= 0 then death(creature) end
end)

onCreatureDisappear(function(creature)
    local hp = creature:getHealthPercent()
    if hp and hp <= 0 then death(creature) end
end)

-- ---------------------------------------------------------------- interface
local function duration(minutes)
    minutes = math.ceil(minutes)
    if minutes < 60 then return minutes .. " min" end
    local hours = math.floor(minutes / 60)
    if hours < 48 then return string.format("%dh %02dmin", hours, minutes % 60) end
    return string.format("%d dias %dh", math.floor(hours / 24), hours % 24)
end

-- missao mostrada no painel: a que esta rodando, a escolhida ou a proxima
local function shownEntry()
    local name = (db.running and db.current and db.current.name) or db.selected
        or (db.current and db.current.name)
    local entry = name and findEntry(name)
    if entry then return entry end
    return nextTask() or active[1]
end

local function paint(widget, text, color)
    widget:setText(text)
    widget:setColor(color)
end

local function taskRows()
    local missions = readMissions()
    if not missions then return { { "Missoes ainda nao carregadas.", COLORS.gray } } end
    local states = { taken = { "outro personagem", COLORS.orange }, locked = { "bloqueada", COLORS.red },
        nopass = { "exige o passe", COLORS.red }, ready = { "resgatar premio", COLORS.blue } }
    local rows = {}
    for _, mission in ipairs(missions) do
        local name, item = monsterName(mission)
        local bag = item and (tonumber(mission.bag) or 0) or 0
        local have = (tonumber(mission.cur) or 0) + bag
        local deliverNow = item and tostring(mission.st) == "prog" and bag > 0 and have >= (tonumber(mission.goal) or 0)
        if item and not name and tostring(mission.st) ~= "done" then
            rows[#rows + 1] = { "entrega sem cave: " .. item, COLORS.red }
        end
        -- ja concluidas e resgatadas nao aparecem, para a lista nao crescer com o tempo
        if name and tostring(mission.st) ~= "done" then
            local state = states[tostring(mission.st)]
            if deliverNow then state = { "clique em ENTREGAR", COLORS.blue } end
            if not state then
                local profile = findProfile(name)
                state = profile and { "rota pronta", COLORS.green } or { "gravar " .. expectedProfile(name), COLORS.yellow }
            end
            rows[#rows + 1] = { (item or name) .. "  " .. (item and have or tostring(mission.cur)) .. "/" .. tostring(mission.goal)
                .. (bag > 0 and (" (" .. bag .. " na bag)") or "") .. "  -  " .. state[1],
                state[2] }
        end
    end
    if #rows == 0 then rows[1] = { "Nenhuma missao pendente.", COLORS.gray } end
    if #rows > ROWS then
        local hidden = #rows - ROWS + 1
        while #rows >= ROWS do table.remove(rows) end
        rows[ROWS] = { "e mais " .. hidden .. " missoes", COLORS.gray }
    end
    return rows
end

-- lista suspensa: so tasks em andamento que ja tem cavebot
local function fillList(list)
    local names = { AUTO }
    for _, item in ipairs(eligible()) do names[#names + 1] = item.entry.name end
    -- enquanto roda, a escolha continua visivel mesmo que a task ja tenha terminado
    if db.selected then
        local present = false
        for _, name in ipairs(names) do present = present or name == db.selected end
        if not present then
            if db.running then names[#names + 1] = db.selected
            elseif readMissions() then db.selected = nil end
        end
    end
    local key = table.concat(names, "|")
    local wanted = db.selected or AUTO
    fillingList = true
    if key ~= listKey then
        listKey = key
        list:clearOptions()
        for _, name in ipairs(names) do list:addOption(name) end
    end
    list:setCurrentOption(wanted, true)
    fillingList = false
    list:setEnabled(not locked())
end

local function update()
    if not window or not window.taskList then return end   -- janela do bot antigo, destruida no reload
    local panel = window
    fillList(panel.taskList)
    local entry = shownEntry()
    paint(panel.status, (db.running and "LIGADO" or "DESLIGADO") .. "  -  " .. (db.message or "pronto para iniciar."),
        db.alert and COLORS.red or (db.running and COLORS.green or COLORS.gray))
    if entry then
        local cur, goal = entry.data.jogo, entry.goal
        local what = entry.item and "Itens" or "Mobs mortos"
        paint(panel.progress, (entry.item and (entry.item .. " (" .. entry.name .. ")") or entry.name) .. ":  " .. cur .. " / " .. goal .. "  ("
            .. (goal > 0 and math.floor(cur * 1000 / goal) / 10 or 0) .. "%)", COLORS.white)
        local session = db.current
        local kills = nil
        if session and session.key == entry.key then
            kills = math.max(cur - session.jogo, entry.data.alvo - session.alvo, 0)
        end
        local rate, covered = paceRate(entry)
        paint(panel.kills, what .. " nesta sessao: " .. (kills or "-"), COLORS.blue)
        paint(panel.rate, (entry.item and "Itens" or "Mobs") .. " por minuto: " .. (rate and (string.format("%.1f", rate) .. "  (ultimos " .. covered .. " min)") or "calculando (5 min)..."), COLORS.yellow)
        if isDone(entry) then
            paint(panel.eta, toDeliver(entry) and "Completo: clique em ENTREGAR no passe"
                or "Tempo estimado: concluida", COLORS.green)
        else
            paint(panel.eta, "Tempo estimado: " .. (rate and duration((goal - cur) / rate) or "calculando..."), COLORS.purple)
        end
    else
        paint(panel.progress, "Nenhuma task em andamento", COLORS.gray)
        paint(panel.kills, "Mobs mortos nesta sessao: -", COLORS.gray)
        paint(panel.rate, "Mobs por minuto: -", COLORS.gray)
        paint(panel.eta, "Tempo estimado: -", COLORS.gray)
    end
    local rows = taskRows()
    for i = 1, ROWS do
        local row = rows[i]
        paint(panel["row" .. i], row and row[1] or "", row and row[2] or COLORS.gray)
    end
end

local function label(id, extra)
    return "\n  Label\n    id: " .. id .. "\n    anchors.top: prev.bottom\n    anchors.left: parent.left\n"
        .. "    anchors.right: parent.right\n    text-align: center\n" .. (extra or "    margin-top: 5\n")
end

local function separator(id)
    return "\n  HorizontalSeparator\n    id: " .. id .. "\n    anchors.top: prev.bottom\n"
        .. "    anchors.left: parent.left\n    anchors.right: parent.right\n    margin-top: 10\n"
end

local function buildWindow()
    local layout = [[
UIWindow
  size: 420 440
  padding: 14
  background-color: #00000066
  border-width: 1
  border-color: #C9A227
  draggable: true
  focusable: true
  anchors.centerIn: parent

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    text: BATTLE PASS - TASKS
    font: sans-bold-16px
    color: #FFD75E
]]
    layout = layout .. label("status", "    margin-top: 8\n") .. separator("lineTop")
    layout = layout .. [[

  ComboBox
    id: taskList
    anchors.top: prev.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-top: 10
    width: 230
]]
    layout = layout .. label("progress", "    margin-top: 10\n    font: verdana-11px-rounded\n")
        .. label("kills") .. label("rate") .. label("eta") .. separator("lineMiddle")
    layout = layout .. label("listTitle", "    margin-top: 8\n    color: #FFD75E\n    text: MISSOES DE ABATE E ENTREGA\n")
    for i = 1, ROWS do
        layout = layout .. label("row" .. i, "    margin-top: 3\n")
    end
    layout = layout .. [[

  Button
    id: identifyButton
    text: Identificar tasks
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    width: 130

  Button
    id: startButton
    text: Iniciar
    anchors.left: prev.right
    anchors.bottom: parent.bottom
    margin-left: 8
    width: 88
    image-color: #2FBF4A
    color: #FFFFFF

  Button
    id: stopButton
    text: Parar
    anchors.left: prev.right
    anchors.bottom: parent.bottom
    margin-left: 8
    width: 88
    image-color: #D93A3A
    color: #FFFFFF

  Button
    id: closeButton
    text: Fechar
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    width: 62
]]
    local ui = setupUI(layout, g_ui.getRootWidget())
    ui.taskList.onOptionChange = function(widget, text)
        if fillingList then return end
        if not locked() then
            if text == AUTO then db.selected = nil else db.selected = text end
            db.current = nil
            say(db.selected and (db.selected .. " selecionada.") or "modo automatico.")
        end
        update()
    end
    ui.identifyButton.onClick = function()
        areas, listKey = {}, nil
        askBag(true)
        local ok = refresh()
        if not locked() then say(ok and "tasks identificadas." or "abra a aba Missoes do Battle Pass.") end
        update()
    end
    ui.startButton.onClick = function() BPTask.start() update() end
    ui.stopButton.onClick = function() BPTask.stop() update() end
    ui.closeButton.onClick = function() db.windowOpen = false ui:hide() end
    ui:hide()
    if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(ui, true) end
    if BotPanelSkin then BotPanelSkin.register(ui, 40) end   -- fundo ajustavel em DESIGN DO BOT > Mais ajustes
    return ui
end

window = buildWindow()
-- volta para onde o usuario deixou
if db.windowPos then
    window:breakAnchors()
    window:setPosition(db.windowPos)
end
-- reabre se estava aberta (Iniciar recarrega o bot ao preparar a rota)
if db.windowOpen then
    window:show()
    window:raise()
end

macro(500, function()
    if window and window:isVisible() then db.windowPos = { x = window:getX(), y = window:getY() } end
end)

UI.Button("BATTLE PASS TASKS", function()
    db.windowOpen = true
    refresh()
    window:show()
    window:raise()
    window:focus()
    update()
end)

-- usado pela Fila diaria: abre ou fecha este painel
function BPTask.showPanel(on)
    if on then
        db.windowOpen = true
        refresh()
        window:show()
        window:raise()
        update()
    else
        db.windowOpen = false
        window:hide()
    end
end

-- acompanha o progresso e encadeia as tasks enquanto o sistema estiver ligado
macro(1000, function()
    local elapsed = math.min(now - lastTick, 2000)
    lastTick = now
    local loaded = refresh()
    for id, at in pairs(engaged) do
        if now - at > 60000 then engaged[id] = nil end
    end
    for id, at in pairs(counted) do
        if now - at > 60000 then counted[id] = nil end
    end

    -- Iniciar interrompido pelo recarregamento apos preparar a rota
    if db.resume and loaded then
        local pending = db.resume
        db.resume = nil
        if math.abs(now - pending.at) < 60000 then BPTask.start() end
    end

    if db.running and db.current then
        local session = db.current
        local fresh = findEntry(session.name)
        if fresh then trackPace(fresh, elapsed) end
        askBag()
        if fresh then watchLoot(fresh, db.state == "hunting" and CaveBot.isOn() and where(session.profile) == "cave") end
        if fresh and fresh.key ~= session.key then
            startSession(fresh, session.profile)   -- missao reiniciou
            session = db.current
        end
        if db.state == "hunting" then
            if CaveBot.isOff() then
                halt("CaveBot desligado fora do sistema.")
            elseif CaveBot.getCurrentProfile() ~= session.profile
                and not tostring(CaveBot.getCurrentProfile()):find("^HOSPITAL_") then
                halt("perfil do CaveBot foi trocado.")
            elseif where(session.profile) == "cave" then
                session.huntMs = session.huntMs + elapsed
            end
        elseif db.state == "idle" then
            if CaveBot.isOn() then
                halt("outro CaveBot foi ligado.")
            elseif db.selected then
                db.running = false
                BPTask.runState = "done"
                say(session.name .. " concluida.")
            elseif loaded and now >= nextStartAt then
                local entry, profile = nextTask()
                if entry then
                    launch(entry, profile)
                elseif BPTask.queued then   -- na Fila diaria: acabaram as tasks com rota, passo concluido
                    db.running = false
                    BPTask.runState = "done"
                    say("Tasks do passe concluidas.")
                else
                    say("Aguardando uma nova task com rota.")
                end
            end
        end
    end

    if window and window:isVisible() then update() end
end)
