-- Fila diaria: uma lista de passos que o bot executa em sequencia, um depois do outro.
-- Passos: Auto Hagoromo, Auto Dungeons e Auto Task Battle Pass e Auto Task Zoltan (uma task por passo).
-- So inicia quando voce clica em Iniciar fila e nao se repete. Cada passo tem regras: Summons e Looting
-- (manter / ligar / desligar) e, no Hagoromo e no Battle Pass, "Parar apos 3 mortes" (pula o passo).
-- Passo que falha (alarme do proprio sistema ou 3 mortes com a regra marcada) e pulado; parar na mao interrompe a fila.
-- Se o sistema do passo ja estiver rodando quando a vez dele chega, a fila assume e segue sem reiniciar.
-- Ao terminar ou parar, Summons, Looting e o limite de mortes voltam ao que estavam antes de Iniciar.
-- O nome do arquivo carrega depois do zz_CaveHagoromo.lua e antes do zz_Design.lua (o botao fica na aba Macros).
setDefaultTab("Macros")

storage.filaDiaria = storage.filaDiaria or {}
local fila = storage.filaDiaria
fila.steps = fila.steps or {}
fila.results = fila.results or {}

-- passos de versoes antigas que nao existem mais (Parar no DP) saem da lista
do
    local kept = {}
    for _, step in ipairs(fila.steps) do
        if step.type ~= "dp" then kept[#kept + 1] = step end
    end
    fila.steps = kept
    fila.endAtDp = nil
    for _, step in ipairs(fila.steps) do      -- rota renomeada: a _2 virou a principal
        if step.profile == "FARMTsuyoiKyojin_2" then step.profile = "FARMTsuyoiKyojin" end
    end
end

local accent = corText or "#F072DC"
local TOWN = { x = 1026, y = 916, z = 7 }
local TOWN_NEAR = 5            -- distancia do DP para dar a chegada por cumprida
local TOWN_TIMEOUT = 120000    -- ms para chegar ao DP antes de desistir
local WALK_FAILS = 5            -- pedidos seguidos sem nenhum caminho possivel: desiste (nao fica 2 min tentando)
local WALK_EVERY = 1500        -- ms entre pedidos de caminhada ao DP
local GAP_MS = 2000            -- pausa entre um passo e o seguinte
local UPDATE_TIMEOUT = 20000      -- ms esperando a janela do !dungeon
local CLEAN_TIMEOUT = 5 * 60000   -- ms: limpeza de bags que nao terminou e parada
local SKIP_TIMEOUT = 20 * 60000   -- ms: passo pulado que nao terminou de voltar em 20 min e parado na marra
local EXIT_EVERY = 8000            -- ms entre tentativas da saida rapida da cave ao pular
local OFF_TICKS = 6            -- ticks de 500 ms com o CaveBot desligado sem motivo = parado na mao
local MAX_DEATHS = 3
local HOME_TIMEOUT = 20 * 60000    -- ms para voltar ao DP pelo caminho da rota
local HOME_NEAR = 15               -- distancia do DP para dar a volta por cumprida
local HOME_RANGE = 25              -- waypoint mais longe que isso: a rota nao e a do local atual
local RESET_TIMES = { { 0, 0 }, { 22, 5 } }   -- horarios em que as tasks do Hagoromo reiniciam (relogio do PC)
local ZOLTAN_DONE_S = 8 * 3600     -- task do Zoltan feita: a proxima so 8 h depois

-- paleta do painel de Combo
local GREEN, YELLOW, RED, ORANGE, GRAY, WHITE, CYAN = "#7EE08A", "#FFCA70", "#FF6B6B", "#FFCA70", "#9A9A9A", "#FFFFFF", "#00FFFF"

local TYPES = {
    hagoromo = { name = "Auto Hagoromo", town = false, deaths = true },
    dungeons = { name = "Auto Dungeons", town = true, deaths = false },
    bp = { name = "Auto Task Battle Pass", town = false, deaths = true },
    farm = { name = "Rota de Farm", town = true, deaths = true },
    zoltan = { name = "Auto Task Zoltan", town = false, deaths = true },
    bijuu = { name = "Auto Selar Bijuu", town = true, deaths = false },
}

-- ordem: o passo da bijuu fica sempre por ultimo, so com rotas de farm depois dele (a bijuu espera ate 3 h parado no DP)
local function orderOk(list)
    local seen = false
    for _, step in ipairs(list) do
        if step.type == "bijuu" then seen = true
        elseif seen and step.type ~= "farm" then return false end
    end
    return true
end

local function bijuuIndex(list)
    for index, step in ipairs(list) do
        if step.type == "bijuu" then return index end
    end
end

-- onde entra um passo novo: bijuu antes das rotas de farm do fim; os outros antes da bijuu; farm no fim
local function insertPosition(kind)
    local list = fila.steps
    if kind == "bijuu" then
        local at = #list + 1
        while at > 1 and list[at - 1].type == "farm" do at = at - 1 end
        return at
    end
    if kind == "farm" then return #list + 1 end
    return bijuuIndex(list) or (#list + 1)
end

-- liga cada passo ao sistema que ele usa. state: running / done / failed / stopped (nil = nao iniciou).
-- active: o sistema ja esta rodando agora (a fila assume em vez de reiniciar).
-- rotas de farm: arquivos FARM*.cfg em cavebot_configs (o nome do perfil e o nome do arquivo sem .cfg)
local function farmProfiles()
    local list = {}
    local ok, files = pcall(g_resources.listDirectoryFiles, configDir .. "/cavebot_configs", false, false)
    for _, file in ipairs(ok and type(files) == "table" and files or {}) do
        local name = tostring(file):match("^(FARM.+)%.cfg$")
        if name then list[#list + 1] = name end
    end
    table.sort(list)
    return list
end

local function profileExists(name)
    return name ~= nil and g_resources.fileExists(configDir .. "/cavebot_configs/" .. name .. ".cfg")
end

local ADAPTER = {
    zoltan = {
        ready = function() return ZoltanTask ~= nil and ZoltanTask.start ~= nil end,
        active = function() return ZoltanTask.isRunning() end,
        adopt = function() ZoltanTask.adopt() end,
        start = function() ZoltanTask.start(true) end,     -- pela fila: sempre uma task
        stop = function() ZoltanTask.stop() end,
        expectOff = function() return ZoltanTask.isRunning() end,   -- o Zoltan desliga o CaveBot no NPC e entre as rotas
        state = function() return ZoltanTask.state() end,
        note = function() return ZoltanTask.why and ZoltanTask.why() or nil end,
    },
    hagoromo = {
        ready = function() return HagoromoAuto ~= nil and HagoromoAuto.start ~= nil end,
        active = function() return HagoromoAuto.isRunning and HagoromoAuto.isRunning() end,
        adopt = function() HagoromoAuto.runState = "running" end,
        start = function() HagoromoAuto.start() end,
        stop = function() HagoromoAuto.stop() end,
        state = function() return HagoromoAuto.runState end,
        ownDeaths = true,        -- o proprio Hagoromo conta as mortes e compra a bless
    },
    dungeons = {
        ready = function() return AutoDungeon ~= nil and AutoDungeon.start_button ~= nil end,
        active = function() return AutoDungeon.isActive and AutoDungeon.isActive() end,
        adopt = function() AutoDungeon.resume() end,
        resume = function() return AutoDungeon.resumeNearest and AutoDungeon.resumeNearest() end,   -- CaveBot desligado, mas na rota
        start = function() AutoDungeon.state = nil AutoDungeon.start_button() end,
        stop = function() AutoDungeon.stop() end,
        state = function() return AutoDungeon.state end,
    },
    bp = {
        ready = function() return BPTask ~= nil and BPTask.start ~= nil end,
        active = function()
            return (BPTask.isRunning and BPTask.isRunning()) or (BPTask.pendingResume and BPTask.pendingResume())
                or (BPTask.routeIsOn and BPTask.routeIsOn())
        end,
        adopt = function()
            BPTask.queued, BPTask.runState = true, "running"
            if BPTask.adoptRoute then BPTask.adoptRoute() end   -- rota TASK ja ligada sem o BP supervisionando: assume a sessao
        end,
        start = function() BPTask.queued, BPTask.runState = true, nil BPTask.start() end,
        stop = function() BPTask.stop() end,
        expectOff = function() return BPTask.betweenTasks and BPTask.betweenTasks() end,   -- CaveBot desligado entre as tasks e normal
        state = function()
            -- a rota ja estava ligada e o passe ainda nao tinha carregado as missoes: tenta assumir de novo a cada ciclo
            if BPTask.routeIsOn and BPTask.routeIsOn() and not (BPTask.isRunning and BPTask.isRunning())
                and BPTask.runState ~= "done" and BPTask.runState ~= "failed" and BPTask.runState ~= "stopped" then
                pcall(BPTask.adoptRoute)
            end
            return BPTask.runState
        end,
    },
    bijuu = {
        ready = function() return BijuuSelo ~= nil and BijuuSelo.ready() end,
        problem = function() return BijuuSelo and BijuuSelo.problem() or "sistema nao encontrado" end,
        active = function() return BijuuSelo.isRunning() end,
        adopt = function() end,
        start = function() BijuuSelo.start() end,
        stop = function() BijuuSelo.stop() end,
        expectOff = function() return BijuuSelo.isRunning() end,   -- o proprio sistema liga e desliga o CaveBot
        state = function() return BijuuSelo.state() end,
        note = function() return BijuuSelo.note() end,
    },
    farm = {
        ready = function(step) return CaveBot ~= nil and profileExists(step.profile) end,
        problem = function(step) return step.profile and "rota nao encontrada" or "escolha a rota em Regras" end,
        active = function(step) return step.profile ~= nil and not CaveBot.isOff() and tostring(CaveBot.getCurrentProfile() or "") == step.profile end,
        adopt = function() end,
        start = function(step)
            TargetBot.setOn()
            CaveBot.setCurrentProfile(step.profile)
            CaveBot.gotoLabel("inicio")
            CaveBot.setOn()      -- o passo anterior (Dungeons, Zoltan...) pode ter deixado o CaveBot desligado
        end,
        stop = function() CaveBot.setOff() TargetBot.setOff() end,
        -- farma ate voce parar (o ultimo passo da fila); so falha se a entrada da cave exige um elo que o personagem nao tem
        state = function(step)
            if FarmRoute and FarmRoute.blockedBy and FarmRoute.blockedBy(step.profile) then return "failed" end
            return "running"
        end,
        note = function(step)
            return FarmRoute and FarmRoute.blockedBy and FarmRoute.blockedBy(step.profile) and FarmRoute.blockedWhy() or nil
        end,
    },
}

local function trace(text) end
trace("arquivo carregado")

local rowWidgets = {}
local update, rebuild, openAdd, clearHover

-- abre o painel do sistema do passo e fecha o dos outros (o painel da propria fila o usuario fecha como quiser)
local function showStepPanel(kind)
    local owners = { hagoromo = HagoromoAuto, dungeons = AutoDungeon, bp = BPTask, zoltan = ZoltanTask, bijuu = BijuuSelo }
    for name, api in pairs(owners) do
        if type(api) == "table" and api.showPanel then
            local ok, err = pcall(api.showPanel, name == kind)
            if not ok then trace("painel " .. name .. ": " .. tostring(err)) end
        end
    end
end

local function setQueued(on)
    if BPTask then BPTask.queued = on end
end

-- ---------------------------------------------------------------- regras
local CYCLE = { keep = "on", on = "off", off = "keep" }
local WORD = { keep = "manter", on = "ligar", off = "desligar" }

local function newStep(kind)
    local step = { type = kind, summons = "keep", loot = "keep", deaths = false, cleanBags = false }
    if kind == "farm" then step.profile = farmProfiles()[1] end
    return step
end

local function applyRules(step)
    if step.summons ~= "keep" and SummonsSwitch then SummonsSwitch.set(step.summons == "on") end
    if step.loot ~= "keep" and LootingSwitch then LootingSwitch.set(step.loot == "on") end
    trace("regras do passo " .. tostring(fila.index) .. ": summons=" .. tostring(step.summons) .. " looting=" .. tostring(step.loot)
        .. " | agora summons=" .. tostring(SummonsSwitch and SummonsSwitch.isOn()) .. " looting=" .. tostring(LootingSwitch and LootingSwitch.isOn()))
    if step.type == "hagoromo" then storage.hagoromoLimite = step.deaths == true end
end

-- mudou uma regra do passo que esta rodando agora: vale na hora (so a regra alterada; "manter" nao mexe em nada)
local run = {}                 -- andamento (nao salvo): phase = town | start | run | gap
local function applyRuleNow(step, rule)
    if not fila.running or fila.steps[fila.index] ~= step then return end
    if not run.phase or run.phase == "gap" or run.skipping then return end
    if rule == "summons" and step.summons ~= "keep" and SummonsSwitch then SummonsSwitch.set(step.summons == "on")
    elseif rule == "loot" and step.loot ~= "keep" and LootingSwitch then LootingSwitch.set(step.loot == "on")
    elseif rule == "deaths" and step.type == "hagoromo" then storage.hagoromoLimite = step.deaths == true end
    trace("regra alterada com o passo rodando: " .. rule .. " (summons=" .. tostring(step.summons) .. " looting=" .. tostring(step.loot)
        .. " mortes=" .. tostring(step.deaths) .. ")")
end

local function takeSnapshot()
    -- "x and y or nil" perdia o valor false (desligado): guarda sempre o estado real
    local snap = { limite = storage.hagoromoLimite == true }
    if SummonsSwitch then snap.summons = SummonsSwitch.isOn() end
    if LootingSwitch then snap.loot = LootingSwitch.isOn() end
    fila.snap = snap
end

local function restore()
    local snap = fila.snap
    fila.snap = nil
    if not snap then return end
    if snap.summons ~= nil and SummonsSwitch then SummonsSwitch.set(snap.summons) end
    if snap.loot ~= nil and LootingSwitch then LootingSwitch.set(snap.loot) end
    storage.hagoromoLimite = snap.limite == true
end

local function summary(step)
    local parts = {}
    if step.type == "farm" then parts[#parts + 1] = step.profile or "escolha a rota" end
    if step.summons ~= "keep" then parts[#parts + 1] = "Summons " .. WORD[step.summons] end
    if step.loot ~= "keep" then parts[#parts + 1] = "Looting " .. WORD[step.loot] end
    if TYPES[step.type].deaths and step.deaths then parts[#parts + 1] = MAX_DEATHS .. " mortes" end
    if step.type == "dungeons" and step.cleanBags then parts[#parts + 1] = "limpar bags no fim" end
    return #parts > 0 and table.concat(parts, " | ") or "sem regras extras"
end

-- ---------------------------------------------------------------- mortes (passos sem contador proprio)
local deathShown = false
local function deathScreen()
    local ok, result = pcall(function()
        local module = modules.game_playerdeath
        return type(module) == "table" and module.deathWindow ~= nil
    end)
    return ok and result == true
end

-- ---------------------------------------------------------------- fila
local function setResult(index, state, note)
    fila.results[index] = { state = state, note = note }
end

local function finish(text)
    local step = fila.steps[fila.index]
    local adapter = step and ADAPTER[step.type]
    local okState, state = pcall(function() return adapter and adapter.state(step) end)
    trace("fila encerrada: " .. text .. " | passo " .. tostring(fila.index) .. " (" .. tostring(step and step.type) .. ") fase="
        .. tostring(run.phase) .. " estado=" .. tostring(okState and state or "?") .. " cavebot="
        .. (CaveBot.isOff() and "desligado" or "ligado") .. " perfil=" .. tostring(CaveBot.getCurrentProfile()))
    restore()
    setQueued(false)
    if AutoDungeon then AutoDungeon.skipRest = false end
    fila.skipReq = nil
    fila.running = false
    fila.status = text
    run = {}
    warn("[Fila] " .. text)
end

local function clearSkip()
    run.skipping = nil
    fila.skipReq = nil
    if AutoDungeon then AutoDungeon.skipRest = false end
end

-- pular passo (1o clique): o personagem segue o caminho de volta normalmente (rota) ou termina a dungeon atual.
-- O pedido fica salvo (fila.skipReq) para continuar valendo se o bot reiniciar no meio.
local function beginSkip(step)
    run.skipping, run.skipSince, run.exitAt, run.arrived, run.offTicks = true, now, 0, false, 0
    fila.skipReq = true
    if step.type == "dungeons" then
        AutoDungeon.skipRest = true
        setResult(fila.index, "volta", "termina a dungeon atual")
    else
        setResult(fila.index, "volta", "para Konoha")
        TargetBot.setOff()
        pcall(g_game.cancelAttackAndFollow)
    end
    trace("pulando passo " .. fila.index .. " (volta normal)")
end

-- parada feita pelo usuario fora do botao da fila: o passo atual fica marcado como parado
local function manualStop(how)
    local index = fila.index
    finish("parado manualmente pelo usuario (" .. how .. ")")
    if fila.steps[index] then setResult(index, "parado", "manualmente") end
end

local function endStep(state, note)
    local step = fila.steps[fila.index]
    setResult(fila.index, state, note)
    setQueued(false)
    clearSkip()
    warn("[Fila] passo " .. fila.index .. " (" .. TYPES[step.type].name .. "): " .. state .. (note and (" - " .. note) or ""))
    run.phase, run.since = "gap", now
end

-- ultimo label antes do waypoint atual do CaveBot (hunt, voltar, viagem...)
local function currentLabel()
    local list = CaveBot.actionList
    local focused = list and list:getFocusedChild()
    if not focused then return nil end
    local last = nil
    for _, child in ipairs(list:getChildren()) do
        if child.action == "label" then last = tostring(child.value):lower() end
        if child == focused then return last end
    end
    return nil
end

-- o waypoint atual esta entre os labels hunt e voltar (a hunt pode ter outros labels no meio)
local function inHunt()
    local list = CaveBot.actionList
    local focused = list and list:getFocusedChild()
    if not focused then return false end
    local inside = false
    for _, child in ipairs(list:getChildren()) do
        if child.action == "label" then
            local name = tostring(child.value):lower()
            if name == "hunt" then
                inside = true
            elseif name == "voltar" or name == "voltandokonoha" or name == "stamina" then
                inside = false
            end
        end
        if child == focused then return inside end
    end
    return false
end

-- Resumo Hunt: abre ao entrar na hunt de um passo de farm e fecha ao sair. So fecha o que a propria fila abriu.
local wasHunting = false
local function huntPanel(hunting)
    if hunting == wasHunting and (hunting or not fila.huntOpened) then return end
    wasHunting = hunting
    if not HuntResumo then return end
    if hunting then
        if not storage.huntVisible then
            fila.huntOpened = true
            HuntResumo.show(true)
        end
    elseif fila.huntOpened then
        fila.huntOpened = nil
        HuntResumo.show(false)
    end
end

-- assumiu um passo que ja estava na cave (ex.: reiniciou o bot la dentro): o TargetBot precisa estar ligado no trecho
-- "hunt". A rota so liga ele ao passar pelo label hunt, e a retomada pode cair no meio da volta.
local function ensureTarget(step)
    local routes = { hagoromo = true, bp = true, farm = true }
    if not routes[step.type] or CaveBot.isOff() then return end
    if not inHunt() then return end
    if TargetBot.isOff() then
        TargetBot.setOn()
        trace("passo " .. tostring(fila.index) .. ": na cave com o TargetBot desligado: ligado")
    end
end

local function near(pos, point, range)
    return pos.z == point.z and math.max(math.abs(pos.x - point.x), math.abs(pos.y - point.y)) <= range
end

-- local compativel com o passo: um passo so comeca onde faz sentido (Dungeons e Rota de Farm ja andam ate o DP antes).
-- Hagoromo e Battle Pass: em Konoha (ate 40 sqm do DP) ou perto de um waypoint da rota deles (mesmo andar).
local COMPAT_RANGE = 25

local function waypointsNear(name, pos, range)
    local text = "\n" .. tostring(g_resources.readFileContents(configDir .. "/cavebot_configs/" .. name .. ".cfg") or "")
    for x, y, z in text:gmatch("\ngoto:(%d+),(%d+),(%d+)") do
        if tonumber(z) == pos.z and math.max(math.abs(tonumber(x) - pos.x), math.abs(tonumber(y) - pos.y)) <= range then
            return true
        end
    end
    return false
end

local function anyRouteNear(prefix, pos)
    local ok, files = pcall(g_resources.listDirectoryFiles, configDir .. "/cavebot_configs", false, false)
    for _, file in ipairs(ok and type(files) == "table" and files or {}) do
        local name = tostring(file):match("^(" .. prefix .. ".+)%.cfg$")
        if name and waypointsNear(name, pos, COMPAT_RANGE) then return true end
    end
    return false
end

local PLACE = {
    hagoromo = function(pos) return near(pos, TOWN, 40) or waypointsNear("HagoromoRouninWaraji", pos, COMPAT_RANGE) end,
    bp = function(pos)
        if BPTask and BPTask.canStartHere then return BPTask.canStartHere() end   -- cidade ou cave de uma task do dia
        return near(pos, TOWN, 40) or anyRouteNear("TASK", pos)
    end,
}

-- ---------------------------------------------------------------- passos ja feitos
local function lastReset(at)
    local best = 0
    for back = 0, 1 do
        for _, hm in ipairs(RESET_TIMES) do
            local date = os.date("*t", at - back * 86400)
            date.hour, date.min, date.sec, date.isdst = hm[1], hm[2], 0, nil
            local value = os.time(date)
            if value <= at and value > best then best = value end
        end
    end
    return best
end

local function alreadyDone(step)
    local at = os.time()
    if step.type == "hagoromo" then
        local done = tonumber(storage.hagoromoFeito)
        return done ~= nil and done >= lastReset(at)
    end
    if step.type == "bijuu" then
        return BijuuSelo ~= nil and not BijuuSelo.canSeal()      -- ainda com 5 dias ou mais de biju: nada a fazer
    end
    if step.type == "zoltan" then
        local done = tonumber(step.doneAt)
        return done ~= nil and at - done < ZOLTAN_DONE_S
    end
    return false
end

-- ---------------------------------------------------------------- voltar ao DP pelo caminho da rota
-- distancia do waypoint mais proximo (mesmo andar) de uma rota que sabe voltar (label "voltar", ou "Hunt" e
-- "Stamina" nas rotas Zetsu AUTO); nil se nenhum
local function routeDistance(name, pos)
    local text = "\n" .. tostring(g_resources.readFileContents(configDir .. "/cavebot_configs/" .. name .. ".cfg") or "")
    local lower = text:lower()
    if not lower:find("\nlabel:voltar", 1, true) and
        not (lower:find("\nlabel:hunt", 1, true) and lower:find("\nlabel:stamina", 1, true)) then return nil end
    local best = nil
    for x, y, z in text:gmatch("\ngoto:(%d+),(%d+),(%d+)") do
        if tonumber(z) == pos.z then
            local distance = math.max(math.abs(tonumber(x) - pos.x), math.abs(tonumber(y) - pos.y))
            if distance <= HOME_RANGE and (not best or distance < best) then best = distance end
        end
    end
    return best
end

-- a rota em que o personagem esta: a que esta carregada no CaveBot; senao a mais proxima entre as rotas
local function findRoute(pos)
    local current = tostring(CaveBot.getCurrentProfile() or "")
    if current ~= "" and profileExists(current) and routeDistance(current, pos) then return current end
    local ok, files = pcall(g_resources.listDirectoryFiles, configDir .. "/cavebot_configs", false, false)
    local best, bestDistance = nil, HOME_RANGE + 1
    for _, file in ipairs(ok and type(files) == "table" and files or {}) do
        local name = tostring(file):match("^(.+)%.cfg$")
        if name and (name:find("^FARM") or name:find("^TASK") or name:find("^NPC") or name:find("^Hagoromo") or name:find("^Zetsu")) then
            local distance = routeDistance(name, pos)
            if distance and (distance < bestDistance or (distance == bestDistance and name < best)) then
                best, bestDistance = name, distance
            end
        end
    end
    return best
end

-- posicoes dos labels da rota carregada (rotas Zetsu AUTO: sem "voltar", a saida e o label "Stamina")
local function loopLabels()
    local children, labels, focusedAt = CaveBot.actionList:getChildren(), {}, nil
    local focused = CaveBot.actionList:getFocusedChild()
    for index, child in ipairs(children) do
        if child.action == "label" then
            local name = tostring(child.value):lower()
            labels[name] = labels[name] or index
        end
        if child == focused then focusedAt = index end
    end
    if labels.voltar or not (labels.hunt and labels.stamina) then return nil end
    return labels, children, focusedAt
end

local function gotoNear(child, pos, range)
    local x, y, z = tostring(child.value):match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
    return x ~= nil and tonumber(z) == pos.z and math.max(math.abs(tonumber(x) - pos.x), math.abs(tonumber(y) - pos.y)) <= range
end

-- Zetsu: a hunt e um circuito; sai para o "Stamina" no fim da volta (ou se ja estiver perto do comeco da saida)
local function leaveLoop()
    local labels, children, at = loopLabels()
    if not labels or not at then return end
    local limit = labels.voltandokonoha or labels.stamina
    local lastGoto = nil
    for index = labels.hunt, limit - 1 do
        if children[index].action == "goto" then lastGoto = index end
    end
    local pos = player:getPosition()
    local first = nil
    for index = labels.stamina + 1, #children do
        if children[index].action == "goto" then first = children[index] break end
    end
    if (lastGoto and (at > lastGoto or (at == lastGoto and gotoNear(children[at], pos, 1))))
        or (first and gotoNear(first, pos, 12)) then
        trace("voltando ao DP: saindo da hunt pelo label Stamina")
        CaveBot.resetWalking()
        CaveBot.gotoLabel("Stamina")
    end
end

-- carrega a rota e retoma no waypoint mais proximo; o CaveBot segue dali ate o DP
local function startHome()
    local pos = player:getPosition()
    local name = findRoute(pos)
    if not name then return false end
    local loaded = tostring(CaveBot.getCurrentProfile() or "") == name
    if not loaded then CaveBot.setCurrentProfile(name) end
    local children = CaveBot.actionList:getChildren()
    local labels, _, at = loopLabels()
    -- Zetsu ja no trecho de saida: so religa, sem escolher outro waypoint (a ida passa pelas mesmas casas)
    if loaded and labels and at and at >= labels.stamina and at < (labels.kamui or #children + 1)
        and gotoNear(children[at], pos, HOME_RANGE) then
        CaveBot.resetWalking()
        CaveBot.setOn()
        trace("voltando ao DP pela rota " .. name .. " (ja no caminho de volta)")
        return true
    end
    local best, bestDistance = nil, HOME_RANGE + 1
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
    CaveBot.resetWalking()
    CaveBot.actionList:focusChild(children[best - 1])
    -- Zetsu: a propria rota liga e desliga o TargetBot; dentro da hunt ele precisa ficar ligado
    if not labels then
        TargetBot.setOff()
    elseif best > labels.hunt and best < labels.stamina then
        TargetBot.setOn()
    end
    CaveBot.setOn()
    trace("voltando ao DP pela rota " .. name .. " a partir de " .. pos.x .. "," .. pos.y .. "," .. pos.z)
    return true
end

-- primeiro waypoint do trecho "voltar" ao lado do personagem: da para pular direto para ele
local function nextToReturn()
    local pos, inside = player:getPosition(), false
    for _, child in ipairs(CaveBot.actionList:getChildren()) do
        if child.action == "label" and tostring(child.value):lower() == "voltar" then
            inside = true
        elseif inside and child.action == "goto" then
            local x, y, z = tostring(child.value):match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
            return x ~= nil and tonumber(z) == pos.z
                and math.max(math.abs(tonumber(x) - pos.x), math.abs(tonumber(y) - pos.y)) <= 8
        end
    end
    return false
end

-- na hunt: nao da a volta na cave; pula para o "voltar" (ou sai pelo caminho curto)
local function leaveHunt()
    if not inHunt() or (SaidaCave and SaidaCave.running()) then return end
    if loopLabels() then return leaveLoop() end
    if nextToReturn() or not SaidaCave then
        CaveBot.gotoLabel("voltar")
    elseif now - (run.exitAt or 0) >= EXIT_EVERY then
        run.exitAt = now
        run.exitTries = (run.exitTries or 0) + 1
        if run.exitTries > 3 or not SaidaCave.start() then CaveBot.gotoLabel("voltar") end
    end
end

-- o passo comeca onde o personagem esta? (senao volta ao DP antes)
local function startsHere(step, pos)
    if step.type == "farm" then return step.profile ~= nil and waypointsNear(step.profile, pos, COMPAT_RANGE) end
    local fits = PLACE[step.type]
    return fits ~= nil and fits(pos) == true
end

-- anda ate o DP com o CaveBot e o TargetBot desligados: "arrived", "timeout" ou nil (ainda indo)
local function walkTown()
    TargetBot.setOff()
    if not CaveBot.isOff() then CaveBot.setOff() end
    if near(player:getPosition(), TOWN, TOWN_NEAR) then return "arrived" end
    if now - run.since > TOWN_TIMEOUT then return "timeout" end
    if now - run.walkAt >= WALK_EVERY then
        run.walkAt = now
        local me = player:getPosition()
        local dx, dy = TOWN.x - me.x, TOWN.y - me.y
        local distance = math.max(math.abs(dx), math.abs(dy))
        local moved = false
        for _, hop in ipairs({ 30, 15, 8 }) do
            local target = TOWN
            if distance > hop then
                target = { x = me.x + math.floor(dx * hop / distance + 0.5), y = me.y + math.floor(dy * hop / distance + 0.5), z = me.z }
            end
            if autoWalk(target, 40, { ignoreNonPathable = true, precision = 3 }) then
                moved = true
                if not run.walkLogged then
                    run.walkLogged = true
                    trace("caminhando ate o DP (salto " .. hop .. ")")
                end
                break
            end
            if target == TOWN then break end
        end
        run.walkFails = moved and 0 or ((run.walkFails or 0) + 1)
        if run.walkFails >= WALK_FAILS then
            trace("sem caminho ate o DP a partir de " .. me.x .. "," .. me.y .. "," .. me.z)
            return "timeout"
        end
    end
    return nil
end

-- para o sistema do passo atual sem que o "stopped" dele seja lido como parada na mao
local function haltCurrent()
    local step = fila.steps[fila.index]
    local adapter = step and ADAPTER[step.type]
    local wasRunning = run.phase == "run"
    run.phase = "gap"
    if SaidaCave then SaidaCave.stop() end
    if wasRunning and adapter and adapter.ready(step) then pcall(adapter.stop, step) end
    CaveBot.setOff()
    TargetBot.setOff()
end

macro(1000, function()
    local step = fila.running and fila.steps[fila.index]
    huntPanel(step ~= nil and step ~= false and step.type == "farm" and run.phase == "run" and not CaveBot.isOff() and inHunt())
end)

-- conta as mortes do passo em andamento: janela de morte do cliente (ou o texto "You are dead" se o modulo nao estiver
-- acessivel). Salvo em fila.deaths: depois de cada morte o personagem reloga e o bot reinicia.
local DEATH_BLESS_WAIT_S = 10 * 60   -- limite de espera pela bless depois da 3a morte
local blessWatched = false
if AutoFarm and AutoFarm.bless then
    -- avisa a fila quando a rota termina a compra/conferencia da bless na Sakura
    local originalBless = AutoFarm.bless
    AutoFarm.bless = function(...)
        local result = originalBless(...)
        if result == true and fila.running and fila.deathHalt == fila.index then fila.blessDone = true end
        return result
    end
    blessWatched = true
end
local function startDeathHalt()
    fila.deathHalt, fila.deathHaltAt, fila.blessDone = fila.index, os.time(), nil
    warn("[Fila] " .. MAX_DEATHS .. " mortes: vou comprar a bless e depois pular o passo.")
end
local lastDeathCount = -60000
local function countDeath()
    if now - lastDeathCount < 15000 then return end
    local step = fila.running and fila.deathStep == fila.index and fila.steps[fila.index]
    if not step or not step.deaths or not TYPES[step.type].deaths or ADAPTER[step.type].ownDeaths then return end
    if run.phase == "gap" then return end
    lastDeathCount = now
    fila.deaths = (fila.deaths or 0) + 1
    warn("[Fila] morte " .. fila.deaths .. " no passo " .. fila.index .. ".")
    if fila.deaths >= MAX_DEATHS and not fila.deathHalt then startDeathHalt() end
end
macro(200, function()
    local shown = deathScreen()
    if shown and not deathShown then countDeath() end
    deathShown = shown == true
end)
onTextMessage(function(mode, text)
    if deathScreen() == nil and tostring(text):find("You are dead") then countDeath() end
end)

local lastPhase = nil
macro(500, function()
    if not fila.running then return end
    fila.beat = os.time()
    if run.holdUntil and now < run.holdUntil then return end   -- bot recem-reiniciado: espera os outros sistemas carregarem
    -- personagem morto (janela de morte aberta): a fila espera o relogin e o reinicio do bot; o proximo passo so comeca no hospital
    if deathScreen() == true then return end
    if run.resumed then run.resumed = nil fila.status = "rodando" end
    local step = fila.steps[fila.index]
    local phase = tostring(fila.index) .. ":" .. tostring(run.phase)
    if phase ~= lastPhase then
        lastPhase = phase
        trace("passo " .. phase)
    end

    if not step then return finish("fila concluida") end

    if not run.phase then
        if step.type ~= "zoltan" and ZoltanTask and ZoltanTask.isRunning() then ZoltanTask.stop() end   -- um sistema por vez
        if alreadyDone(step) then
            setResult(fila.index, "ok", "ja feito neste periodo")
            trace("passo " .. fila.index .. ": ja feito, pulado")
            run.phase, run.since = "gap", now
            return
        end
        applyRules(step)
        local adapter = ADAPTER[step.type]
        if not adapter.ready(step) then
            setResult(fila.index, "falhou", adapter.problem and adapter.problem(step) or "sistema nao encontrado")
            run.phase, run.since = "gap", now
            return
        end
        -- mortes: ficam salvas (fila.deaths) porque a morte faz o personagem relogar e reiniciar o bot; so zeram em passo novo
        if fila.deathStep ~= fila.index then fila.deathStep, fila.deaths, fila.deathHalt, fila.blessDone = fila.index, 0, nil, nil end
        deathShown = deathScreen()
        -- limite de mortes ja atingido (reiniciou apos a 3a morte): se a rota ainda esta ligada, assume e deixa terminar a bless
        if step.deaths and TYPES[step.type].deaths and not adapter.ownDeaths and (fila.deaths or 0) >= MAX_DEATHS
            and not adapter.active(step) then
            return endStep("falhou", MAX_DEATHS .. " mortes")
        end
        showStepPanel(step.type)
        if adapter.active(step) then       -- ja estava rodando: assume sem reiniciar
            adapter.adopt(step)
            showStepPanel(step.type)
            run.phase, run.since, run.offTicks = "run", now, 0
            run.targetUntil = now + 15000      -- nos primeiros segundos garante o TargetBot ligado se ja esta na cave
            setResult(fila.index, "run", "ja estava rodando")
            if fila.skipReq then beginSkip(step) end   -- o pedido de pular sobrevive ao reinicio do bot
            return
        end
        -- longe do DP, com o CaveBot desligado mas perto da rota do proprio sistema: continua dali em vez de ir ao DP
        if adapter.resume and TYPES[step.type].town and not near(player:getPosition(), TOWN, TOWN_NEAR) and adapter.resume(step) then
            showStepPanel(step.type)
            run.phase, run.since, run.offTicks = "run", now, 0
            setResult(fila.index, "run", "continuando a rota")
            trace("passo " .. fila.index .. ": continuando a rota de onde estava")
            return
        end
        -- longe do DP e fora da rota deste passo: volta primeiro pelo caminho da rota em que esta
        local here = player:getPosition()
        if not near(here, TOWN, 40) and not startsHere(step, here) then
            if run.homed ~= fila.index and startHome() then
                setResult(fila.index, "volta", "para Konoha")
                run.phase, run.since, run.offTicks, run.exitAt, run.exitTries = "home", now, 0, 0, 0
                return
            end
            warn("[Fila] nao sei voltar ao DP a partir daqui. Leve o personagem para Konoha e inicie de novo.")
            pcall(playSound, "/sounds/alarm.ogg")
            trace("sem rota para voltar de " .. here.x .. "," .. here.y .. "," .. here.z)
            setResult(fila.index, "falhou", "nao sei voltar ao DP daqui")
            return finish("parada: nao achei o caminho de volta")
        end
        local fits = PLACE[step.type]
        if fits and not fits(player:getPosition()) then
            local me = player:getPosition()
            setResult(fila.index, "falhou", "local incompativel (longe de Konoha e da rota)")
            trace("passo " .. fila.index .. ": local incompativel em " .. me.x .. "," .. me.y .. "," .. me.z)
            run.phase, run.since = "gap", now
            return
        end
        -- Dungeons: antes de ir ao DP, atualiza a lista (!dungeon) e so segue se houver alguma disponivel
        if step.type == "dungeons" and AutoDungeon.requestUpdate then
            setResult(fila.index, "prep", "atualizando as dungeons")
            trace("passo " .. fila.index .. ": atualizando a lista de dungeons")
            AutoDungeon.requestUpdate()
            run.phase, run.since = "update", now
            return
        end
        setResult(fila.index, "prep")
        local inRoute = step.type == "farm" and not near(here, TOWN, 40)     -- ja esta na cave deste farm
        run.phase, run.since, run.walkAt = (TYPES[step.type].town and not inRoute) and "town" or "start", now, 0
        return
    end

    if run.phase == "home" then
        local pos, label = player:getPosition(), currentLabel()
        if near(pos, TOWN, HOME_NEAR) or ((label == "descanso" or label == "healingstamina") and near(pos, TOWN, 40)) then
            if SaidaCave then SaidaCave.stop() end
            CaveBot.setOff()
            TargetBot.setOff()
            run.homed, run.phase = fila.index, nil
            return
        end
        run.offTicks = CaveBot.isOff() and (run.offTicks + 1) or 0
        if run.offTicks > OFF_TICKS then return manualStop("CaveBot desligado na volta") end
        if now - run.since > HOME_TIMEOUT then
            haltCurrent()
            return finish("parada: nao consegui voltar ao DP em 20 min")
        end
        leaveHunt()
        return
    end

    if run.phase == "gap" then
        if now - run.since >= GAP_MS then
            fila.index = fila.index + 1
            run.phase = nil
        end
        return
    end

    if run.phase == "update" then
        local state, available = AutoDungeon.updateState()
        if state == "done" then
            trace("dungeons disponiveis: " .. tostring(available))
            if (available or 0) == 0 then return endStep("ok", "nenhuma dungeon disponivel agora") end
            setResult(fila.index, "prep")
            run.phase, run.since, run.walkAt = "town", now, 0
            return
        end
        if state == "failed" or now - run.since > UPDATE_TIMEOUT then
            return endStep("falhou", "nao consegui atualizar as dungeons (!dungeon)")
        end
        return
    end

    if run.phase == "town" then
        local result = walkTown()
        if result == "arrived" then run.phase = "start"
        elseif result == "timeout" then endStep("falhou", "nao consegui chegar ao DP") end
        return
    end

    if run.phase == "start" then
        showStepPanel(step.type)
        ADAPTER[step.type].start(step)
        run.phase, run.since, run.offTicks = "run", now, 0
        run.targetUntil = now + 15000        -- iniciou ja dentro da cave: a retomada pode pular o label hunt
        setResult(fila.index, "run")
        if fila.skipReq then beginSkip(step) end
        return
    end

    if run.phase == "run" then
        local adapter = ADAPTER[step.type]
        local state = adapter.state(step)
        if step.type == "bijuu" and BijuuSelo and not run.skipping then setResult(fila.index, "run", BijuuSelo.status()) end
        if run.targetUntil and now < run.targetUntil and not run.skipping and not (SaidaCave and SaidaCave.running()) then
            ensureTarget(step)
        end
        if run.skipping then
            -- passo pulado: o sistema segue o caminho de volta normalmente; a rota para no checkpoint da stamina (em Konoha)
            if state == "stopped" then return manualStop("pelo proprio sistema do passo") end
            if step.type ~= "dungeons" then
                TargetBot.setOff()
                if inHunt() and SaidaCave and not SaidaCave.running() and now - (run.exitAt or 0) >= EXIT_EVERY then
                    run.exitAt = now
                    trace("pulando: saida rapida da cave")
                    SaidaCave.start()
                end
            end
            run.offTicks = CaveBot.isOff() and (run.offTicks + 1) or 0
            if run.arrived or state == "done" or state == "failed" or run.offTicks > OFF_TICKS then
                haltCurrent()
                return endStep("pulado")
            end
            if now - run.skipSince > SKIP_TIMEOUT then
                haltCurrent()
                return endStep("pulado", "nao terminou de voltar em 20 min")
            end
            return
        end
        if state == "done" then
            -- regra "limpar bags": roda a limpeza no DP e espera terminar (ou 5 min) antes de concluir o passo
            if step.type == "dungeons" and step.cleanBags and LimparBags and not run.cleanDone then
                if not run.cleaning then
                    run.cleaning, run.cleanSince = true, now
                    setResult(fila.index, "run", "limpando bags")
                    trace("limpando bags depois das dungeons")
                    if not LimparBags.start() then run.cleanDone, run.cleanNote = true, "bags: " .. tostring(LimparBags.message) end
                    return
                end
                if LimparBags.isRunning() and now - run.cleanSince < CLEAN_TIMEOUT then return end
                if LimparBags.isRunning() then LimparBags.stop() end
                run.cleanDone = true
                run.cleanNote = LimparBags.state == "done" and "bags limpas" or ("bags: " .. tostring(LimparBags.message))
            end
            if step.type == "zoltan" then step.doneAt = os.time() end
            return endStep("ok", run.cleanNote)
        end
        if state == "failed" then
            local okNote, note = pcall(function() return adapter.note and adapter.note(step) end)
            return endStep("falhou", okNote and note or "o sistema parou com alarme")
        end
        if state == "stopped" then return manualStop("pelo proprio sistema do passo") end
        if state == nil then return endStep("falhou", "nao iniciou") end
        -- mortes em passos que nao contam sozinhos (a contagem fica no macro de mortes abaixo)
        -- 3 mortes: a rota termina a volta pela Sakura (a bless e comprada) e so entao o passo falha e a fila segue
        if step.deaths and TYPES[step.type].deaths and not adapter.ownDeaths and (fila.deaths or 0) >= MAX_DEATHS then
            if not fila.deathHalt then startDeathHalt() end
            if fila.blessDone or not blessWatched or os.time() - (tonumber(fila.deathHaltAt) or 0) > DEATH_BLESS_WAIT_S then
                trace("3 mortes: bless " .. (fila.blessDone and "comprada" or "nao confirmada") .. "; encerrando o passo")
                haltCurrent()
                pcall(adapter.stop, step)
                return endStep("falhou", MAX_DEATHS .. " mortes")
            end
        end
        local expected = adapter.expectOff and adapter.expectOff(step)
        run.offTicks = (CaveBot.isOff() and not expected) and (run.offTicks + 1) or 0
        if run.offTicks > OFF_TICKS then manualStop("CaveBot desligado") end
    end
end)

local function startQueue()
    trace("iniciar fila")
    if fila.running then return end
    if #fila.steps == 0 then fila.status = "adicione pelo menos um passo" return end
    fila.results = {}
    takeSnapshot()
    fila.index, fila.running, fila.status = 1, true, "rodando"
    fila.deathStep, fila.deaths, fila.deathHalt, fila.blessDone = nil, 0, nil, nil
    run = {}
    warn("[Fila] iniciada com " .. #fila.steps .. " passo(s).")
end

local function stopQueue()
    if not fila.running then return end
    trace("botao Parar fila clicado")
    local index = fila.index
    haltCurrent()
    if not near(player:getPosition(), TOWN, 40) and not isInPz() then TargetBot.setOn() end
    finish("parado manualmente pelo usuario")
    if fila.steps[index] then setResult(index, "parado", "manualmente") end
end

local ROUTE_TYPES = { hagoromo = true, bp = true, farm = true, zoltan = true }

local function skipStep()
    if not fila.running or not run.phase or run.phase == "gap" then return end
    local step = fila.steps[fila.index]
    if not step then return end
    if step.type == "bijuu" and run.phase == "run" then      -- cancela e volta ao DP; o passo termina quando chegar
        BijuuSelo.abort()
        setResult(fila.index, "volta", "cancelando: volta ao DP")
        if not BijuuSelo.isRunning() then haltCurrent() setResult(fila.index, "pulado") run.since = now end
        return
    end
    -- 1o clique num passo em andamento: o personagem segue o caminho de volta normalmente (rota) ou termina a
    -- dungeon atual; o passo acaba quando ele chega ao checkpoint da stamina / termina a dungeon.
    if run.phase == "run" and not run.skipping and not CaveBot.isOff() and (ROUTE_TYPES[step.type] or step.type == "dungeons") then
        beginSkip(step)
        return
    end
    -- 2o clique (ou passo ainda se preparando): interrompe na hora
    haltCurrent()
    clearSkip()
    setQueued(false)
    setResult(fila.index, "pulado")
    run.since = now
end

-- reiniciou o bot (ou o client) com a fila andando: ela CONTINUA de onde estava. O passo atual e avaliado de novo:
-- se o sistema dele ja esta rodando a fila assume; senao inicia. So desiste se o bot ficou fechado por muito tempo.
local RESUME_MAX_S = 30 * 60      -- bot fechado por mais que isso: nao retoma sozinha
local RESUME_WAIT_MS = 4000       -- espera os outros sistemas carregarem antes de avaliar o passo
if fila.running then
    local away = os.time() - (tonumber(fila.beat) or 0)
    if away > RESUME_MAX_S then
        restore()
        fila.running = false
        fila.status = "interrompida: o bot ficou fechado por " .. math.floor(away / 60) .. " min"
        trace("fila nao retomada: bot fechado ha " .. math.floor(away / 60) .. " min")
    else
        local last = fila.results[fila.index]
        if last and (last.state == "ok" or last.state == "falhou" or last.state == "pulado") then
            fila.index = fila.index + 1                -- o passo ja tinha acabado antes do reinicio
        end
        run = { holdUntil = now + RESUME_WAIT_MS, resumed = true }
        fila.status = "retomada apos reiniciar o bot"
        trace("fila retomada apos reiniciar o bot (passo " .. tostring(fila.index) .. ", fora ha " .. away .. " s)")
    end
end

-- ---------------------------------------------------------------- janelas (visual dos paineis Fugas / Combo)
local function frame(width, height, title, body)
    return [[
UIWindow
  size: ]] .. width .. " " .. height .. [[

  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.centerIn: parent

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    text-align: center
    font: verdana-11px-rounded
    text: ]] .. title .. [[

    color: #FFFFFF

  Button
    id: closeX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 6
    margin-right: 6
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded
]] .. body
end

-- sinal de "+" feito com duas barras: cresce sem depender de fonte
local function plusButton(id, size, bar, thick, anchors)
    return [[

  BotSwitch
    id: ]] .. id .. [[

    size: ]] .. size .. " " .. size .. "\n" .. anchors .. [[
    image-source:
    background-color: #FFFFFF14

  UIWidget
    id: ]] .. id .. [[H
    phantom: true
    anchors.centerIn: ]] .. id .. [[

    size: ]] .. bar .. " " .. thick .. [[

    background-color: #FFFFFF

  UIWidget
    id: ]] .. id .. [[V
    phantom: true
    anchors.centerIn: ]] .. id .. [[

    size: ]] .. thick .. " " .. bar .. [[

    background-color: #FFFFFF
]]
end

trace("criando janela principal")
local window = setupUI(frame(520, 600, "~~ FILA DIARIA ~~", [[

  Label
    id: hint
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    height: 30
    margin-top: 8
    margin-left: 12
    margin-right: 12
    font: verdana-11px-rounded
    color: #9A9A9A
    text-wrap: true
    text-align: left

  ScrollablePanel
    id: listScroll
    anchors.top: hint.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: separator.top
    margin-top: 6
    margin-left: 12
    margin-right: 32
    margin-bottom: 56
    vertical-scrollbar: listBar
    Panel
      id: rows
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        spacing: 3
        fit-children: true

  VerticalScrollBar
    id: listBar
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: listScroll.right
    margin-left: 2
    step: 14
    pixels-scroll: true
]] .. plusButton("bigPlus", 96, 52, 8, "    anchors.horizontalCenter: parent.horizontalCenter\n    anchors.verticalCenter: listScroll.verticalCenter\n    margin-top: -14\n")
.. [[

  Label
    id: emptyLabel
    anchors.top: bigPlus.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 12
    text-align: center
    text: Nenhum passo. Clique no + para adicionar.
    font: verdana-11px-rounded
    color: #9A9A9A
]] .. plusButton("smallPlus", 36, 20, 4, "    anchors.right: parent.right\n    anchors.bottom: separator.top\n    margin-right: 14\n    margin-bottom: 8\n")
.. [[

  HorizontalSeparator
    id: separator
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: status.top
    margin-bottom: 6
    margin-left: 12
    margin-right: 12

  Label
    id: status
    anchors.bottom: startButton.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-left: 12
    margin-right: 12
    margin-bottom: 8
    height: 30
    text-wrap: true
    text-align: center
    font: verdana-11px-rounded

  Button
    id: startButton
    anchors.bottom: closeButton.top
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 6
    size: 150 22
    text: Iniciar fila
    font: verdana-11px-rounded

  Button
    id: skipButton
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: separator.top
    margin-bottom: 15
    size: 110 22
    text: Pular passo
    font: verdana-11px-rounded

  Button
    id: closeButton
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 10
    size: 100 22
    text: Fechar
    font: verdana-11px-rounded
]]), g_ui.getRootWidget())
trace("janela principal criada")
window:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, true) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end
trace("janela principal registrada")

trace("criando janela de adicionar")
local function choiceButton(id, text, anchors, width, height)
    return [[

  BotSwitch
    id: ]] .. id .. [[

    size: ]] .. (width or 164) .. " " .. (height or 80) .. "\n" .. anchors .. [[
    text: ]] .. text .. [[

    font: verdana-11px-rounded
    image-source:
    background-color: #FFFFFF14
    color: #FFFFFF
]]
end

local addWindow = setupUI(frame(370, 400, "~~ ADICIONAR PASSO ~~", ""
    .. choiceButton("choiceHagoromo", "Auto Hagoromo", "    anchors.top: header.bottom\n    anchors.left: parent.left\n    margin-top: 16\n    margin-left: 16\n")
    .. choiceButton("choiceDungeons", "Auto Dungeons", "    anchors.top: choiceHagoromo.top\n    anchors.left: choiceHagoromo.right\n    margin-left: 10\n")
    .. choiceButton("choiceBp", "Auto Task Battle Pass", "    anchors.top: choiceHagoromo.bottom\n    anchors.left: choiceHagoromo.left\n    margin-top: 10\n")
    .. choiceButton("choiceZoltan", "Auto Task Zoltan", "    anchors.top: choiceBp.top\n    anchors.left: choiceBp.right\n    margin-left: 10\n")
    .. choiceButton("choiceBijuu", "Auto Selar Bijuu (sempre no fim da fila)", "    anchors.top: choiceBp.bottom\n    anchors.left: choiceBp.left\n    margin-top: 10\n", 338, 30)
    .. choiceButton("choiceFarm", "Rota de Farm (fica farmando ao fim)", "    anchors.top: choiceBijuu.bottom\n    anchors.left: choiceBp.left\n    margin-top: 10\n", 338, 58)
    .. [[

  Button
    id: closeButton
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 10
    size: 100 22
    text: Fechar
    font: verdana-11px-rounded
]]), g_ui.getRootWidget())
trace("janela de adicionar criada")
addWindow:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(addWindow, true) end
if BotPanelSkin then BotPanelSkin.register(addWindow, 69) end

trace("criando janela de regras")
local rules = setupUI(frame(300, 220, "~~ REGRAS DO PASSO ~~", [[

  Label
    id: title
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 8
    text-align: center
    font: verdana-11px-rounded
    color: #F072DC

  Button
    id: summonsButton
    anchors.top: title.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 12
    margin-left: 16
    margin-right: 16
    height: 24
    font: verdana-11px-rounded

  Button
    id: lootButton
    anchors.top: summonsButton.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    margin-left: 16
    margin-right: 16
    height: 24
    font: verdana-11px-rounded

  CheckBox
    id: deathsCheck
    anchors.top: lootButton.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    margin-left: 16
    margin-right: 16
    text: Parar apos 3 mortes (pula o passo)
    font: verdana-11px-rounded

  CheckBox
    id: cleanCheck
    anchors.top: lootButton.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    margin-left: 16
    margin-right: 16
    text: Limpar bags ao terminar as dungeons
    font: verdana-11px-rounded

  Label
    id: routeLabel
    anchors.top: deathsCheck.bottom
    anchors.left: parent.left
    margin-top: 12
    margin-left: 16
    text: Rota de farm:
    font: verdana-11px-rounded
    color: #9A9A9A

  Button
    id: routeButton
    anchors.top: routeLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 4
    margin-left: 16
    margin-right: 16
    height: 22
    font: verdana-11px-rounded

  Panel
    id: routeDrawer
    anchors.top: routeButton.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 2
    margin-left: 16
    margin-right: 16
    height: 124
    background-color: #101010F2

    ScrollablePanel
      id: routeScroll
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      margin-right: 16
      vertical-scrollbar: routeBar
      Panel
        id: routeRows
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        layout:
          type: verticalBox
          spacing: 2
          fit-children: true

    VerticalScrollBar
      id: routeBar
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.right: parent.right
      step: 14
      pixels-scroll: true

  Button
    id: closeButton
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 10
    size: 100 22
    text: Fechar
    font: verdana-11px-rounded
]]), g_ui.getRootWidget())
trace("janela de regras criada")
rules:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(rules, true) end
if BotPanelSkin then BotPanelSkin.register(rules, 69) end

window.closeX.onClick = function() clearHover() rules:hide() addWindow:hide() window:hide() end
window.closeButton.onClick = window.closeX.onClick
addWindow.closeX.onClick = function() clearHover() addWindow:hide() end
addWindow.closeButton.onClick = addWindow.closeX.onClick
rules.closeX.onClick = function() rules:hide() end
rules.closeButton.onClick = rules.closeX.onClick

window.hint:setText("Arraste para mudar a ordem (rodando: so os passos depois do atual)." .. string.char(10) .. "Regras: Summons, Looting e mortes de cada passo | x remove")

-- efeito ao passar o mouse
local hoverItems = {}
local function hoverable(widget, normal, over, onHover)
    local item = { widget = widget, normal = normal, over = over, onHover = onHover, hovered = false, shown = false }
    hoverItems[#hoverItems + 1] = item
    widget.onHoverChange = function(self, hovered) item.hovered = hovered end   -- so marca; nada e alterado aqui
end

clearHover = function()
    for _, item in ipairs(hoverItems) do item.hovered = false end
end

macro(50, function()
    for _, item in ipairs(hoverItems) do
        if item.hovered ~= item.shown then
            item.shown = item.hovered
            pcall(function()
                item.widget:setBackgroundColor(item.hovered and item.over or item.normal)
                if item.onHover then item.onHover(item.hovered) end
            end)
        end
    end
end)

trace("ligando os botoes +")
for _, id in ipairs({ "bigPlus", "smallPlus" }) do
    local plus = window[id]
    hoverable(plus, "#FFFFFF14", "#FFFFFF38", function(hovered)
        for _, bar in ipairs({ window[id .. "H"], window[id .. "V"] }) do bar:setBackgroundColor(hovered and accent or WHITE) end
    end)
    plus.onClick = function()
        trace("clique no +")
        openAdd()
    end
end

-- ---------------------------------------------------------------- janela de regras
local editing = nil
local routeRows = rules:recursiveGetChildById("routeRows")

local function paintRules()
    local step = fila.steps[editing]
    if not step then return rules:hide() end
    rules.title:setText(editing .. ". " .. TYPES[step.type].name)
    rules.summonsButton:setText("Summons: " .. WORD[step.summons])
    rules.lootButton:setText("Looting: " .. WORD[step.loot])
    rules.deathsCheck:setVisible(TYPES[step.type].deaths)
    rules.deathsCheck:setChecked(step.deaths == true)
    rules.cleanCheck:setVisible(step.type == "dungeons")
    rules.cleanCheck:setChecked(step.cleanBags == true)
    local isFarm = step.type == "farm"
    rules:setHeight(isFarm and 352 or 220)
    for _, id in ipairs({ "routeLabel", "routeButton" }) do rules[id]:setVisible(isFarm) end
    rules.routeDrawer:setVisible(false)
    if isFarm then rules.routeButton:setText((step.profile or "(escolha a rota)") .. "   v") end
end

-- gaveta: lista com as rotas FARM*.cfg; clicar numa escolhe e fecha
local function fillDrawer(step)
    for _, widget in ipairs(routeRows:getChildren()) do widget:destroy() end
    local list = farmProfiles()
    if #list == 0 then
        local empty = setupUI("Label\n  height: 22\n  text: Nenhuma rota FARM encontrada\n  font: verdana-11px-rounded\n  color: #9A9A9A\n", routeRows)
        return
    end
    for _, name in ipairs(list) do
        local row = setupUI("BotSwitch\n  height: 22\n  text: " .. name .. "\n  font: verdana-11px-rounded\n  image-source:\n  background-color: #FFFFFF14\n", routeRows)
        row:setColor(name == step.profile and accent or WHITE)
        row.onClick = function()
            local current = fila.steps[editing]
            if current and current.type == "farm" then current.profile = name end
            paintRules()
            update()
        end
    end
end

rules.routeButton.onClick = function()
    local step = fila.steps[editing]
    if not step or step.type ~= "farm" then return end
    if rules.routeDrawer:isVisible() then
        rules.routeDrawer:setVisible(false)
    else
        fillDrawer(step)
        rules.routeDrawer:setVisible(true)
    end
end

rules.summonsButton.onClick = function()
    local step = fila.steps[editing]
    if step then step.summons = CYCLE[step.summons] applyRuleNow(step, "summons") paintRules() update() end
end
rules.lootButton.onClick = function()
    local step = fila.steps[editing]
    if step then step.loot = CYCLE[step.loot] applyRuleNow(step, "loot") paintRules() update() end
end
rules.deathsCheck.onClick = function()
    local step = fila.steps[editing]
    if step then step.deaths = not step.deaths applyRuleNow(step, "deaths") paintRules() update() end
end
rules.cleanCheck.onClick = function()
    local step = fila.steps[editing]
    if step then step.cleanBags = not step.cleanBags paintRules() update() end
end

-- ---------------------------------------------------------------- lista
local ROW = [[
UIWidget
  height: 52
  background-color: #FFFFFF12
  focusable: true
  draggable: true

  Label
    id: num
    phantom: true
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 5
    margin-left: 6
    width: 18
    font: verdana-11px-rounded
    text-align: left
    color: #F072DC

  Label
    id: name
    phantom: true
    anchors.top: parent.top
    anchors.left: num.right
    anchors.right: rulesButton.left
    margin-top: 5
    margin-right: 6
    font: verdana-11px-rounded
    text-align: left
    color: #FFFFFF

  Label
    id: info
    phantom: true
    anchors.top: name.bottom
    anchors.left: num.right
    anchors.right: rulesButton.left
    margin-top: 2
    font: verdana-11px-rounded
    text-align: left
    color: #9A9A9A

  Label
    id: state
    phantom: true
    anchors.top: info.bottom
    anchors.left: num.right
    anchors.right: rulesButton.left
    margin-top: 2
    font: verdana-11px-rounded
    text-align: left

  Button
    id: delButton
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 5
    margin-right: 6
    size: 20 18
    color: #FF5555
    font: verdana-11px-rounded

  Button
    id: rulesButton
    text: Regras
    anchors.top: parent.top
    anchors.right: delButton.left
    margin-top: 5
    margin-right: 3
    size: 52 18
    font: verdana-11px-rounded
]]

local rowsPanel = window:recursiveGetChildById("rows")

-- com a fila rodando, o passo atual e os anteriores ficam travados; os de depois podem mudar
local function locked(index)
    if fila.running and index and index <= fila.index then
        fila.note = "pare a fila para mudar o passo atual"
        return true
    end
    fila.note = nil
    return false
end

-- arrastar para reordenar: a linha troca de lugar com a que estiver sob o mouse (so com a fila parada).
-- Nada e destruido durante o arrasto: so a ordem dos widgets e dos dados muda.
local function indexOf(step)
    for index, value in ipairs(fila.steps) do
        if value == step then return index end
    end
end

local function makeDraggable(row, step)
    row.step = step
    row.onDragEnter = function(self)
        if locked(indexOf(step)) then
            update()
            return false
        end
        trace("arrastando linha")
        self:setOpacity(0.6)
        return true
    end
    row.onDragMove = function(self, mousePos)
        for _, other in ipairs(rowsPanel:getChildren()) do
            if other ~= self and mousePos.y >= other:getY() and mousePos.y < other:getY() + other:getHeight()
                and not (fila.running and rowsPanel:getChildIndex(other) <= fila.index) then
                rowsPanel:moveChildToIndex(self, rowsPanel:getChildIndex(other))
                break
            end
        end
        return true
    end
    row.onDragLeave = function(self)
        self:setOpacity(1)
        local ordered, widgets = {}, {}
        for _, other in ipairs(rowsPanel:getChildren()) do
            if other.step then
                ordered[#ordered + 1] = other.step
                widgets[#widgets + 1] = other
            end
        end
        local valid = #ordered == #fila.steps and orderOk(ordered)
        if #ordered == #fila.steps and not valid then fila.note = "a bijuu fica no fim: so rotas de farm podem ficar depois dela" end
        if valid and fila.running then       -- a fila pode ter avancado durante o arrasto
            for index = 1, math.min(fila.index, #ordered) do
                if ordered[index] ~= fila.steps[index] then valid = false end
        end
        end
        if valid then
            fila.steps, rowWidgets = ordered, widgets
            if not fila.running then fila.results = {} end
        end
        rules:hide()
        if not valid then rebuild() end
        trace("arrasto terminou")
        update()
        return true
    end
end

rebuild = function()
    for _, widget in ipairs(rowsPanel:getChildren()) do widget:destroy() end
    rowWidgets = {}
    for index, step in ipairs(fila.steps) do
        local row = setupUI(ROW, rowsPanel)
        rowWidgets[index] = row
        makeDraggable(row, step)
        row.rulesButton.onClick = function()
            editing = indexOf(step)
            paintRules()
            rules:show()
            rules:raise()
            rules:focus()
        end
        row.delButton.onClick = function()
            if locked(indexOf(step)) then return update() end
            table.remove(fila.steps, indexOf(step))
            if not fila.running then fila.results = {} end
            rules:hide()
            rebuild()
        end
    end
    update()
end

local STATE_LOOK = {
    prep = { "preparando", YELLOW }, ["run"] = { "rodando", CYAN }, ok = { "concluido", GREEN },
    falhou = { "falhou", RED }, pulado = { "pulado", ORANGE }, volta = { "voltando", YELLOW },
    parado = { "parado", ORANGE },
}

update = function()
    local empty = #fila.steps == 0
    for _, id in ipairs({ "bigPlus", "bigPlusH", "bigPlusV", "emptyLabel" }) do window[id]:setVisible(empty) end
    for _, id in ipairs({ "smallPlus", "smallPlusH", "smallPlusV" }) do window[id]:setVisible(not empty) end
    window.skipButton:setColor(fila.running and WHITE or "#5A5A5A")
    window.skipButton:setText(run.skipping and "Pular agora" or "Pular passo")
    for index, step in ipairs(fila.steps) do
        local row = rowWidgets[index]
        if row then
            local result = fila.results[index]
            local text, color = "aguardando", GRAY
            if result then
                local look = STATE_LOOK[result.state]
                if look then text, color = look[1], look[2] end
                if result.note then text = text .. ": " .. result.note end
            end
            row.delButton:setVisible(not (fila.running and index <= fila.index))
            row.num:setText(tostring(index))
            row.name:setText(TYPES[step.type].name)
            row.info:setText(summary(step))
            row.state:setText(text)
            row.state:setColor(color)
            row:setBackgroundColor(fila.running and fila.index == index and "#FFFFFF38" or "#FFFFFF12")
        end
    end
    window.startButton:setText(fila.running and "Parar fila" or "Iniciar fila")
    window.startButton:setColor(fila.running and RED or GREEN)
    window.status:setText(fila.note or fila.status or "pronta para iniciar")
    window.status:setColor(fila.running and GREEN or GRAY)
end

-- ---------------------------------------------------------------- adicionar passo
local CHOICES = {
    { kind = "hagoromo", id = "choiceHagoromo" },
    { kind = "dungeons", id = "choiceDungeons" },
    { kind = "bp", id = "choiceBp" },
    { kind = "zoltan", id = "choiceZoltan" },
    { kind = "bijuu", id = "choiceBijuu" },
    { kind = "farm", id = "choiceFarm" },
}

local function add(kind)
    trace("adicionar passo " .. kind)
    fila.note = nil
    local wasEmpty = #fila.steps == 0
    if kind == "bijuu" then
        if bijuuIndex(fila.steps) then fila.note = "a fila ja tem o passo Auto Selar Bijuu" return update() end
        local ok, why = true, nil
        if BijuuSelo then ok, why = BijuuSelo.canSeal() end
        if not ok then
            fila.note = "nao da para adicionar a bijuu agora: " .. why
            warn("[Fila] " .. fila.note)
            return update()
        end
    end
    local at = insertPosition(kind)
    if fila.running and at <= fila.index then fila.note = "pare a fila para adicionar este passo" return update() end
    local created = newStep(kind)
    table.insert(fila.steps, at, created)
    if not fila.running then fila.results = {} end
    rebuild()
    -- lista vazia e o sistema ja esta rodando: a fila comeca assumindo o que esta em andamento
    local adapter = ADAPTER[kind]
    if wasEmpty and adapter and adapter.ready(created) and adapter.active(created) then
        startQueue()
        update()
    end
end

trace("criando botoes de passo")
for _, choice in ipairs(CHOICES) do
    local button = addWindow[choice.id]
    if choice.disabled then
        button:setColor("#5A5A5A")
        button:setBackgroundColor("#FFFFFF08")
    else
        hoverable(button, "#FFFFFF14", "#FFFFFF38", function(hovered) button:setColor(hovered and accent or WHITE) end)
        button.onClick = function()
            clearHover()
            addWindow:hide()
            add(choice.kind)
        end
    end
end

openAdd = function()
    fila.note = nil
    trace("abrindo janela de adicionar")
    addWindow:show()
    addWindow:raise()
    addWindow:focus()
end

trace("botoes de passo criados")
window.startButton.onClick = function()
    fila.note = nil
    if fila.running then stopQueue() else startQueue() end
    update()
end
window.skipButton.onClick = function() skipStep() update() end

macro(1000, function()
    if window:isVisible() then update() end
end)

UI.Button("FILA DIARIA", function()
    trace("abrindo painel")
    rebuild()
    window:show()
    window:raise()
    window:focus()
end)

trace("carregamento completo")
-- ---------------------------------------------------------------- usado pelo controle remoto (zz_CmultiControle.lua)
local home = nil               -- volta ao DP fora da fila: { state, why, since, off }

local function atHome()
    local pos, label = player:getPosition(), currentLabel()
    return near(pos, TOWN, HOME_NEAR) or ((label == "descanso" or label == "healingstamina") and near(pos, TOWN, 40))
end

local function goHome()
    if fila.running then return false, "a fila esta rodando" end
    run = {}
    if near(player:getPosition(), TOWN, HOME_NEAR) then
        home = { state = "ok" }
        return true
    end
    if startHome() then
        home = { state = "andando", since = now, off = 0 }
    elseif near(player:getPosition(), TOWN, 40) then      -- perto do DP e fora de rota: anda ate la
        run.since, run.walkAt = now, 0
        home = { state = "andando", walk = true }
    else
        return false, "nao sei voltar ao DP daqui"
    end
    return true
end

local function cancelHome()
    if home and home.state == "andando" then
        home = nil
        if SaidaCave then SaidaCave.stop() end
        CaveBot.setOff()
    end
end

local function homeFail(why)
    if SaidaCave then SaidaCave.stop() end
    home = { state = "falhou", why = why }
end

macro(500, function()
    if not home or home.state ~= "andando" then return end
    if fila.running then return homeFail("a fila foi iniciada na mao") end
    if home.walk then
        local result = walkTown()
        if result == "arrived" then home = { state = "ok" } elseif result then homeFail("nao consegui chegar ao DP") end
        return
    end
    if atHome() then
        if SaidaCave then SaidaCave.stop() end
        CaveBot.setOff()
        TargetBot.setOff()
        home = { state = "ok" }
        return
    end
    home.off = CaveBot.isOff() and (home.off + 1) or 0
    if home.off > OFF_TICKS then return homeFail("CaveBot desligado na volta") end
    if now - home.since > HOME_TIMEOUT then
        CaveBot.setOff()
        return homeFail("nao cheguei ao DP em 20 min")
    end
    leaveHunt()
end)

-- continua a fila do passo em que parou, sem refazer os anteriores
local function resumeQueue(index)
    if fila.running or not index or not fila.steps[index] then return false end
    cancelHome()
    takeSnapshot()
    for i = index, #fila.steps do fila.results[i] = nil end
    fila.index, fila.running, fila.status, fila.note = index, true, "rodando", nil
    run = {}
    warn("[Fila] continuando do passo " .. index .. ".")
    update()
    return true
end

-- mudancas na lista pedidas de fora: com a fila rodando, so os passos depois do atual
local function editList(index, kind)
    local step = fila.steps[index]
    if not step or step.type ~= kind then return nil, "a lista mudou: abra de novo" end
    if locked(index) then return nil, "passo atual ou ja feito: pare a fila" end
    return step
end

local function changed()
    if not fila.running then fila.results = {} end
    rules:hide()
    rebuild()
    return true
end

local function addStep(kind, profile)
    if not TYPES[kind] then return false, "passo desconhecido" end
    if kind == "farm" and not profileExists(profile) then return false, "rota nao encontrada" end
    if kind == "bijuu" then
        if bijuuIndex(fila.steps) then return false, "a fila ja tem o passo Auto Selar Bijuu" end
        local ok, why = true, nil
        if BijuuSelo then ok, why = BijuuSelo.canSeal() end
        if not ok then return false, why end
    end
    local at = insertPosition(kind)
    if fila.running and at <= fila.index then return false, "pare a fila para adicionar este passo" end
    local step = newStep(kind)
    if kind == "farm" then step.profile = profile end
    table.insert(fila.steps, at, step)
    return changed()
end

local function removeStep(index, kind)
    local step, why = editList(index, kind)
    if not step then return false, why end
    table.remove(fila.steps, index)
    return changed()
end

local function moveStep(index, delta, kind)
    local step, why = editList(index, kind)
    if not step then return false, why end
    local other = index + delta
    if other < 1 or other > #fila.steps or (fila.running and other <= fila.index) then return false, "nao da para mover para ai" end
    local trial = {}
    for i, value in ipairs(fila.steps) do trial[i] = value end
    table.remove(trial, index)
    table.insert(trial, other, step)
    if not orderOk(trial) then return false, "a bijuu fica no fim: so rotas de farm podem ficar depois dela" end
    table.remove(fila.steps, index)
    table.insert(fila.steps, other, step)
    return changed()
end

local function info()
    local steps = {}
    for index, step in ipairs(fila.steps) do
        steps[index] = { type = step.type, profile = step.profile, name = TYPES[step.type].name }
    end
    return { running = fila.running == true, index = fila.index, steps = steps }
end

FilaDiaria = {
    running = function() return fila.running == true end,
    start = function() cancelHome() startQueue() update() return fila.running == true end,
    skip = function() skipStep() update() end,
    add = addStep,
    remove = removeStep,
    move = moveStep,
    info = info,
    farms = farmProfiles,
    stop = function() stopQueue() update() end,
    resume = resumeQueue,
    goHome = goHome,
    cancelHome = cancelHome,
    homeState = function() if not home then return "falhou", "interrompido" end return home.state, home.why end,
    skipping = function() return fila.running == true and run.skipping == true end,
    skipArrived = function() if run.skipping then run.arrived = true end end,
    step = function() return fila.running and fila.steps[fila.index] and TYPES[fila.steps[fila.index].type].name or nil end,
    index = function() return fila.index end,
    count = function() return #fila.steps end,
}
