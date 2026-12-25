-- Rotas de farm (FARM<Mob>): hunt sem fim com bless, hospital, Kamui, conferencia de viagem e
-- volta para encher stamina. Independe do Battle Pass (so usa os trechos de BPBlocks).
-- RotaAuto.jumped / RotaAuto.door conferem jumps, escadas e portas (rotas FARM e TASK).
-- RotaAuto.npcWindow viaja pelas janelas do Minorax / Fukaku.

local TOWN = { x = 1026, y = 916, z = 7 }
local HOSPITAL = { x = 1077, y = 913, z = 7 }
local KAMUI = { x = 1863, y = 264, z = 6 }
local REST = { x = 996, y = 950, z = 7 }
local FULL_STAMINA = 2520    -- 42h
local AREA_MARGIN = 30
local JUMP_TRIES = 20
local DOOR_USES = 5          -- cliques por rodada antes de voltar ao ponto da porta
local DOOR_ROUNDS = 4
local CONFIG = 'config:{"walkDelay":10,"ping":100,"useDelay":400,"mapClickDelay":100}'

-- caminho ate o ponto de descanso e de volta (mesmos pontos das rotas Zetsu / Zyhan)
local TO_REST = {
    "goto:1021,915,7", "goto:1014,913,7", "goto:1013,919,7", "goto:1015,925,7", "goto:1015,931,7",
    "goto:1010,937,7", "goto:1009,943,7", "goto:1009,949,7", "goto:1009,955,7", "goto:1003,959,7",
    "goto:1000,953,7", "goto:1000,950,7,0", "goto:995,949,7",
}
local FROM_REST = {
    "goto:998,950,7,0", "goto:1000,956,7", "goto:1006,960,7", "goto:1012,959,7", "goto:1012,953,7",
    "goto:1012,947,7", "goto:1013,941,7", "goto:1013,935,7", "goto:1013,929,7", "goto:1015,923,7",
    "goto:1015,917,7", "goto:1021,915,7", "goto:1027,916,7",
}

local areas, travelTries, jumpTries, doorTries = {}, {}, {}, {}

local function gap(a, b)
    return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

local function near(pos, point, range)
    return pos.z == point.z and gap(pos, point) <= range
end

local function alarm(message)
    warn("[Rota farm] " .. message)
    pcall(playSound, "/sounds/alarm.ogg")
end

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
    if tryRecover(reason, "Rota farm") then return true end
    alarm(reason .. " CaveBot desligado.")
    CaveBot.setOff()
    return "retry"
end

-- ---------------------------------------------------------------- jumps
RotaAuto = {}

-- depois dos "jump": se continua no andar de partida, perto da parede, volta ao label e repete.
-- Morte, Kamui ou queda em outro lugar seguem a rota normalmente.
function RotaAuto.jumped(from, to, label, retries)
    local pos = player:getPosition()
    local landed = pos.z == to.z and (from.z ~= to.z or gap(pos, to) < gap(pos, from))
    if landed or not near(pos, from, 8) then
        jumpTries[label] = nil
        return true
    end
    if retries < 2 then
        CaveBot.delay(400)
        return "retry"
    end
    jumpTries[label] = (jumpTries[label] or 0) + 1
    if jumpTries[label] >= JUMP_TRIES then
        jumpTries[label] = nil
        alarm(label .. " falhou " .. JUMP_TRIES .. " vezes. Confira o personagem.")
        return true
    end
    CaveBot.gotoLabel(label)
    return true
end

-- porta: so clica se estiver fechada (clicar numa aberta fecharia). Alguem no vao = aberta.
function RotaAuto.door(door, label, retries)
    local pos = player:getPosition()
    if not near(pos, door, 7) then   -- morte / Kamui: segue a rota
        doorTries[label] = nil
        return true
    end
    local tile = g_map.getTile(door)
    if tile and (tile:hasCreature() or tile:isWalkable()) then
        doorTries[label] = nil
        return true
    end
    if tile and near(pos, door, 1) and retries < DOOR_USES then
        use(tile:getTopUseThing())
        CaveBot.delay(800)
        return "retry"
    end
    doorTries[label] = (doorTries[label] or 0) + 1
    if doorTries[label] >= DOOR_ROUNDS then
        doorTries[label] = nil
        alarm(label .. " nao abriu. Confira o personagem.")
        return true
    end
    CaveBot.gotoLabel(label)
    return true
end

-- ---------------------------------------------------------------- janelas de NPC (Minorax / Fukaku)
local WINDOW_NPC = { minorax = "minorax", fukakuhunt = "fukaku" }
local NPC_RANGE = 4
local WINDOW_MS = 4000     -- esperando o NPC aparecer ou a janela abrir
local READY_MS = 1000      -- janela carregada antes de apertar
local TRAVEL_WAIT = 5000   -- esperando o teleporte
local PZ_MS = 5000         -- em batalha: espera antes de tentar de novo
local WINDOW_TRIES = 3
local PZ_TRIES = 24
local windowState = {}

local function windowNpc(part)
    local origin = player:getPosition()
    for _, creature in ipairs(getSpectators()) do
        local pos = creature:getPosition()
        if creature:isNpc() and creature:getName():lower():find(part, 1, true) and pos and near(origin, pos, NPC_RANGE) then
            return creature
        end
    end
    return nil
end

-- aperta o botao da janela (mesma funcao do clique) e so segue quando chegar em "to"
function RotaAuto.npcWindow(key, action, to, retries)
    local ok, npcs = pcall(function() return modules.game_npc end)
    local ready = ok and npcs and type(npcs[key]) == "table" and type(npcs[key .. "Act"]) == "function"
        and type(npcs[key .. "Close"]) == "function"
    local state = windowState[key]

    local function done()
        windowState[key] = nil
        return true
    end

    local function fail(reason)
        windowState[key] = nil
        return routeFail(reason)
    end

    if near(player:getPosition(), to, 5) then
        if ready and npcs[key].active == true then npcs[key .. "Close"]() end
        return done()
    end
    if not ready then return fail("janela " .. key .. " nao acessivel.") end

    if not state or retries == 0 or now - state.last > 3000 then
        state = { phase = "find", since = now, tries = 0, waits = 0 }
        windowState[key] = state
    end
    state.last = now
    CaveBot.delay(200)

    local function go(phase)
        state.phase, state.since = phase, now
    end

    if state.phase == "find" then
        local creature = windowNpc(WINDOW_NPC[key])
        if creature then
            state.tries = state.tries + 1
            state.oldData = npcs[key].data
            NPC.say("hi " .. creature:getName())
            go("open")
        elseif now - state.since > WINDOW_MS then
            return fail("NPC " .. WINDOW_NPC[key] .. " nao esta por perto.")
        end

    elseif state.phase == "open" then
        local data = npcs[key].data
        if npcs[key].active == true and type(data) == "table" and data ~= state.oldData then
            go("press")
        elseif now - state.since > WINDOW_MS then
            if state.tries >= WINDOW_TRIES then return fail("a janela " .. key .. " nao abriu.") end
            NPC.say("bye")
            go("find")
        end

    elseif state.phase == "press" then
        if now - state.since < READY_MS then return "retry" end
        local data = npcs[key].data
        if npcs[key].active ~= true or type(data) ~= "table" then
            if state.tries >= WINDOW_TRIES then return fail("a janela " .. key .. " fechou antes da viagem.") end
            go("find")
        elseif data.pzLocked then
            state.waits = state.waits + 1
            if state.waits >= PZ_TRIES then return fail("em batalha por tempo demais para viajar.") end
            state.tries = 0
            npcs[key .. "Close"]()
            go("pz")
        elseif (key == "minorax" and data.fukakuOk == false)
            or (key == "fukakuhunt" and data.status ~= nil and data.status ~= "ready") then
            return fail("este personagem nao tem acesso (saga do Pain).")
        else
            npcs[key .. "Act"](action)
            go("travel")
        end

    elseif state.phase == "travel" then
        if now - state.since > TRAVEL_WAIT then
            if state.tries >= WINDOW_TRIES then return fail("a viagem pela janela " .. key .. " nao aconteceu.") end
            npcs[key .. "Close"]()
            go("find")
        end

    elseif state.phase == "pz" then
        if now - state.since > PZ_MS then go("find") end
    end
    return "retry"
end

-- ---------------------------------------------------------------- montagem da rota
local function parseRoute(text)
    local actions, tail, block, inTail = {}, {}, nil, false
    for line in (text:gsub("\r\n", "\n") .. "\n"):gmatch("(.-)\n") do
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

local function labelIndex(actions, label)
    for i, action in ipairs(actions) do
        if action.kind == "label" and action.value:lower() == label then return i end
    end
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
                for j = stop + 1, last do
                    if actions[j].kind ~= "goto" then break end
                    local pos = position(actions[j])
                    if pos and gap(pos, previous) > 40 then arrival = j break end
                end
            end
            local label = nil
            if arrival then
                counter.n = counter.n + 1
                label = "farmNPC" .. counter.n
                out[#out + 1] = "label:" .. label
            end
            for k = i, stop do append(out, actions[k].lines) end
            if arrival then
                local point = position(actions[arrival])
                out[#out + 1] = "delay:1500"
                appendFunction(out, "return FarmRoute.arrive({x=" .. point.x .. ", y=" .. point.y .. ", z=" .. point.z
                    .. "}, \"" .. label .. "\", retries)")
                i = arrival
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

FarmRoute = {}

-- monta a rota de farm a partir da gravacao; minStamina em minutos. Devolve o texto ou nil e o motivo
function FarmRoute.build(raw, minStamina)
    if not BPBlocks then return nil, "faltam os trechos de hospital e Kamui" end
    local actions, tail = parseRoute(raw)
    if not actions then return nil, tail end
    local first, hunt, back = labelIndex(actions, "inicio"), labelIndex(actions, "hunt"), labelIndex(actions, "voltar")
    if first ~= 1 or not hunt or not back or not (first < hunt and hunt < back) then
        return nil, "a gravacao precisa de label inicio, hunt e voltar, nesta ordem"
    end
    local start, finish = nil, nil
    for i = first + 1, hunt - 1 do start = start or position(actions[i]) end
    for i = #actions, back + 1, -1 do finish = finish or position(actions[i]) end
    if not start or not near(start, TOWN, 30) then return nil, "a rota nao comeca em 1026,916,7" end
    if not finish or not near(finish, TOWN, 30) then return nil, "o retorno nao termina em 1026,916,7" end
    local huntGotos = 0
    for i = hunt + 1, back - 1 do
        if position(actions[i]) then huntGotos = huntGotos + 1 end
    end
    if huntGotos < 2 then return nil, "o trecho hunt precisa ter a volta da cave" end

    local limit = tostring(math.floor(minStamina))
    local out, counter = { "label:inicio" }, { n = 0 }
    appendFunction(out, "return FarmRoute.start()")
    out[#out + 1] = "label:Hospital"
    append(out, BPBlocks.hospital)
    appendFunction(out, "if getDistanceBetween(player:getPosition(), {x=1025, y=915, z=7}) <= 10 then",
        "  gotoLabel(\"viagem\")", "end", "return true")
    out[#out + 1] = "delay:2000"
    out[#out + 1] = "gotolabel:Hospital"
    out[#out + 1] = "label:viagem"
    appendFunction(out, "return FarmRoute.beforeTravel(" .. limit .. ")")
    appendSection(out, actions, first + 1, hunt - 1, counter)
    out[#out + 1] = "label:hunt"
    appendFunction(out, "TargetBot.setOn()", "return true")
    for i = hunt + 1, back - 1 do append(out, actions[i].lines) end
    append(out, BPBlocks.kamuiCheck)
    appendFunction(out, "return FarmRoute.lap(" .. limit .. ")")
    out[#out + 1] = "label:voltar"
    appendFunction(out, "TargetBot.setOff()", "return true")
    appendSection(out, actions, back + 1, #actions, counter)
    out[#out + 1] = "goto:1026,916,7"
    appendFunction(out, "return FarmRoute.backInTown()")
    out[#out + 1] = "label:descanso"
    append(out, TO_REST)
    out[#out + 1] = "label:healingstamina"
    appendFunction(out, "if stamina() < " .. FULL_STAMINA .. " then gotoLabel(\"healingstamina\") return false end",
        "return true")
    out[#out + 1] = "delay:500"
    append(out, FROM_REST)
    out[#out + 1] = "gotolabel:viagem"
    out[#out + 1] = "label:Kamui"
    append(out, BPBlocks.kamuiPath)
    out[#out + 1] = "delay:2000"
    out[#out + 1] = "gotolabel:inicio"
    if #tail == 0 then tail = { CONFIG } end
    append(out, tail)
    while out[#out] == "" do table.remove(out) end
    return table.concat(out, "\n") .. "\n"    -- so LF: o bot nao le CR
end

-- ---------------------------------------------------------------- execucao
local function routeArea()
    local profile = CaveBot.getCurrentProfile()
    if not profile then return nil end
    if areas[profile] then return areas[profile] end
    local actions = parseRoute(g_resources.readFileContents(configDir .. "/cavebot_configs/" .. profile .. ".cfg"))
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

local function where()
    local pos = player:getPosition()
    if not pos then return "?" end
    if near(pos, TOWN, 12) then return "town" end
    if near(pos, REST, 8) then return "rest" end
    if near(pos, HOSPITAL, 20) then return "hospital" end
    local area = routeArea()
    if area and area.z[pos.z] and pos.x >= area.x1 and pos.x <= area.x2 and pos.y >= area.y1 and pos.y <= area.y2 then
        return "cave"
    end
    if gap(pos, KAMUI) <= 150 then return "kamui" end
    return "?"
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

-- ---------------------------------------------------------------- elo exigido pela entrada da cave
-- Akaname e Akamanto usam a mesma entrada: so passa quem e Anbu ou mais. O elo vem do comando "!elo"
-- ("... +25 de forca extra por ser um Anbu."). Anbu confirmado vale 12 h; sem resposta em 3 tentativas segue sem bloquear.
EloGate = {}
local ELO_MOBS = { akaname = true, akamanto = true }
local ELO_OK_S, ELO_ASK_MS, ELO_ASKS = 12 * 3600, 4000, 3
local elo = { askAt = -100000, tries = 0, answerAt = -1, ok = nil, rank = nil }
local eloBlockedProfile, eloWarned = nil, false

local function eloKey(text)
    return (tostring(text or ""):lower():gsub("^farm", ""):gsub("^task", ""):gsub("[^a-z]", ""))
end

function EloGate.requires(text) return ELO_MOBS[eloKey(text)] == true end
function EloGate.rank() return elo.rank end

local function eloText(text)
    local rank = tostring(text):lower():match("extra por ser uma?%s+([a-z ]+)")
    if not rank then return end
    rank = rank:gsub("%s+$", "")
    elo.rank = rank
    elo.ok = (rank:find("anbu", 1, true) or rank:find("oinin", 1, true) or rank:find("sannin", 1, true)
        or rank:find("kage", 1, true)) ~= nil
    elo.answerAt = now
    if elo.ok then storage.eloGate = { ok = true, at = os.time(), rank = rank } end
end
onTextMessage(function(mode, text) eloText(text) end)
onTalk(function(name, level, mode, text)
    if name ~= player:getName() then eloText(text) end
end)

-- "ok" | "no" (nao e Anbu) | "wait" (esperando a resposta do !elo) | "unknown" (sem resposta: nao bloqueia)
function EloGate.check(name)
    if not EloGate.requires(name) then return "ok" end
    local saved = storage.eloGate
    if type(saved) == "table" and saved.ok and os.time() - (saved.at or 0) < ELO_OK_S then return "ok" end
    if elo.tries > 0 and now - elo.askAt > 120000 then elo.tries = 0 end      -- consulta antiga: pergunta de novo
    if elo.tries > 0 and elo.answerAt >= elo.askAt then return elo.ok and "ok" or "no" end
    if elo.tries >= ELO_ASKS and now - elo.askAt >= ELO_ASK_MS then return "unknown" end
    if elo.tries == 0 or now - elo.askAt >= ELO_ASK_MS then
        elo.tries, elo.askAt = elo.tries + 1, now
        say("!elo")
    end
    return "wait"
end

function EloGate.why(name)
    return tostring(name):gsub("^FARM", ""):gsub("^TASK", "") .. " exige o elo Anbu e o personagem e " .. tostring(elo.rank or "?")
end

-- rotas FARM (Fila e manual): antes da viagem confere o elo; sem Anbu desliga a rota no DP
function FarmRoute.eloBlocked(profile)
    eloBlockedProfile = profile
    alarm(EloGate.why(profile) .. ". Nao da para fazer essa rota; personagem parado no DP. CaveBot desligado.")
    CaveBot.setOff()
    TargetBot.setOff()
    return "retry"
end
function FarmRoute.blockedBy(profile) return eloBlockedProfile ~= nil and eloBlockedProfile == profile end
function FarmRoute.blockedWhy() return eloBlockedProfile and EloGate.why(eloBlockedProfile) or nil end

-- Ao reiniciar o bot a posicao ou o perfil podem demorar a carregar: so desliga depois de START_WAIT.
local startWait, START_WAIT = nil, 10000

function FarmRoute.start()
    areas, travelTries, jumpTries = {}, {}, {}
    eloBlockedProfile, eloWarned = nil, false
    local place = where()
    if place ~= "?" then startWait = nil end
    if place == "kamui" then CaveBot.gotoLabel("Kamui") return true end
    if place == "cave" then CaveBot.gotoLabel("hunt") return true end
    if place == "hospital" then CaveBot.gotoLabel("Hospital") return true end
    if place == "town" then CaveBot.gotoLabel("viagem") return true end
    if place == "rest" then CaveBot.gotoLabel("healingstamina") return true end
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

function FarmRoute.beforeTravel(minStamina)
    -- Auto Task Zoltan pediu para voltar: ja esta em Konoha, para aqui
    if ZoltanTask and ZoltanTask.leaving() then
        ZoltanTask.arrived()
        CaveBot.setOff()
        TargetBot.setOff()
        return true
    end
    -- Fila diaria: passo pulado, o personagem ja voltou para Konoha: para aqui em vez de ir para a cave de novo
    if FilaDiaria and FilaDiaria.skipping() then
        FilaDiaria.skipArrived()
        CaveBot.setOff()
        TargetBot.setOff()
        return true
    end
    -- Akaname / Akamanto: a entrada da cave exige Anbu
    local profile = tostring(CaveBot.getCurrentProfile() or "")
    if EloGate.requires(profile) then
        local verdict = EloGate.check(profile)
        if verdict == "wait" then
            CaveBot.delay(500)
            return "retry"
        end
        if verdict == "no" then return FarmRoute.eloBlocked(profile) end
        if verdict == "unknown" and not eloWarned then
            eloWarned = true
            warn("[Rota farm] o !elo nao respondeu; seguindo sem conferir o elo Anbu.")
        end
    end
    if stamina() < minStamina then
        CaveBot.gotoLabel("descanso")
        return true
    end
    return true      -- o TargetBot no caminho e decidido por "Target no caminho" (abaixo)
end

function FarmRoute.arrive(point, label, retries)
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

-- fim de cada volta: continua, volta para encher stamina ou recomeca se saiu da cave
function FarmRoute.lap(minStamina)
    if ZoltanTask and ZoltanTask.leaving() and where() == "cave" then
        CaveBot.gotoLabel("voltar")
        return true
    end
    if where() ~= "cave" then
        CaveBot.gotoLabel("inicio")
    elseif stamina() < minStamina then
        warn("[Rota farm] stamina baixa: voltando para a cidade.")
        CaveBot.gotoLabel("voltar")
    else
        CaveBot.gotoLabel("hunt")
    end
    return true
end

function FarmRoute.backInTown()
    -- Fila diaria: passo pulado termina ao chegar na cidade (sem ir descansar para encher a stamina)
    if FilaDiaria and FilaDiaria.skipping() and near(player:getPosition(), TOWN, 12) then
        FilaDiaria.skipArrived()
        CaveBot.setOff()
        TargetBot.setOff()
        return true
    end
    if ZoltanTask and ZoltanTask.leaving() and near(player:getPosition(), TOWN, 12) then
        ZoltanTask.arrived()
        CaveBot.setOff()
        TargetBot.setOff()
        return true
    end
    if not near(player:getPosition(), TOWN, 12) then CaveBot.gotoLabel("inicio") end
    return true
end

-- ---------------------------------------------------------------- Target no caminho
-- Rotas FARM, TASK, NPC e Hagoromo: TargetBot desligado do NPC de viagem ate a cave e na volta; ligado na hunt.
-- Nos mobs abaixo fica ligado o percurso todo. So age ao MUDAR de trecho (a defesa contra cerco continua valendo).
local TARGET_ALWAYS = { vampire = true, vampiremutated = true, blackdeath = true, ultimateskeleton = true, doragon = true }
local road = { profile = nil, hunt = nil, back = nil, zone = nil }

-- "hunt" / "road" do waypoint atual (nil = rota sem hunt/voltar), e se o mob usa Target o tempo todo
local function routeZone()
    local profile = tostring(CaveBot.getCurrentProfile() or "")
    local mob = profile:match("^FARM(.+)$") or profile:match("^TASK(.+)$") or profile:match("^NPC(.+)$")
        or profile:match("^Hagoromo(.+)$")
    local list = CaveBot.actionList
    local focused = mob and list and list:getFocusedChild()
    if not focused then return nil end
    if road.profile ~= profile or not road.hunt or list:getChildIndex(road.hunt) < 1 then
        road.profile, road.hunt, road.back, road.zone = profile, nil, nil, nil
        for _, child in ipairs(list:getChildren()) do
            if child.action == "label" then
                local name = tostring(child.value):lower()
                if name == "hunt" then road.hunt = child elseif name == "voltar" then road.back = child end
            end
        end
    end
    if not road.hunt or not road.back then return nil end
    local index = list:getChildIndex(focused)
    local inHunt = index >= list:getChildIndex(road.hunt) and index < list:getChildIndex(road.back)
    return inHunt and "hunt" or "road", TARGET_ALWAYS[mob:lower():gsub("_", "")] == true
end

macro(250, function()
    if CaveBot.isOff() then road.zone = nil return end
    local zone, always = routeZone()
    if not zone then return end
    if always then
        if TargetBot.isOff() then TargetBot.setOn() end
    elseif zone ~= road.zone and zone == "road" then
        TargetBot.setOff()
    end
    road.zone = zone
end)

-- ---------------------------------------------------------------- preso entre monstros
-- No caminho de volta o TargetBot fica desligado de proposito (para andar rapido). Se o personagem ficar PARADO por 3 s
-- com um monstro colado E sem saida livre (no maximo 1 SQM vizinho andavel e sem criatura: cerco, corredor fechado),
-- liga o TargetBot para abrir caminho e so volta ao normal 3 s depois de liberar. Parado com saidas livres em volta
-- (calculando a rota, esperando delay) nao conta; so depois de 10 s parado com monstro colado liga mesmo assim.
FarmRoute.fighting = false
local trapSince, trapPos, clearSince = nil, nil, nil
local TRAP_MS, TRAP_LONG_MS, TRAP_EXITS = 3000, 10000, 1

-- SQMs vizinhos por onde o personagem poderia sair: andaveis e sem criatura
local function freeExits(me)
    local count = 0
    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                local tile = g_map.getTile({ x = me.x + dx, y = me.y + dy, z = me.z })
                if tile and tile:isWalkable() and #tile:getCreatures() == 0 then count = count + 1 end
            end
        end
    end
    return count
end

macro(500, function()
    if CaveBot.isOff() or isInPz() then
        trapSince, FarmRoute.fighting, clearSince = nil, false, nil
        return
    end
    local me = player:getPosition()
    if not me then return end
    local function adjacentMonsters()
        local count = 0
        for _, creature in ipairs(getSpectators()) do
            if creature:isMonster() then
                local at = creature:getPosition()
                if at and at.z == me.z and gap(at, me) <= 1 then count = count + 1 end
            end
        end
        return count
    end
    if FarmRoute.fighting then
        if TargetBot.isOff() then TargetBot.setOn() end
        if adjacentMonsters() == 0 then
            clearSince = clearSince or now
            if now - clearSince >= 3000 then
                FarmRoute.fighting, clearSince = false, nil
                local zone, always = routeZone()
                if zone == "road" and not always then TargetBot.setOff() end   -- cerco desfeito: segue o caminho
            end
        else
            clearSince = nil
        end
        return
    end
    if TargetBot.isOn() then trapSince = nil return end
    local same = trapPos and trapPos.x == me.x and trapPos.y == me.y and trapPos.z == me.z
    if not same then trapPos, trapSince = me, now end
    local stopped = trapSince and now - trapSince or 0
    if stopped >= TRAP_MS and adjacentMonsters() >= 1 and (stopped >= TRAP_LONG_MS or freeExits(me) <= TRAP_EXITS) then
        FarmRoute.fighting, clearSince = true, nil
        TargetBot.setOn()
        warn("[Rota farm] preso entre monstros: TargetBot ligado para abrir caminho.")
    end
end)
