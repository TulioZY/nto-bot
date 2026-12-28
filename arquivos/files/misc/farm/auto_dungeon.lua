-- Auto Dungeons: le os cooldowns pelo comando !dungeon, pula as indisponiveis e termina no DP
-- com TargetBot e CaveBot desligados. Rota: cavebot_configs/Dungeons_auto.cfg.
setDefaultTab("Macros")

storage.autoDungeon = storage.autoDungeon or {}
local db = storage.autoDungeon
db.cd = db.cd or {}          -- [nome] = quando o cooldown termina (os.time)

local PROFILE = "Dungeons_auto"
local TOWN = { x = 1026, y = 916, z = 7 }
local ENTER_TRIES = 16       -- tentativas de pisar no sqm da alavanca antes de pular (a alavanca e usada na 8a)
local OUT_RANGE = 25         -- saiu da dungeon: perto da alavanca
local IN_RANGE = 45
local MIN_WINDOW = "%[Dungeon "

-- na ordem da rota; o nome e o mesmo da janela do !dungeon
local ORDER = { "Bandit", "Renegade", "Gaara Sc2", "Kimimaro", "Yoth", "Jya" }
local DUNGEONS = {
    ["Bandit"]    = { lever = { x = 1014, y = 989, z = 7 },  stand = { x = 1014, y = 990, z = 7 },  inside = { x = 1020, y = 992, z = 13 } },
    ["Renegade"]  = { lever = { x = 868, y = 992, z = 7 },   stand = { x = 868, y = 993, z = 7 },   inside = { x = 869, y = 989, z = 13 } },
    ["Gaara Sc2"] = { lever = { x = 785, y = 892, z = 7 },   stand = { x = 785, y = 893, z = 7 },   inside = { x = 787, y = 893, z = 10 } },
    ["Kimimaro"]  = { lever = { x = 495, y = 1147, z = 6 },  stand = { x = 495, y = 1148, z = 6 },  inside = { x = 499, y = 1144, z = 10 } },
    ["Yoth"]      = { lever = { x = 928, y = 1236, z = 5 },  stand = { x = 928, y = 1237, z = 5 },  inside = { x = 909, y = 1210, z = 8 } },
    ["Jya"]       = { lever = { x = 1707, y = 1250, z = 7 }, stand = { x = 1707, y = 1251, z = 7 }, inside = { x = 1702, y = 1252, z = 9 } },
}

local window = nil
local reading = nil          -- quando o !dungeon foi enviado pelo bot
local fresh = false          -- a leitura pedida chegou
local readAt = nil           -- quando os cooldowns foram lidos pela ultima vez
local RECENT_MS = 60000      -- Iniciar logo apos Atualizar usa a mesma leitura
local current, blocked = nil, nil
local done = {}
local occupied = {}   -- [nome] = true: alguem ja estava dentro (nao da para entrar junto); fica ate o proximo Iniciar
local entering = nil  -- dungeon em que o personagem esta tentando entrar agora
local message, alert = "pronto para iniciar.", false

AutoDungeon = {}
AutoDungeon.state = nil   -- running / done / failed / stopped (lido pela Fila diaria)

local function trace(text) end
db.running = false           -- depois de recarregar / relogar so volta com Iniciar

local function say_(text, isAlert)
    message, alert = text, isAlert == true
end

local function gap(a, b)
    return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

local function near(pos, point, range)
    return pos.z == point.z and gap(pos, point) <= range
end

local function key(name)
    return (name:gsub("%s", ""))
end

local function remaining(name)
    local ends = db.cd[name]
    if not ends then return nil end
    return math.max(ends - os.time(), 0)
end

local function availableCount()
    local n = 0
    for _, name in ipairs(ORDER) do
        if remaining(name) == 0 then n = n + 1 end
    end
    return n
end

-- ---------------------------------------------------------------- leitura
local function seconds(text)
    local function number(word) return tonumber(text:match("(%d+)%s*" .. word)) or 0 end
    return number("dia") * 86400 + number("hora") * 3600 + number("minuto") * 60 + number("segundo")
end

-- "[Dungeon Bandit] -> Em cooldown de 15 horas, 55 minutos e 55 segundos" / "-> Disponivel"
function AutoDungeon.parse(text)
    local found = 0
    for name, state in tostring(text):gmatch("%[Dungeon ([^%]]+)%]%s*%->%s*([^%[]*)") do
        local wait = 0
        if state:lower():find("cooldown", 1, true) then wait = math.max(seconds(state), 1) end
        db.cd[name] = os.time() + wait
        found = found + 1
    end
    if found > 0 then fresh, reading, readAt = true, nil, now end
    return found
end

-- A janela "Mostrar texto" e lida direto da tela: neste cliente o evento de texto nao chega ao bot
-- (o bot escuta onGameEditText, mas o jogo dispara onEditText).
local function dungeonWindow()
    for _, child in ipairs(g_ui.getRootWidget():getChildren()) do
        local text, ok = child:getChildById("text"), child:getChildById("okButton")
        if text and ok then
            local content = tostring(text:getText())
            if content:find(MIN_WINDOW) then return child, content, ok end
        end
    end
end

local function closeWindow(child, ok)
    local clicked, problem = pcall(function() ok.onClick() end)
    if clicked then return end
    trace("Ok da janela falhou: " .. tostring(problem))
    local destroyed, err = pcall(function() child:destroy() end)
    if not destroyed then trace("fechar a janela falhou: " .. tostring(err)) end
end

local function readWindow()
    local child, content, ok = dungeonWindow()
    if not child then return false end
    local found = AutoDungeon.parse(content)
    trace("janela lida: " .. found .. " dungeons")
    if found == 0 then return false end
    closeWindow(child, ok)
    return true
end

local function requestRead()
    local child, _, ok = dungeonWindow()
    if child then closeWindow(child, ok) end   -- janela antiga teria tempos velhos
    reading, fresh = now, false
    trace("enviando !dungeon")
    say("!dungeon")
end

macro(200, function()
    if not reading then return end
    if readWindow() then return end
    if now - reading > 15000 then reading = nil end
end)

-- "Voce deve aguardar 23 horas, ... para fazer esta dungeon novamente!"
-- trechos de mensagens que indicam dungeon ocupada / em uso (o texto exato do servidor ainda nao foi visto: as
-- mensagens recebidas durante a tentativa de entrar ficam no autodungeon_log.txt para ajustar esta lista)
local BUSY_HINTS = { "ocupad", "em uso", "algu", "ja tem", "j\195\161 tem", "ja esta", "j\195\161 est", "already", "someone",
    "in use", "being used", "busy", "occupied", "inside" }

local function looksBusy(lower)
    for _, hint in ipairs(BUSY_HINTS) do
        if lower:find(hint, 1, true) then return true end
    end
    return false
end

onTextMessage(function(mode, text)
    if not db.running or not current then return end
    local lower = tostring(text):lower()
    if entering == current and not lower:find("deve aguardar", 1, true) then
        trace("mensagem ao entrar em " .. current .. ": " .. tostring(text))
        if looksBusy(lower) then
            occupied[current] = true
            say_(current .. ": dungeon ocupada.", true)
        end
    end
    if not (lower:find("deve aguardar", 1, true) and lower:find("dungeon", 1, true)) then return end
    db.cd[current] = os.time() + math.max(seconds(lower), 1)
    blocked = current
end)

-- ---------------------------------------------------------------- rota
local function stopAll(text, isAlert, outcome)
    AutoDungeon.state = outcome or (isAlert and "failed" or "done")
    db.running = false
    current, blocked = nil, nil
    say_(text, isAlert)
    TargetBot.setOff()
    CaveBot.setOff()
end

function AutoDungeon.stop()
    stopAll("parado.", false, "stopped")
end

-- Fila diaria: mesmo que o botao Atualizar. Pede a lista (!dungeon) e informa se ja chegou e quantas estao disponiveis.
function AutoDungeon.requestUpdate()
    requestRead()
end

function AutoDungeon.updateState()
    if fresh then return "done", availableCount() end
    if reading then return "reading" end
    return "failed"   -- passou do tempo e a janela do !dungeon nao apareceu
end

-- Fila diaria: o sistema esta rodando (botao Iniciar) ou o CaveBot continua na rota das dungeons depois de reiniciar o bot
function AutoDungeon.isActive()
    return db.running == true or (not CaveBot.isOff() and CaveBot.getCurrentProfile() == PROFILE)
end

-- Fila diaria: depois de reiniciar o bot o CaveBot costuma voltar desligado. Se o perfil das dungeons continua
-- escolhido e o personagem esta perto de um waypoint da rota (mesmo andar), religa e segue dali.
local RESUME_RANGE = 25

-- ha um waypoint da rota (lido do arquivo .cfg) perto do personagem, no mesmo andar?
local function routeFileNear(pos)
    local text = "\n" .. tostring(g_resources.readFileContents(configDir .. "/cavebot_configs/" .. PROFILE .. ".cfg") or "")
    for x, y, z in text:gmatch("\ngoto:(%d+),(%d+),(%d+)") do
        if tonumber(z) == pos.z and math.max(math.abs(tonumber(x) - pos.x), math.abs(tonumber(y) - pos.y)) <= RESUME_RANGE then
            return true
        end
    end
    return false
end

function AutoDungeon.resumeNearest()
    local pos = player:getPosition()
    local switched = false
    if CaveBot.getCurrentProfile() ~= PROFILE then
        -- outro perfil escolhido (ex.: a fila tentou outro passo antes): so troca se o personagem esta na rota das dungeons
        if not routeFileNear(pos) then return false end
        trace("trocando para o perfil " .. PROFILE .. " (personagem na rota) em " .. pos.x .. "," .. pos.y .. "," .. pos.z)
        CaveBot.setCurrentProfile(PROFILE)   -- escolhe, liga e carrega a rota
        switched = true
    end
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
    if not best or not children[best - 1] then
        if switched then CaveBot.setOff() end   -- nao ficar ligado no comeco da rota
        trace("nao achei waypoint da rota para continuar")
        return false
    end
    trace("retomando a rota no waypoint " .. best .. " (" .. bestDistance .. " sqm) em " .. pos.x .. "," .. pos.y .. "," .. pos.z)
    -- o CaveBot avanca uma linha depois da focada: foca a anterior para executar este waypoint em seguida
    list:focusChild(children[best - 1])
    CaveBot.setOn()
    AutoDungeon.resume()
    return true
end

-- assume a rota de onde ela estiver: os cooldowns ficam salvos (db.cd), entao as dungeons ja feitas continuam sendo puladas
function AutoDungeon.resume()
    if not db.running then
        db.running = true
        AutoDungeon.skipRest = false
        trace("rota assumida pela fila (continuacao)")
        say_("Continuando a rota.")
    end
    AutoDungeon.state = AutoDungeon.state or "running"
end

local function fail(reason)
    trace("parou: " .. reason)
    stopAll(reason, true)
    warn("[Auto Dungeons] " .. reason .. " CaveBot desligado.")
    pcall(playSound, "/sounds/alarm.ogg")
    return "retry"
end

local function where()
    local pos = player:getPosition()
    return " em " .. pos.x .. "," .. pos.y .. "," .. pos.z
end

local function skip(name)
    trace("pulando " .. name .. where())
    current, blocked, entering = nil, nil, nil
    CaveBot.gotoLabel("fim" .. key(name))
    return true
end

function AutoDungeon.start(retries)
    trace("inicio: tentativa " .. retries .. ", lido=" .. tostring(fresh))
    if not db.running then
        stopAll("use o botao Iniciar do painel Auto Dungeons.", true)
        warn("[Auto Dungeons] use o botao Iniciar do painel.")
        return "retry"
    end
    if retries == 0 then
        if not near(player:getPosition(), TOWN, 15) then return fail("comece perto do DP (1026,916,7).") end
        TargetBot.setOff()
        done, occupied, entering = {}, {}, nil
        -- o jogo nao abre a janela de novo logo em seguida: aproveita a leitura recente
        if readAt and now - readAt < RECENT_MS then
            fresh = true
            trace("usando a leitura recente")
        else
            requestRead()
        end
    end
    if not fresh and not readWindow() then
        if retries >= 24 then return fail("nao encontrei a janela do !dungeon.") end
        if retries % 8 == 7 then requestRead() end   -- sem janela: envia o comando de novo
        CaveBot.delay(700)
        return "retry"
    end
    if availableCount() == 0 then
        stopAll("nenhuma dungeon disponivel agora.")
        return "retry"
    end
    say_("Executando: " .. availableCount() .. " dungeon(s) disponivel(is).")
    return true
end

-- antes de usar a alavanca
function AutoDungeon.check(name)
    trace("chegou na entrada de " .. name .. where())
    if AutoDungeon.skipRest then return skip(name) end   -- Fila diaria: passo pulado, nao entra em mais nenhuma
    if done[name] then return skip(name) end   -- ja feita: se a rota voltar aqui, segue em frente
    if remaining(name) ~= 0 then
        say_(name .. " em cooldown: pulando.")
        return skip(name)
    end
    current, blocked, entering = name, nil, name
    say_("Entrando em " .. name .. "...")
    return true
end

-- pisa no sqm da alavanca ate ser levado para dentro
function AutoDungeon.enter(name, retries)
    local d, pos = DUNGEONS[name], player:getPosition()
    if near(pos, d.inside, IN_RANGE) then
        current, blocked, entering = name, nil, nil
        say_("Dentro de " .. name .. ": matando o boss.")
        trace("dentro de " .. name .. where())
        return true
    end
    if blocked == name then
        say_(name .. " em cooldown: pulando.")
        return skip(name)
    end
    if occupied[name] then   -- o servidor avisou que tem alguem la dentro: vai para a proxima
        warn("[Auto Dungeons] " .. name .. " ocupada: indo para a proxima dungeon.")
        pcall(playSound, "/sounds/alarm.ogg")
        say_(name .. ": dungeon ocupada. Indo para a proxima.", true)
        return skip(name)
    end
    if not near(pos, d.lever, 10) then return fail("personagem fora da entrada de " .. name .. ".") end
    if retries >= ENTER_TRIES then
        -- usou a alavanca e continua do lado de fora: tratamos como dungeon ocupada (ou fechada) e seguimos
        occupied[name] = true
        warn("[Auto Dungeons] nao consegui entrar em " .. name .. " (dungeon ocupada?): indo para a proxima.")
        pcall(playSound, "/sounds/alarm.ogg")
        say_(name .. ": dungeon ocupada. Indo para a proxima.", true)
        return skip(name)
    end
    if retries == 8 then
        local tile = g_map.getTile(d.lever)
        if tile then use(tile:getTopUseThing()) end
    elseif gap(pos, d.stand) > 0 then
        autoWalk(d.stand, 10, { ignoreNonPathable = true, precision = 0 })
    end
    CaveBot.delay(500)
    return "retry"
end

-- sem tempo limite: a saida e automatica quando o boss morre
function AutoDungeon.wait(name, retries)
    local d, pos = DUNGEONS[name], player:getPosition()
    if near(pos, d.lever, OUT_RANGE) then
        done[name] = true
        db.cd[name] = os.time() + 86400   -- provisorio; o !dungeon do final traz o tempo real
        current = nil
        trace("saiu de " .. name .. where())
        say_(name .. " concluida.")
        return true
    end
    if not near(pos, d.inside, IN_RANGE) then return fail("morte ou saida inesperada em " .. name .. ".") end
    if retries % 10 == 9 and not g_game.getAttackingCreature() then
        autoWalk(d.inside, 40, { ignoreNonPathable = true, precision = 1 })
    end
    CaveBot.delay(500)
    return "retry"
end

function AutoDungeon.finish(retries)
    if retries == 0 then
        trace("fim da rota" .. where())
        TargetBot.setOff()
        requestRead()   -- atualiza o painel com os novos cooldowns
    end
    if not fresh and not readWindow() and retries < 8 then
        CaveBot.delay(700)
        return "retry"
    end
    local count = 0
    for _ in pairs(done) do count = count + 1 end
    stopAll("finalizado: " .. count .. " dungeon(s) concluida(s).")
    warn("[Auto Dungeons] finalizado: " .. count .. " dungeon(s).")
    return "retry"
end

function AutoDungeon.start_button()
    AutoDungeon.skipRest = false
    if not g_resources.fileExists(configDir .. "/cavebot_configs/" .. PROFILE .. ".cfg") then
        AutoDungeon.state = "failed"
        return say_("falta o arquivo " .. PROFILE .. ".cfg.", true)
    end
    if not near(player:getPosition(), TOWN, 15) then
        AutoDungeon.state = "failed"
        return say_("va ate o DP (1026,916,7) e inicie.", true)
    end
    CaveBot.setOff()
    db.running = true
    AutoDungeon.state = "running"
    say_("Iniciando...")
    CaveBot.setCurrentProfile(PROFILE)
    CaveBot.gotoLabel("inicio")
end

macro(500, function()
    if not db.running then return end
    if CaveBot.isOff() then
        db.running = false
        AutoDungeon.state = "stopped"
        say_("CaveBot desligado fora do sistema.", true)
    elseif CaveBot.getCurrentProfile() ~= PROFILE then
        db.running = false
        AutoDungeon.state = "stopped"
        say_("perfil do CaveBot foi trocado.", true)
    end
end)

-- ---------------------------------------------------------------- interface
local function duration(total)
    local hours = math.floor(total / 3600)
    local minutes = math.floor(total % 3600 / 60)
    return string.format("%02dh %02dmin %02ds", hours, minutes, total % 60)
end

local function paint(widget, text, color)
    widget:setText(text)
    widget:setColor(color)
end

local function update()
    if not window then return end
    paint(window.status, (db.running and "LIGADO" or "DESLIGADO") .. "  -  " .. message,
        alert and "#FF5C5C" or (db.running and "#6CFF6C" or "#C8C8C8"))
    for i, name in ipairs(ORDER) do
        local left = remaining(name)
        local state, color = "clique em Atualizar", "#C8C8C8"
        if left == 0 then state, color = "disponivel", "#6CFF6C"
        elseif left then state, color = "cooldown " .. duration(left), "#FF9F43" end
        if occupied[name] then state, color = "DUNGEON OCUPADA (pulada)", "#FF5C5C" end
        if db.running and current == name then color = "#7FC8FF" end
        paint(window["row" .. i], name .. "  -  " .. state, color)
    end
    paint(window.total, "Disponiveis: " .. availableCount() .. " / " .. #ORDER, "#D2A8FF")
end

local function label(id, extra)
    return "\n  Label\n    id: " .. id .. "\n    anchors.top: prev.bottom\n    anchors.left: parent.left\n"
        .. "    anchors.right: parent.right\n    text-align: center\n" .. (extra or "    margin-top: 5\n")
end

local function separator(id)
    return "\n  HorizontalSeparator\n    id: " .. id .. "\n    anchors.top: prev.bottom\n"
        .. "    anchors.left: parent.left\n    anchors.right: parent.right\n    margin-top: 10\n"
end

local layout = [[
UIWindow
  size: 420 300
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
    text: AUTO DUNGEONS
    font: sans-bold-16px
    color: #FFD75E
]]
layout = layout .. label("status", "    margin-top: 8\n") .. separator("lineTop")
for i = 1, #ORDER do
    layout = layout .. label("row" .. i, i == 1 and "    margin-top: 10\n    font: verdana-11px-rounded\n"
        or "    margin-top: 5\n    font: verdana-11px-rounded\n")
end
layout = layout .. separator("lineBottom") .. label("total", "    margin-top: 8\n")
layout = layout .. [[

  Button
    id: readButton
    text: Atualizar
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

window = setupUI(layout, g_ui.getRootWidget())
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, true) end
window:hide()
if db.windowPos then
    window:breakAnchors()
    window:setPosition(db.windowPos)
end
local function waitRead(tries)
    schedule(300, function()
        if fresh or readWindow() then say_("cooldowns atualizados.")
        elseif tries < 20 then return waitRead(tries + 1)
        else say_("nao encontrei a janela do !dungeon.", true) end
        update()
    end)
end

window.readButton.onClick = function()
    say_("lendo os cooldowns...")
    requestRead()
    update()
    waitRead(1)
end
window.startButton.onClick = function() AutoDungeon.start_button() update() end
window.stopButton.onClick = function() AutoDungeon.stop() update() end
window.closeButton.onClick = function() window:hide() end

UI.Button("AUTO DUNGEONS", function()
    update()
    window:show()
    window:raise()
    window:focus()
end)

-- usado pela Fila diaria: abre ou fecha este painel
function AutoDungeon.showPanel(on)
    if on then
        update()
        window:show()
        window:raise()
    else
        window:hide()
    end
end

macro(1000, function()
    if not window or not window:isVisible() then return end
    db.windowPos = { x = window:getX(), y = window:getY() }
    update()
end)
