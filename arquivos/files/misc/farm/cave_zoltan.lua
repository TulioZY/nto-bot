-- Auto Task Zoltan (task de fama), 100% automatico: vai ao Zoltan (rota NPCZoltan), resgata, ativa a task aleatoria, descobre o
-- monstro com "!taskfama", vai para a cave dele e volta ao Zoltan quando liberar. Prazos: 6 h para completar, 8 h para resgatar e
-- pegar a proxima. Tudo fica salvo no storage (vale depois de fechar o cliente). Quando o horario da task nao e conhecido (task
-- pega na mao), o bot tenta o Zoltan e confere pelo !taskfama se saiu uma task nova; se nao saiu, tenta de novo mais tarde.

local ZOLTAN_POS = { x = 128, y = 1304, z = 6 }
local TOWN = { x = 1026, y = 916, z = 7 }
local TRAVEL = "NPCZoltan"
local TASK_S, CLAIM_S = 6 * 3600, 8 * 3600
local NPC_OP = 82
local RETRY_S, RETRY_APPROX_S = 1800, 3600   -- Zoltan nao liberou: nova tentativa em 30 min (1 h se o horario e estimado)

-- nome do mob (como aparece no jogo) e a rota de farm
local MOBS = {
    { "Akamanto", "FARMAkamanto" }, { "Akaname", "FARMAkaname" }, { "Araken", "FARMAraken" },
    { "Arak", "FARMAraken" }, { "Bikkubado", "FARMBikkubado" }, { "Hebi Shiro", "FARMHebiShiro" },
    { "Heishi", "FARMHeishi" }, { "Ibuki", "FARMIbuki" }, { "Iranki", "FARMIranki" },
    { "Jaakuna Tako", "FARMJaakunaTako" }, { "Keshin", "FARMKeshin" }, { "Mamushi", "FARMMamushi" },
    { "Miratsu", "FARMMiratsu" }, { "Ribaiasan", "FARMRibaiasan" }, { "Scorpion", "FARMScorpion" },
    { "Senchou", "FARMSenchou" }, { "Supreme Sand", "FARMSupremeSand" }, { "Tsuyoi Kyojin", "FARMTsuyoiKyojin" },
    { "Ultimate Skeleton", "FARMUltimateSkeleton" }, { "Vampire", "FARMVampire" },
    { "Vampire Mutated", "FARMVampireMutated" }, { "Wamu", "FARMWamu" }, { "Zyhan", "FARMZyhan" },
}

local function norm(name)
    return (tostring(name):lower():gsub("[^a-z]", ""):gsub("s$", ""))
end

local byKey = {}
for _, mob in ipairs(MOBS) do byKey[norm(mob[1])] = mob end
byKey.jaakuna = byKey.jaakunatako

storage.zoltanTask = type(storage.zoltanTask) == "table" and storage.zoltanTask or {}
local db = storage.zoltanTask
db.history = type(db.history) == "table" and db.history or {}
db.totals = type(db.totals) == "table" and db.totals or { tasks = 0, kills = 0, points = 0 }
if db.totalsVersion ~= 2 then   -- a contagem antiga nao incluia a task que ja estava em andamento
    db.totals.kills, db.totals.points, db.totalsVersion = 0, 0, 2
end

local leaving = false      -- pedimos para a rota voltar para Konoha
local expectOn = false     -- ligamos o CaveBot e ele nao deveria desligar sozinho
local step, stepAt = nil, 0   -- conversa com o Zoltan
local message = ""
local bootAt = now
local ASK_MS, ASK_TRIES = 4000, 3
local askAt, asks = 0, 0    -- consultas "!taskfama"
local rate = nil            -- { key, t, kills }: base do calculo de abates por hora desta sessao
local manualAt = -100000    -- clique em "Atualizar task": a resposta aparece no topo do painel

-- pontos de graduacao: 1 a cada N abates (N vem do proprio !taskfama; Premium = 4)
local function pointsFor(kills)
    return math.floor((kills or 0) / (tonumber(db.per) or 4))
end

-- total de pontos de uma task completa (ja inclui os pontos dos abates), pelo tipo de conta (que aparece na taxa do !taskfama): Free 1 a cada 5 = 150,
-- Premium 1 a cada 4 = 175, Boost graduacao 1 a cada 3 = 249
local REWARD = { [5] = 150, [4] = 175, [3] = 249 }
local ACCOUNT = { [5] = "Free", [4] = "Premium", [3] = "Boost graduacao" }
local function reward() return REWARD[tonumber(db.per) or 4] or 175 end

ZoltanTask = {}

local function rec() return type(db.task) == "table" and db.task or nil end

local function say_(text)
    message = text
    warn("[Zoltan] " .. text)
end

local function pause(reason, state)
    db.running, db.runState = false, state or "failed"     -- runState: usado pela Fila diaria
    db.failWhy = reason
    leaving, expectOn, step, db.pending = false, false, nil, nil
    say_("Parado: " .. reason)
end

-- uma task so (pega, faz, volta para o DP e para) ou modo infinito. Pela Fila diaria e sempre uma so.
local function single() return db.forceSingle == true or db.infinite ~= true end

local function finish(text)
    db.running, db.runState = false, "done"
    leaving, expectOn, step, db.pending = false, false, nil, nil
    say_(text)
end

local function dist(pos, point)
    if pos.z ~= point.z then return 9999 end
    return math.max(math.abs(pos.x - point.x), math.abs(pos.y - point.y))
end

local function profile() return tostring(CaveBot.getCurrentProfile() or "") end

-- chamado pelas rotas FARM (zz_RotaFarm)
function ZoltanTask.leaving() return leaving end
function ZoltanTask.arrived()
    leaving, expectOn = false, false
end

local function atHome()
    local pos = player:getPosition()
    return pos and (dist(pos, TOWN) <= 40 or isInPz() and pos.z == TOWN.z and dist(pos, TOWN) <= 80)
end

local function startRoute(name)
    if not g_resources.fileExists(configDir .. "/cavebot_configs/" .. name .. ".cfg") then
        return pause("nao existe a rota " .. name)
    end
    leaving, expectOn = false, true
    CaveBot.setCurrentProfile(name)
    CaveBot.gotoLabel("inicio")
    CaveBot.setOn()
end

-- sai da rota atual: pede para voltar; retorna true quando ja esta livre para comecar outra
local function leaveRoute()
    if CaveBot.isOff() or atHome() then
        if not CaveBot.isOff() then CaveBot.setOff() end
        TargetBot.setOff()
        leaving, expectOn = false, false
        return true
    end
    if not leaving then
        leaving = true
        if profile() == TRAVEL then CaveBot.gotoLabel("voltar") end
    end
    return false
end

-- esta no Zoltan: volta para Konoha pela propria rota dele
local function goHome()
    if dist(player:getPosition(), ZOLTAN_POS) > 12 or not CaveBot.isOff() then return false end
    leaving, expectOn = true, true
    CaveBot.setCurrentProfile(TRAVEL)
    CaveBot.setOn()
    CaveBot.gotoLabel("voltar")
    return true
end

local function ask()
    if asks >= ASK_TRIES then return now - askAt < ASK_MS end
    if asks == 0 or now - askAt >= ASK_MS then
        asks, askAt = asks + 1, now
        say("!taskfama")
    end
    return true
end

local function send(action)
    local protocol = g_game.getProtocolGame()
    if not protocol then return false end
    return (pcall(function() protocol:sendSecureOpcode(NPC_OP, { npc = "zoltan", action = action }) end))
end

local function closeWindow()
    if modules.game_npc and modules.game_npc.closeZoltan then pcall(modules.game_npc.closeZoltan) end
end

local function mobName(task)
    return byKey[task.mob] and byKey[task.mob][1] or task.name or "monstro nao reconhecido"
end

-- ---------------------------------------------------------------- historico e totais
-- guarda a task que esta terminando (uma vez so)
local function archive()
    local task = rec()
    if not task or task.archived or not task.mob then return end
    task.archived = true
    local done = (task.kills or 0) >= (task.total or 500)
    if done then db.totals.tasks = db.totals.tasks + 1 end
    db.totals.kills = db.totals.kills + (task.kills or 0)
    db.totals.points = db.totals.points + (done and reward() or pointsFor(task.kills))
    table.insert(db.history, 1, { day = os.date("%d/%m %H:%M"), mob = mobName(task),
        kills = task.kills or 0, total = task.total or 500, points = (done and reward() or pointsFor(task.kills)) })
    while #db.history > 6 do table.remove(db.history) end
end

-- ---------------------------------------------------------------- mensagens do jogo
local function adopt(key, kills, total, acceptedAt, approx)
    db.task = { mob = key, kills = kills, total = total, acceptedAt = acceptedAt, approx = approx or nil, updatedAt = os.time() }
    db.eloBlocked, db.eloWarned = nil, nil
    rate = nil
end

local function setCount(task, kills, total)
    task.updatedAt = os.time()
    task.kills, task.total = kills, total
end

-- "Voce finalizou sua task de fama. Eliminou um total de 500 Akamantos. Fale com Zoltan..." (so o inicio e garantido)
local function onFinished(text)
    if db.pending then return end    -- ainda e a task antiga: o Zoltan nao ativou outra
    local total, name = text:match("total de%s+(%d+)%s+([^%.]+)")
    local task = rec()
    if not task then
        local key = name and norm(name)
        adopt(byKey[key] and key or "?", 0, tonumber(total) or 500, os.time(), true)
        task = rec()
    end
    local goal = tonumber(total) or task.total or 500
    setCount(task, goal, goal)
end

-- "Sua task atualmente esta finalizada ou o tempo expirado, devera pegar uma nova task com o Npc Zoltan" (sem task ativa)
local function onEnded()
    if db.pending then return end            -- consulta logo apos ativar: o motor repete e decide
    local task = rec()
    if task then
        task.ended = true
    else
        asks, askAt = ASK_TRIES, now - ASK_MS  -- nada em andamento: vai direto ao Zoltan
    end
end

-- monstro sorteado que ainda nao tem rota: a task e registrada mesmo assim (conta abates e prazos), o bot avisa com o alarme
-- e nao sai cacando; espera no DP ate liberar a proxima
local function warnNoRoute(name)
    if db.warnedMob == name then return end
    db.warnedMob = name
    say_("Task sem rota cadastrada: " .. name .. ". Faca na mao ou aguarde a proxima.")
    pcall(playSound, "/sounds/alarm.ogg")
end

local function onProgress(name, kills, total)
    local key = norm(name)
    local task, pending = rec(), db.pending
    if pending then
        -- so vale como task NOVA se mudou o monstro ou a contagem recomecou
        if not task or task.mob ~= key or kills == 0 or kills < (task.kills or 0) then
            archive()
            adopt(key, kills, total, pending.sentAt)
            db.task.name = name
            db.pending, db.retryAt, db.worked = nil, nil, true
            closeWindow()
            if byKey[key] then
                db.warnedMob = nil
                say_("Task nova: " .. byKey[key][1] .. " (" .. kills .. "/" .. total .. ").")
            else
                db.warnedMob = nil
                warnNoRoute(name)
            end
        end
        return
    end
    if not task or task.ended or task.mob ~= key or kills + 20 < (task.kills or 0) then
        archive()
        adopt(key, kills, total, os.time(), true)   -- task pega na mao: horario desconhecido
        db.task.name = name
        if not byKey[key] then warnNoRoute(name) end
        return
    end
    setCount(task, kills, total)
end

local function onGameText(text)
    text = tostring(text)
    if text:find("finalizou sua task de fama", 1, true) then return onFinished(text) end
    if text:find("atualmente est.- finalizada") then return onEnded() end
    -- abate:     [Task Fama] Vampire Mutateds que ja eliminou [4/500].
    -- !taskfama: Voce atualmente deve abater a criatura vampire mutated, voce atualmente abateu 8 de um total de 500.
    local name, kills, total = text:match("%[Task Fama%]%s*(.-)%s*que j.-eliminou%s*%[(%d+)%s*/%s*(%d+)%]")
    if not name then
        name, kills, total = text:match("deve abater a criatura%s+(.-),.-abateu%s+(%d+)%s+de um total de%s+(%d+)")
    end
    if name then
        onProgress(name, tonumber(kills), tonumber(total))
        local task = rec()
        if task and now - manualAt < 8000 then
            message = "Atualizado: " .. (task.kills or 0) .. "/" .. (task.total or 500) .. " abates, +" .. pointsFor(task.kills) .. " pontos."
        end
        return
    end
    local per = text:match("ganha 1 ponto de gradua.-a cada%s+(%d+)")
    if per then db.per = tonumber(per) return end
end

onTextMessage(function(mode, text) onGameText(text) end)
onTalk(function(name, level, mode, text)
    if name ~= player:getName() then
        local said = tostring(text)
        if said:find("Task Fama", 1, true) or said:find("task de fama", 1, true) or said:find("deve abater a criatura", 1, true)
            or said:find("Sua task atualmente", 1, true)
            or said:find("ponto de gradua", 1, true) then
            onGameText(said)
        end
    end
end)

-- ---------------------------------------------------------------- motor
local function status_(task, time)
    local done = task and (task.kills or 0) >= (task.total or 500)
    local expired = task and (task.ended == true or (not task.approx and time >= task.acceptedAt + TASK_S))
    return done, expired
end

-- esta na hora de ir ao Zoltan?
local function due(task, time)
    if db.force then return true end
    if db.retryAt and time < db.retryAt then return false end
    if not task then return true end
    local done, expired = status_(task, time)
    if time >= task.acceptedAt + CLAIM_S then return true end
    return task.approx == true and (done or expired)   -- horario desconhecido e ja encerrada: tenta (e confere)
end

-- conversa no Zoltan: hi -> (resgatar) -> ativar -> conferir pelo !taskfama
local function talk()
    local task = rec()
    if step == nil then
        step, stepAt, db.force = "hi", now, nil
        say("hi")
    elseif step == "hi" and now - stepAt >= 2500 then
        if task and not send("claim_reward") then return pause("nao consegui pedir a recompensa") end
        step, stepAt = "start", task and now or now - 3000
    elseif step == "start" and now - stepAt >= 3000 then
        if not send("start_random") then return pause("nao consegui ativar a task") end
        db.pending = { sentAt = os.time() }
        asks, askAt = 0, now
        step, stepAt = "check", now
        message = "Task pedida ao Zoltan. Conferindo com !taskfama..."
    elseif step == "check" then
        if not db.pending then step = nil return end     -- confirmado em onProgress
        if now - stepAt < 3000 then return end
        if ask() then return end
        -- nao saiu task nova: ainda no prazo de espera (ou o comando falhou)
        db.pending, step = nil, nil
        db.retryAt = os.time() + (task and task.approx and RETRY_APPROX_S or RETRY_S)
        closeWindow()
        say_("O Zoltan ainda nao liberou uma task nova. Nova tentativa as " .. os.date("%H:%M", db.retryAt) .. ".")
    end
end

local function engine()
    if not db.running or now - bootAt < 5000 then return end
    if FilaDiaria and FilaDiaria.skipping and FilaDiaria.skipping() then return end   -- a Fila esta pulando este passo
    local task, time = rec(), os.time()

    -- CaveBot desligado sozinho (falha de rota ou voce desligou): para o automatico
    if expectOn and CaveBot.isOff() and not leaving then
        if profile() == TRAVEL and dist(player:getPosition(), ZOLTAN_POS) <= 3 then
            expectOn = false
        else
            return pause("CaveBot foi desligado.", "stopped")
        end
    end

    -- sem registro (primeiro uso): antes de ir ao Zoltan, ve se ja existe uma task em andamento
    if not task and step == nil and not db.retryAt and ask() then
        message = "Consultando a task atual..."
        return
    end

    -- modo "uma task": terminou (ou nao ha o que fazer agora) -> volta para Konoha e encerra
    if single() and step == nil then
        local done, expired = status_(task, time)
        local closed = task and (done or expired) and (db.worked or not due(task, time))
        local blocked = db.retryAt and time < db.retryAt and (not task or done or expired)
        if closed or blocked then
            message = "Encerrando: voltando para o DP..."
            if goHome() then return end
            if not CaveBot.isOff() then leaveRoute() return end
            if blocked and not closed then return finish("O Zoltan ainda nao liberou uma task nova. Parado no DP.") end
            local when = (task and not task.approx) and (" Resgate liberado as " .. os.date("%H:%M", task.acceptedAt + CLAIM_S) .. ".") or ""
            return finish((done and "Task concluida." or "Task encerrada.") .. " Parado no DP." .. when)
        end
    end

    if single() and step == nil and task and not byKey[task.mob] and not due(task, time) then
        if goHome() then return end
        if not CaveBot.isOff() then leaveRoute() return end
        finish("Task sem rota cadastrada (" .. mobName(task) .. "). Parado no DP.")
        db.runState = "failed"
        return
    end

    if step ~= nil or due(task, time) then
        if step ~= nil or dist(player:getPosition(), ZOLTAN_POS) <= 3 then
            if not CaveBot.isOff() then CaveBot.setOff() end
            TargetBot.setOff()
            expectOn, leaving = false, false
            return talk()
        end
        if profile() == TRAVEL and not CaveBot.isOff() and not leaving then return end   -- a caminho
        message = "Indo ao Zoltan..."
        if leaveRoute() then startRoute(TRAVEL) end
        return
    end

    local done, expired = status_(task, time)
    if not task or done or expired or not byKey[task.mob] then
        if not task then message = "Aguardando para tentar o Zoltan de novo."
        elseif done then message = "Task completa. Aguardando para resgatar."
        elseif expired then message = "Task encerrada (prazo). Aguardando para pegar a proxima."
        else message = "Task sem rota (" .. mobName(task) .. "). Aguardando a proxima." end
        if goHome() then return end
        if not CaveBot.isOff() and (profile() == TRAVEL or byKey[task and task.mob] and profile() == byKey[task.mob][2]) then
            leaveRoute()
        end
        return
    end

    local mob = byKey[task.mob]

    -- Akaname / Akamanto: a entrada da cave exige Anbu. Confere com !elo antes de ir; sem Anbu volta para o DP e encerra o passo
    if db.eloBlocked == task.mob then
        message = "Sem elo Anbu: voltando para o DP..."
        if goHome() then return end
        if not CaveBot.isOff() then leaveRoute() return end
        local why = EloGate and EloGate.why(mob[1]) or (mob[1] .. " exige o elo Anbu")
        finish("Task " .. mob[1] .. " nao pode ser feita: " .. why:gsub("^%S+ exige", "exige") .. ". Parado no DP.")
        db.runState, db.failWhy = "failed", why
        return
    end
    if profile() ~= mob[2] and EloGate and EloGate.requires(mob[1]) then
        local verdict = EloGate.check(mob[1])
        if verdict == "wait" then
            message = "Conferindo o elo (!elo)..."
            return
        end
        if verdict == "no" then
            db.eloBlocked = task.mob
            say_("Nao posso fazer a task " .. mob[1] .. ": " .. EloGate.why(mob[1]) .. ". Voltando para o DP.")
            pcall(playSound, "/sounds/alarm.ogg")
            return
        end
        if verdict == "unknown" and db.eloWarned ~= task.mob then
            db.eloWarned = task.mob
            say_("O !elo nao respondeu; seguindo sem conferir o elo Anbu.")
        end
    end

    if profile() == mob[2] and not CaveBot.isOff() and not leaving then
        expectOn, db.worked = true, true
        -- horario desconhecido: confere de tempos em tempos se a task ainda vale
        if task.approx and now - askAt >= 900000 then
            askAt = now
            say("!taskfama")
        end
        message = "Cacando " .. mob[1] .. "."
        return
    end
    if goHome() then
        message = "Voltando do Zoltan para Konoha..."
        return
    end
    message = "Indo para a cave de " .. mob[1] .. "..."
    if leaveRoute() then startRoute(mob[2]) end
end

function ZoltanTask.start(fromFila)
    db.running, db.runState, db.forceSingle, db.worked = true, "running", fromFila == true or nil, nil
    db.retryAt, db.pending = nil, nil         -- iniciar de novo = tentar o Zoltan agora, se precisar
    db.eloBlocked, db.eloWarned, db.failWhy = nil, nil, nil   -- confere o elo de novo
    leaving, expectOn, step = false, false, nil
    asks, askAt = 0, now - 10000
    bootAt = now - 5000
    say_("Automatico iniciado (" .. (single() and "uma task" or "modo infinito") .. ").")
end

function ZoltanTask.stop()
    pause("pelo painel.", "stopped")
    CaveBot.setOff()
    TargetBot.setOff()
end

-- Fila diaria
function ZoltanTask.isRunning() return db.running == true end
function ZoltanTask.state() return db.runState end
function ZoltanTask.why() return db.failWhy end
function ZoltanTask.adopt() db.forceSingle, db.runState = true, "running" end

-- Multi-cliente: progresso da task enquanto o automatico esta cacando
function ZoltanTask.currentProgress()
    local task = rec()
    if not db.running or not task or not byKey[task.mob] or CaveBot.isOff() or profile() ~= byKey[task.mob][2] then return nil end
    return byKey[task.mob][1], task.kills or 0, task.total or 500
end

-- ---------------------------------------------------------------- painel
local window = setupUI([[
UIWindow
  size: 400 500
  padding: 12
  background-color: #000000CC
  draggable: true
  focusable: true
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    font: verdana-11px-rounded
    color: #FFB300
    text: ~~ AUTO TASK ZOLTAN ~~

  Label
    id: state
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 20
    height: 30
    text-wrap: true
    text-align: center
    font: verdana-11px-rounded

  Label
    id: mob
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 56
    height: 16
    text-align: center
    font: verdana-11px-rounded
    color: #FFFFFF

  Panel
    id: barBack
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 76
    width: 376
    height: 14
    background-color: #FFFFFF1C

  Panel
    id: bar
    anchors.top: barBack.top
    anchors.left: barBack.left
    width: 1
    height: 14
    background-color: #2EA043

  Label
    id: count
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 94
    height: 30
    text-wrap: true
    text-align: center
    font: verdana-11px-rounded

  Label
    id: times
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 134
    height: 92
    text-wrap: true
    font: verdana-11px-rounded
    color: #7FC8FF

  Label
    id: totals
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 232
    height: 16
    font: verdana-11px-rounded
    color: #FFB300

  Label
    id: history
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 252
    height: 92
    text-wrap: true
    font: verdana-11px-rounded
    color: #9A9A9A

  Label
    id: modeHint
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-bottom: 90
    height: 28
    text-wrap: true
    text-align: center
    font: verdana-11px-rounded
    color: #9A9A9A

  Button
    id: modeOne
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-bottom: 62
    width: 184
    height: 24
    text: Uma task

  Button
    id: modeLoop
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-bottom: 62
    width: 184
    height: 24
    text: Infinito

  Button
    id: run
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-bottom: 30
    width: 376
    height: 26
    text: Iniciar

  Button
    id: query
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    width: 184
    text: Atualizar task

  Button
    id: close
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    width: 184
    text: Fechar
]], g_ui.getRootWidget())
window:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, false) end
if BotPanelSkin then BotPanelSkin.register(window, 80) end

local function clock(seconds)
    seconds = math.max(seconds, 0)
    return string.format("%dh%02d", math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
end

local function paintMode()
    local loop = db.infinite == true
    window.modeOne:setText(loop and "Uma task" or "[X] Uma task")
    window.modeOne:setColor(loop and "#9A9A9A" or "#00FF66")
    window.modeLoop:setText(loop and "[X] Infinito" or "Infinito")
    window.modeLoop:setColor(loop and "#00FF66" or "#9A9A9A")
    window.modeHint:setText((db.running and db.forceSingle) and "Rodando pela Fila diaria: faz uma task e segue a fila."
        or loop and "Fica so em task fama: faz, espera no DP, resgata e pega a proxima, sem parar."
        or "Pega uma task, faz, volta para o DP e para por la.")
end

local lastRun = nil
local function paint()
    local task, time = rec(), os.time()
    window.state:setText((db.running and "LIGADO - " or "DESLIGADO - ") .. message)
    window.state:setColor(db.running and "#00FF66" or "#FF7B72")

    local kills, total, times = 0, 500, {}
    local function at(stamp) return os.date(os.date("%d/%m", stamp) == os.date("%d/%m", time) and "%H:%M" or "%d/%m %H:%M", stamp) end
    if task then
        kills, total = task.kills or 0, task.total or 500
        window.mob:setText(byKey[task.mob] and mobName(task) or (mobName(task) .. "  (SEM ROTA)"))
        window.count:setText(kills .. " / " .. total .. " abates  (faltam " .. math.max(total - kills, 0) .. ")\nPontos: "
            .. (kills >= total and reward() or pointsFor(kills)) .. "  |  total ao completar: " .. reward() .. " (" .. (ACCOUNT[tonumber(db.per) or 4] or "Premium") .. ")")
        local limit, claim = task.acceptedAt + TASK_S, task.acceptedAt + CLAIM_S
        if task.approx then
            times[#times + 1] = "Pegou: fora do bot (vista as " .. at(task.acceptedAt) .. ")"
            times[#times + 1] = "Prazo para completar e resgate: horario desconhecido"
        else
            times[#times + 1] = "Pegou: " .. at(task.acceptedAt)
            times[#times + 1] = "Completar ate: " .. at(limit) .. (time < limit and ("  (faltam " .. clock(limit - time) .. ")") or "  (encerrado)")
            times[#times + 1] = "Resgatar / proxima: " .. at(claim) .. (time < claim and ("  (em " .. clock(claim - time) .. ")") or "  (LIBERADO)")
        end
        -- estimativa pelo ritmo desta sessao
        local estimate = kills >= total and "completa" or "calculando (cace alguns minutos)"
        if kills < total and byKey[task.mob] then
            if not rate or rate.key ~= task.mob or kills < rate.kills then rate = { key = task.mob, t = time, kills = kills } end
            local elapsed, gained = time - rate.t, kills - rate.kills
            if elapsed >= 120 and gained > 0 then
                local perHour = gained * 3600 / elapsed
                local seconds = (total - kills) / perHour * 3600
                estimate = at(time + seconds) .. "  (em " .. clock(seconds) .. ", " .. math.floor(perHour) .. " abates/h)"
                if not task.approx and time + seconds > limit then estimate = estimate .. " - NAO da tempo" end
            end
        end
        times[#times + 1] = "Estimativa para terminar: " .. estimate
        if task.updatedAt then times[#times + 1] = "Contagem atualizada as " .. at(task.updatedAt) end
    else
        window.mob:setText("Nenhuma task registrada")
        window.count:setText("")
    end
    if db.retryAt and time < db.retryAt then
        times[#times + 1] = "Nova tentativa no Zoltan as " .. at(db.retryAt)
    end
    window.times:setText(table.concat(times, "\n"))
    paintMode()
    window.bar:setWidth(math.max(math.floor(376 * math.min(kills / math.max(total, 1), 1)), 1))
    window.bar:setVisible(task ~= nil and kills > 0)

    local current = (task and not task.archived) and (task.kills or 0) or 0
    window.totals:setText("Tasks completas: " .. (db.totals.tasks + ((task and not task.archived and current >= (task.total or 500)) and 1 or 0)))
    local lines = { "Ultimas tasks:" }
    for _, item in ipairs(db.history) do
        lines[#lines + 1] = item.day .. "  " .. item.mob .. "  " .. item.kills .. "/" .. item.total
            .. (item.kills >= item.total and ("  +" .. item.points .. " pts") or "  (nao concluida)")
    end
    if #db.history == 0 then lines[#lines + 1] = "(nenhuma ainda)" end
    window.history:setText(table.concat(lines, "\n"))
    if lastRun ~= db.running then
        lastRun = db.running
        window.run:setText(db.running and "Parar" or "Iniciar automatico")
    end
end

window.modeOne.onClick = function() db.infinite = false paintMode() end
window.modeLoop.onClick = function() db.infinite = true paintMode() end

window.run.onClick = function()
    if db.running then ZoltanTask.stop() else ZoltanTask.start() end
    paint()
end

window.query.onClick = function()
    manualAt = now
    say("!taskfama")
    message = "Consultando a task..."
    paint()
end

window.close.onClick = function() window:hide() end

-- Fila diaria: abre o painel no passo do Zoltan e fecha nos outros
function ZoltanTask.showPanel(on)
    if on then
        paint()
        window:show()
        window:raise()
    else
        window:hide()
    end
end

-- aba Macros, junto das outras tasks automaticas (o nome deste arquivo carrega logo depois do Auto Hagoromo e antes do tema)
setDefaultTab("Macros")
UI.Button("AUTO TASK ZOLTAN", function()
    if window:isVisible() then window:hide() return end
    paint()
    window:show()
    window:raise()
    window:focus()
end)

local paintedAt = 0
macro(500, function()
    engine()
    if window:isVisible() and now - paintedAt >= 1000 then
        paintedAt = now
        paint()
    end
end)
