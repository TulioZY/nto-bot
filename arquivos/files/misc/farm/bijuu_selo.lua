-- Auto Selar Bijuu (passo da Fila diaria).
-- Ao ligar o passo ele vai conferir na hora se ja ha bijuu viva (mesmo fora do horario). Rokubi sem outros players: fica ate 30 min.
-- Do DP de Konoha: espera a bijuu nascer (a cada 3 h, contando de 00:00 no relogio do PC), segue a rota SeloBijuu ate o
-- label CaveBijuu, liga o TargetBot e a macro Selar Bijuu, e quando a mensagem do jogo confirma que ESTE personagem
-- selou, vai para o label VoltaDP e volta ao DP. Se nao selar, volta ao DP e espera o proximo nascimento (tenta de novo).
--
-- Regras da biju: selada dura 10 dias; so da para selar outra com menos de 5 dias restantes. A data do selo fica em
-- storage.bijuuSelo (por personagem). Uma vez por dia, ao iniciar o bot, avisa se ja pode selar de novo.
setDefaultTab("Macros")

local ROUTE        = "SeloBijuu"
local LABEL_GO     = "cavebijuu"
local LABEL_BACK   = "voltadp"
local TOWN         = { x = 1026, y = 916, z = 7 }
local HOME_NEAR    = 12            -- sqm do DP para dar a volta por cumprida
local SLOT_S       = 3 * 3600      -- bijuu nasce a cada 3 h, a partir de 00:00
local GO_WINDOW_S  = 20 * 60       -- ate 20 min depois do nascimento ainda vai; depois espera o proximo
local GO_TIMEOUT   = 10 * 60000    -- ms para chegar ao CaveBijuu
local HUNT_TIMEOUT = 15 * 60000    -- ms procurando/selando
local BACK_TIMEOUT = 15 * 60000    -- ms para voltar ao DP
local LIFE_S       = 10 * 86400    -- duracao da biju selada
local MIN_LEFT_S   = 5 * 86400     -- so sela outra com menos que isso restando
local ROKUBI_MS    = 30 * 60000    -- Rokubi (cura muito): sozinho, fica ate 30 min tentando selar
local SEAL_SPELL, SEAL_HP = "kekkai shihou fuujin", 19   -- igual a macro Selar Bijuu

local FILE = configDir .. "/storage/bijuu_selo.txt"
local NAMES = { "ichibi", "nibi", "sanbi", "yonbi", "gobi", "rokubi", "nanabi", "hachibi", "kyuubi", "kyuubi" }

BijuuSelo = BijuuSelo or {}
local B = BijuuSelo
local S = { phase = nil }          -- phase: wait | go | hunt | back | nil
local outcome, note = nil, nil     -- outcome: sealed | aborted | failed

-- ---------------------------------------------------------------- arquivo do selo
-- Guardado no storage do personagem (storage.bijuuSelo = { at = segundos, biju = nome }). O arquivo antigo
-- storage/bijuu_selo.txt e lido uma vez para migrar e depois nao e mais usado.
local function readSeal()
    if type(storage.bijuuSelo) ~= "table" and not Bot.legacyBlocked and g_resources.fileExists(FILE) then
        local text = tostring(g_resources.readFileContents(FILE) or "")
        local at = tonumber(text:match("selado=(%d+)"))
        if at then storage.bijuuSelo = { at = at, biju = text:match("biju=([^\r\n]*)") or "" } end
    end
    local seal = storage.bijuuSelo
    if type(seal) ~= "table" then return nil, nil end
    return tonumber(seal.at), seal.biju
end

local function writeSeal(at, name)
    storage.bijuuSelo = { at = at, biju = tostring(name or "") }
end

local function fmtLeft(seconds)
    seconds = math.max(0, seconds)
    local d, h = math.floor(seconds / 86400), math.floor(seconds % 86400 / 3600)
    return d .. " d " .. h .. " h"
end

-- segundos que faltam para a biju selada acabar (0 = sem biju / ja acabou)
function B.left()
    local at = readSeal()
    if not at then return 0 end
    return math.max(0, at + LIFE_S - os.time())
end

-- pode adicionar o passo / selar agora? (false, motivo)
function B.canSeal()
    local left = B.left()
    if left >= MIN_LEFT_S then
        return false, "voce ainda tem " .. fmtLeft(left) .. " de biju (so da para selar com menos de 5 dias)"
    end
    return true
end

function B.setSealed(name, at) writeSeal(at or os.time(), name) end

-- aviso uma vez por dia, ao iniciar
do
    local today = os.date("%Y%m%d")
    if storage.bijuuAviso ~= today then
        storage.bijuuAviso = today
        local at, name = readSeal()
        if at then
            local left = at + LIFE_S - os.time()
            if left < MIN_LEFT_S then
                warn("[Biju] " .. (left > 0 and ("faltam " .. fmtLeft(left) .. " para a sua biju acabar") or "sua biju ja acabou")
                    .. ". Ja pode adicionar o passo Auto Selar Bijuu na Fila diaria.")
            end
        end
    end
end

-- ---------------------------------------------------------------- mensagens do jogo
local function logMessage(mode, text) end

local function mentionsBijuu(lower)
    if lower:find("biju", 1, true) then return true end
    for _, name in ipairs(NAMES) do
        if lower:find(name, 1, true) then return true end
    end
    return false
end

local function onMessage(mode, text)
    text = tostring(text or "")
    local lower = text:lower()
    if not mentionsBijuu(lower) then return end
    logMessage(mode, text)
    -- aviso de nascimento: "A bijuu Gobi foi vista na ilha de invasoes bijuus!"
    if lower:find("foi vista na ilha", 1, true) then
        S.spawnAt = now
        if S.phase == "go" or S.phase == "hunt" or S.phase == "back" then S.spawnTried = now end   -- ja estou indo/voltando por esta bijuu
        S.spawnName = text:match("[Bb]ijuu%s+(%S+)%s+foi vista")
        warn("[Biju] nasceu: " .. tostring(S.spawnName or "?"))
    end
    -- "A bijuu Gobi foi selada pelo shinobi Esquivo!": confirma o selo so se o nome for o deste personagem
    local which, who = lower:match("a bijuu%s+(%S+)%s+foi selada pelo shinobi%s+(.-)%s*!")
    if which then
        local me = tostring(player:getName() or ""):lower()
        if who == me then
            writeSeal(os.time(), which)
            warn("[Biju] selo confirmado: " .. which .. ".")
            if S.phase == "hunt" or S.phase == "go" then S.sealedNow = true end
        else
            warn("[Biju] a bijuu " .. which .. " foi selada por " .. who .. ".")
            if S.phase == "hunt" or S.phase == "go" then S.takenByOther = true end
        end
    end
end
onTextMessage(onMessage)
onTalk(function(name, _, mode, text) onMessage("talk:" .. tostring(mode), tostring(name) .. ": " .. tostring(text)) end)

-- ---------------------------------------------------------------- rota
local function nearTown(range)
    local pos = player:getPosition()
    return pos.z == TOWN.z and math.max(math.abs(pos.x - TOWN.x), math.abs(pos.y - TOWN.y)) <= range
end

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

local function routeExists()
    return g_resources.fileExists(configDir .. "/cavebot_configs/" .. ROUTE .. ".cfg")
end

local savedMacro = nil
local function sealMacro(on)
    local handle = SelarBijuuMacro
    if on then
        if handle and savedMacro == nil then savedMacro = handle.isOn() end
        if handle then handle.setOn() end
    else
        if handle and savedMacro ~= nil and not savedMacro then handle.setOff() end
        savedMacro = nil
    end
    S.sealing = on and not handle      -- sem a macro do Macros.lua: sela aqui mesmo
end

local function slotStart(at)
    local t = os.date("*t", at)
    t.hour, t.min, t.sec, t.isdst = t.hour - t.hour % 3, 0, 0, nil
    return os.time(t)
end

local function goBack(why)
    TargetBot.setOff()
    sealMacro(false)
    pcall(g_game.cancelAttackAndFollow)
    CaveBot.resetWalking()
    if currentLabel() ~= LABEL_BACK then CaveBot.gotoLabel("VoltaDP") end
    CaveBot.setOn()
    S.phase, S.since = "back", now
    note = why
end

local function setWait()
    CaveBot.setOff()
    TargetBot.setOff()
    sealMacro(false)
    S.phase, S.since = "wait", now
end

local function goOut()
    local list = CaveBot.actionList
    if tostring(CaveBot.getCurrentProfile() or "") ~= ROUTE then CaveBot.setCurrentProfile(ROUTE) end
    list = CaveBot.actionList
    local first = list and list:getChildByIndex(1)
    CaveBot.resetWalking()
    if first then list:focusChild(first) end
    TargetBot.setOff()
    CaveBot.setOn()
    S.phase, S.since = "go", now
    S.triedSlot = slotStart(os.time())
    S.tripAt, S.tripNow = os.time(), now      -- esta viagem ja cobre o nascimento proximo (aviso adiantado)
end

-- Rokubi na tela e quantos outros players ha (ajudando)
local function rokubiInfo()
    local rokubi, players = false, 0
    for _, creature in ipairs(getSpectators()) do
        if creature:isPlayer() then
            if not creature:isLocalPlayer() then players = players + 1 end
        elseif creature:isMonster() and tostring(creature:getName() or ""):lower():find("rokubi", 1, true) then
            rokubi = true
        end
    end
    return rokubi, players
end

-- ---------------------------------------------------------------- controle (usado pela Fila diaria)
function B.ready() return routeExists() and CaveBot ~= nil and TargetBot ~= nil end
function B.problem() return routeExists() and "CaveBot indisponivel" or ("rota " .. ROUTE .. " nao encontrada") end
function B.isRunning() return S.phase ~= nil end
function B.phase() return S.phase end
function B.note() return note end

function B.start()
    if not B.canSeal() then outcome, note = "failed", "ainda ha 5 dias ou mais de biju" return false end
    outcome, note = nil, nil
    S.sealedNow, S.triedSlot, S.firstCheck, S.rokubiSince, S.rokubiSeen, S.takenByOther = false, nil, true, nil, 0, false
    setWait()
    return true
end

function B.stop()
    if S.phase then
        CaveBot.setOff()
        TargetBot.setOff()
        sealMacro(false)
    end
    S.phase = nil
end

-- pular/cancelar: se estiver fora do DP volta; no DP encerra
function B.abort()
    if not S.phase then return end
    outcome = "aborted"
    if S.phase == "go" or S.phase == "hunt" then goBack("cancelado") elseif S.phase == "wait" then S.phase = nil end
end

-- running / done / failed / nil
function B.state()
    if S.phase then return "running" end
    if outcome == "sealed" then return "done" end
    if outcome == "aborted" then return "failed" end
    return outcome and "failed" or nil
end

function B.status()
    if S.phase == "wait" then
        local nextAt = slotStart(os.time()) + SLOT_S
        return "esperando a bijuu nascer (" .. os.date("%H:%M", nextAt) .. ")"
    end
    return ({ go = "indo ate a bijuu", hunt = "procurando/selando a bijuu", back = "voltando ao DP" })[S.phase]
end

-- ---------------------------------------------------------------- motor
macro(500, function()
    local phase = S.phase
    if not phase then return end

    if phase == "wait" then
        -- selou por outro meio (ex.: na mao) enquanto esperava: nao ha mais o que fazer neste passo
        if not B.canSeal() then
            outcome, note, S.phase = "sealed", "biju ja selada", nil
            warn("[Biju] biju ja selada: passo concluido.")
            return
        end
        local at = os.time()
        local slot = slotStart(at)
        if S.firstCheck and nearTown(40) then
            -- ao ligar o passo: vai conferir se ja tem bijuu viva, mesmo fora do horario do nascimento
            S.firstCheck = false
            warn("[Biju] conferindo se ha bijuu viva.")
            goOut()
        elseif S.spawnAt and S.spawnTried ~= S.spawnAt and not (S.tripNow and S.tripNow >= S.spawnAt) and now - S.spawnAt <= GO_WINDOW_S * 1000 and nearTown(40) then
            S.spawnTried = S.spawnAt
            warn("[Biju] aviso de nascimento: indo ate a bijuu" .. (S.spawnName and (" (" .. S.spawnName .. ")") or "") .. ".")
            goOut()
        elseif S.triedSlot ~= slot and at - slot <= GO_WINDOW_S and not (S.tripAt and S.tripAt >= slot - 600) and nearTown(40) then   -- ja fui ate 10 min antes do horario: nao volta so pelo relogio
            warn("[Biju] indo ate a bijuu (nascimento das " .. os.date("%H:%M", slot) .. ").")
            goOut()
        elseif CaveBot.isOn() and not nearTown(HOME_NEAR) then
            -- esperando longe do DP (ex.: reiniciou): volta antes
            goBack("voltando ao DP para esperar")
            S.waitHome = true
        end
        return
    end

    if phase == "go" then
        if S.sealedNow then return goBack("selou") end
        if S.takenByOther then S.takenByOther = false return goBack("selada por outro") end
        if currentLabel() == LABEL_GO then
            TargetBot.setOn()
            sealMacro(true)
            S.phase, S.since = "hunt", now
            return
        end
        if CaveBot.isOff() then CaveBot.setOn() end
        if now - S.since > GO_TIMEOUT then goBack("nao cheguei na area da bijuu") end
        return
    end

    if phase == "hunt" then
        if S.sealedNow then
            outcome = "sealed"
            return goBack("selou")
        end
        if S.takenByOther then S.takenByOther = false S.rokubiSince = nil return goBack("selada por outro") end
        local rokubi, players = rokubiInfo()
        if rokubi then
            S.rokubiSeen = now
            if not S.rokubiSince and players == 0 then
                S.rokubiSince = now
                warn("[Biju] Rokubi sem ajuda: tentando selar por ate 30 min.")
            end
        end
        -- Rokubi sozinho: fica ate 30 min enquanto ela estiver na tela (a rota nao da a volta)
        if S.rokubiSince and now - S.rokubiSeen < 10000 then
            if now - S.rokubiSince > ROKUBI_MS then
                warn("[Biju] Rokubi: 30 min sem selar. Voltando ao DP.")
                return goBack("Rokubi: 30 min sem selar")
            end
            if CaveBot.isOff() and not g_game.isAttacking() then CaveBot.setOn() end
            return
        end
        if currentLabel() == LABEL_BACK then      -- a rota deu a volta sem selar
            outcome = nil
            return goBack("bijuu nao selada")
        end
        if CaveBot.isOff() and not g_game.isAttacking() then CaveBot.setOn() end
        if now - S.since > HUNT_TIMEOUT then goBack("tempo esgotado sem selar") end
        return
    end

    if phase == "back" then
        if CaveBot.isOff() then CaveBot.setOn() end
        if nearTown(HOME_NEAR) then
            CaveBot.setOff()
            TargetBot.setOff()
            if outcome == "sealed" or outcome == "aborted" then
                S.phase = nil
                warn("[Biju] de volta ao DP" .. (outcome == "sealed" and " (selada)." or "."))
            else
                warn("[Biju] bijuu nao selada: de volta ao DP, esperando o proximo nascimento.")
                S.phase, S.since, S.sealedNow, S.takenByOther = "wait", now, false, false
            end
            return
        end
        if now - S.since > BACK_TIMEOUT then
            CaveBot.setOff()
            TargetBot.setOff()
            outcome = "timeout"
            S.phase = nil
        end
    end
end)

-- selo sem a macro do Macros.lua (outros personagens): mesma regra
macro(100, function()
    if not S.sealing or S.phase ~= "hunt" or not g_game.isAttacking() then return end
    local target = g_game.getAttackingCreature()
    if target and (target:getHealthPercent() or 100) <= SEAL_HP then say(SEAL_SPELL) end
end)

-- ---------------------------------------------------------------- painel (aba Macros, no fim)
local accent = corText or "#F072DC"
local window = setupUI([[
UIWindow
  size: 300 210
  background-color: #000000CC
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
    text: ~~ AUTO SELAR BIJUU ~~

  Label
    id: state
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 12
    margin-left: 10
    margin-right: 10
    height: 30
    text-wrap: true
    text-align: center
    font: verdana-11px-rounded

  Label
    id: seal
    anchors.top: state.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 8
    margin-left: 10
    margin-right: 10
    height: 30
    text-wrap: true
    text-align: center
    font: verdana-11px-rounded

  Label
    id: nextSpawn
    anchors.top: seal.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 8
    margin-left: 10
    margin-right: 10
    height: 16
    text-align: center
    font: verdana-11px-rounded
    color: #9A9A9A

  Button
    id: startButton
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-left: 10
    margin-bottom: 10
    size: 130 22
    text: Iniciar
    font: verdana-11px-rounded

  Button
    id: closeButton
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-right: 10
    margin-bottom: 10
    size: 100 22
    text: Fechar
    font: verdana-11px-rounded
]], g_ui.getRootWidget())
window:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, true) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end
window.header:setColor(accent)

local function paint()
    local running = S.phase ~= nil
    window.state:setText(running and (B.status() or "") or (note and ("Parado: " .. note) or "Parado"))
    window.state:setColor(running and "#00FFFF" or "#FFFFFF")
    local at, name = readSeal()
    local ok, why = B.canSeal()
    if at then
        local left = at + LIFE_S - os.time()
        window.seal:setText("Biju selada (" .. tostring(name or "?") .. "): " .. (left > 0 and ("faltam " .. fmtLeft(left)) or "ja acabou")
            .. (ok and ". Ja pode selar outra." or ". Ainda nao pode selar outra."))
    else
        window.seal:setText("Nenhuma biju registrada. Pode selar.")
    end
    window.seal:setColor(ok and "#7EE08A" or "#FFCA70")
    window.nextSpawn:setText("Proximo nascimento: " .. os.date("%H:%M", slotStart(os.time()) + SLOT_S))
    window.startButton:setText(running and "Parar" or "Iniciar")
    -- sem poder selar (5 dias ou mais de biju), o Iniciar fica bloqueado e cinza
    window.startButton:setColor(running and "#FF6B6B" or (ok and "#7EE08A" or "#5A5A5A"))
end

window.startButton.onClick = function()
    if S.phase then
        B.stop()          -- para onde esta: nao volta ao DP
        outcome, note = "aborted", "parado pelo painel"
    elseif not B.canSeal() then
        note = "ainda ha 5 dias ou mais de biju"
    elseif not B.ready() then
        note = B.problem()
    elseif not nearTown(40) then
        note = "leve o personagem ate o DP de Konoha"
    else
        B.start()
    end
    paint()
end
window.closeButton.onClick = function() window:hide() end

function B.showPanel(on)
    if on then paint() window:show() window:raise() else window:hide() end
end

local openButton = UI.Button("AUTO SELAR BIJUU", function()
    if window:isVisible() then window:hide() return end
    paint()
    window:show()
    window:raise()
    window:focus()
end)
-- mesmo visual dos outros botoes das abas (o zz_Design ja tinha pintado os que existiam antes): fonte do bot,
-- cor do bot, sem a imagem do botao e fundo preto translucido
local function paintOpenButton()
    pcall(function()
        openButton:setFont("verdana-11px-rounded")
        openButton:setImageSource("")
        openButton:setBackgroundColor("#00000066")
        local color = (storage.botDesign and storage.botDesign.color) or corText or "#F072DC"
        if openButton.paintedColor ~= color then
            openButton.paintedColor = color
            openButton:setColor(color)
        end
    end)
end
paintOpenButton()
macro(500, paintOpenButton)    -- o cliente repoe a cor ao passar o mouse

macro(1000, function()
    if window:isVisible() then paint() end
end)
