-- Painel de Summons (aba MAIN). Botao esquerdo em SUMMONS liga/desliga; botao direito abre o painel.
-- Cada cadastro: jutsu, nomes na tela (virgula; vazio = clones, que tem o nome do personagem), quantidade (opcional),
-- mensagem laranja (opcional) e recarga. Se faltar summon, invoca. Se a invocacao nao aumenta a quantidade, ou a fala
-- nao sai varias vezes, ou o summon ficou em outro andar: manda "kai" (tira TODOS os summons) e invoca tudo de novo.
-- O servidor nao informa o dono do summon: so conta como meu o que apareceu perto de mim logo apos a minha invocacao
-- (os IDs ficam guardados; o "kai" limpa). Clones tem o meu nome, entao sao sempre meus.
-- Cada cadastro tem a opcao "usar kai mesmo com este em recarga". Desmarcada: enquanto o summon existir e estiver em
-- recarga, a macro NAO usa "kai". Sem escolha, vem desmarcada para recarga de 30 s ou mais (ex.: Kyuubi).
-- O "kai" e principalmente para escada (imediato). No mesmo andar (summon correu atras de um mob) so depois de ficar
-- 20 s faltando SEM nenhum alvo marcado.
-- Dados por personagem em storage.summons. O arquivo carrega antes do zz_Design.lua para receber o design do bot.
setDefaultTab("Main")

local accent = corText or "#F072DC"
local WHITE, GRAY, RED, GREEN = "#FFFFFF", "#9A9A9A", "#FF6B6B", "#7EE08A"

local FLOOR_WAIT = 800      -- depois de trocar de andar, espera
local SAY_GAP = 600         -- intervalo minimo entre duas falas da macro
local RETRY = 1200          -- nova tentativa quando a fala nao saiu (vai espacando)
local FAILS_KAI = 3         -- tentativas sem fala antes do "kai"
local VERIFY = 1500         -- apos a fala, tempo para a quantidade aumentar
local KAI_TRIES = 4         -- repete o "kai" ate a fala sair
local KAI_MIN, KAI_MAX = 10000, 60000   -- intervalo entre "kai" por falha (dobra se nao resolve)
local LONG_CD = 30          -- sem escolha do usuario, recarga (s) a partir da qual o summon e protegido do "kai"
local LOST_WAIT = 20000     -- mesmo andar: tempo faltando, sem alvo, antes de um "kai" por falha
local CLAIM_RANGE = 3       -- distancia maxima de um summon recem-surgido para ser considerado meu

local characterName = g_game.getCharacterName()
storage.summons = storage.summons or {}
local data = storage.summons[characterName]
if not data then
    data = { on = false, list = { { spell = "bunshin no jutsu", names = "", count = "", orange = "", cooldown = 2, enabled = true } } }
    storage.summons[characterName] = data
end
data.list = data.list or {}
data.mine = data.mine or {}     -- [id da criatura] = true (so summons com nome proprio)

local function trim(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function namesOf(entry)
    local list = {}
    for piece in tostring(entry.names or ""):gmatch("[^,;]+") do
        local name = trim(piece):lower()
        if name ~= "" then list[#list + 1] = name end
    end
    return list
end

local function wanted(entry)
    local n = tonumber(entry.count)
    if n and n >= 1 then return math.floor(n) end
    return math.max(#namesOf(entry), 1)
end

local function orangeOf(entry)
    local text = trim(entry.orange)
    if text == "" then text = trim(entry.spell) end
    return text:lower()
end

-- quantos summons deste cadastro estao na tela (mesmo andar)
local function countOnScreen(entry, spectators)
    local names = namesOf(entry)
    local clone = #names == 0
    local wantedNames = {}
    for _, name in ipairs(names) do wantedNames[name] = true end
    local mine, myId, z, total = player:getName():lower(), player:getId(), posz(), 0
    for _, spec in ipairs(spectators) do
        if spec:getId() ~= myId and spec:getPosition().z == z then
            local name = spec:getName():lower()
            if clone then
                if name == mine then total = total + 1 end
            elseif wantedNames[name] and not spec:isPlayer() and data.mine[tostring(spec:getId())] then
                total = total + 1
            end
        end
    end
    return total
end

-- ------------------------------------------------------------------ dono do summon
local firstSeen = {}      -- [id] = quando a criatura apareceu pela primeira vez

local function seen(creature)
    local id = creature:getId()
    if not firstSeen[id] then firstSeen[id] = now end
    return firstSeen[id]
end

onCreatureAppear(function(creature)
    if creature and not creature:isPlayer() then seen(creature) end
end)

-- marca como meus os summons que surgiram depois de "since", perto de mim, ate completar a quantidade
local function claim(entry, spectators, since)
    local names = namesOf(entry)
    if #names == 0 then return end
    local wantedNames = {}
    for _, name in ipairs(names) do wantedNames[name] = true end
    local me, have, found = player:getPosition(), countOnScreen(entry, spectators), {}
    for _, spec in ipairs(spectators) do
        local pos = spec:getPosition()
        if not spec:isPlayer() and pos.z == me.z and wantedNames[spec:getName():lower()] and not data.mine[tostring(spec:getId())] then
            local distance = math.max(math.abs(pos.x - me.x), math.abs(pos.y - me.y))
            if seen(spec) > since and distance <= CLAIM_RANGE then found[#found + 1] = { id = spec:getId(), distance = distance } end
        end
    end
    table.sort(found, function(a, b) return a.distance < b.distance end)
    for i = 1, math.min(#found, wanted(entry) - have) do data.mine[tostring(found[i].id)] = true end
end

-- ------------------------------------------------------------------ execucao
local state = setmetatable({}, { __mode = "k" })   -- por cadastro: nao vai para o storage
local function st(entry)
    local s = state[entry]
    if not s then
        s = { floor = nil, lastCast = -100000, nextTry = 0, fails = 0, verifyUntil = nil, before = 0 }
        state[entry] = s
    end
    return s
end

local myFloor, floorAt, nextSay = nil, 0, 0
local kaiTries, lastKai, kaiWait = nil, -100000, KAI_MIN

local function resetEntries()
    for _, entry in ipairs(data.list) do
        local s = st(entry)
        s.floor, s.fails, s.verifyUntil, s.nextTry, s.missingSince = nil, 0, nil, 0, nil
    end
end

local function sendKai()
    kaiTries = (kaiTries or 0) + 1
    lastKai = now
    nextSay = now + 1000
    say("kai")
end

local function allowsKai(entry)
    if entry.allowKai == nil then return (tonumber(entry.cooldown) or 0) < LONG_CD end
    return entry.allowKai == true
end

-- falso se o "kai" tiraria um summon de recarga longa que nao daria para invocar de novo agora
local function kaiAllowed()
    local z = posz()
    for _, entry in ipairs(data.list) do
        local cooldown = tonumber(entry.cooldown) or 0
        if entry.enabled and not allowsKai(entry) then
            local s = st(entry)
            local exists = (s.have or 0) > 0 or (s.floor ~= nil and s.floor ~= z)
            if exists and now - s.lastCast < cooldown * 1000 then return false end
        end
    end
    return true
end

-- Kyuubi do Madara nao sai na forma Rikudou: nao tenta (nem conta como falha)
local function blocked(entry)
    return MadaraForms ~= nil and MadaraForms.form == "rikudou" and trim(entry.spell):lower() == "kuchiyose kyuubi no jutsu"
end

-- "kai" por falha: respeita um intervalo que dobra enquanto o problema continuar
local function failKai(s)
    if not s.missingSince or now - s.missingSince < LOST_WAIT then return false end
    if now - lastKai < kaiWait or not kaiAllowed() then return false end
    kaiWait = math.min(kaiWait * 2, KAI_MAX)
    sendKai()
    return true
end

onTalk(function(name, level, mode, text)
    if name ~= player:getName() then return end
    local said = trim(text):lower()
    if said == "kai" then
        kaiTries, lastKai = nil, now
        data.mine = {}              -- nao existe mais nenhum summon meu
        nextSay = now + 300
        resetEntries()
        return
    end
    for _, entry in ipairs(data.list) do
        if entry.enabled and said == orangeOf(entry) then
            local s = st(entry)
            s.lastCast, s.fails = now, 0
            s.claimSince = (s.saidAt and now - s.saidAt < 2000) and s.saidAt or (now - 200)
            s.claimUntil = now + VERIFY
            s.verifyUntil = now + VERIFY
            s.nextTry = now + math.max((tonumber(entry.cooldown) or 0) * 1000, VERIFY)
        end
    end
end)

macro(200, function()
    local spectators = getSpectators()
    for _, spec in ipairs(spectators) do
        if not spec:isPlayer() then seen(spec) end
    end
    if not data.on then return end
    local z = posz()
    if z ~= myFloor then myFloor, floorAt = z, now end

    local missing, allThere = {}, true
    for _, entry in ipairs(data.list) do
        if entry.enabled and trim(entry.spell) ~= "" and not blocked(entry) then
            local s = st(entry)
            if s.claimUntil then
                if now <= s.claimUntil then claim(entry, spectators, s.claimSince) else s.claimUntil = nil end
            end
            local have = countOnScreen(entry, spectators)
            s.have = have
            if s.verifyUntil and have > s.before then s.verifyUntil = nil end      -- a invocacao funcionou
            if have >= wanted(entry) then
                s.floor, s.fails, s.verifyUntil, s.missingSince = z, 0, nil, nil
            else
                allThere = false
                -- com um alvo marcado os summons podem estar longe lutando: a contagem so comeca sem alvo
                if not s.missingSince or g_game.getAttackingCreature() then s.missingSince = now end
                if have > 0 then s.floor = z end
                missing[#missing + 1] = { entry = entry, s = s, have = have }
            end
        end
    end
    if allThere then
        kaiTries, kaiWait = nil, KAI_MIN
        return
    end
    if now - floorAt < FLOOR_WAIT or now < nextSay then return end

    if kaiTries then                      -- "kai" ainda nao confirmado
        if kaiTries < KAI_TRIES then return sendKai() end
        kaiTries = nil
        resetEntries()
    end

    for _, item in ipairs(missing) do
        local entry, s = item.entry, item.s
        local ready = now - s.lastCast >= (tonumber(entry.cooldown) or 0) * 1000

        if s.floor and s.floor ~= z and item.have == 0 then   -- ficou em outro andar
            if ready and kaiAllowed() then return sendKai() end
        elseif s.verifyUntil then
            if now >= s.verifyUntil then                        -- falou, mas a quantidade nao aumentou
                if ready and failKai(s) then return end
                if ready then s.verifyUntil = nil end
            end
        elseif s.fails >= FAILS_KAI and ready and failKai(s) then
            s.fails = 0
            return
        elseif ready and now >= s.nextTry then
            s.before = item.have
            s.saidAt = now
            s.fails = s.fails + 1
            s.nextTry = now + math.min(RETRY * s.fails, 8000)
            nextSay = now + SAY_GAP
            say(trim(entry.spell))
            return
        end
    end
end)

-- ------------------------------------------------------------------ botao da aba MAIN
local holder = setupUI([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: SUMMONS
    $on:
      color: ]] .. accent .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])
holder.title:setOn(data.on == true)
holder.title.onClick = function(widget)
    data.on = not data.on
    widget:setOn(data.on)
    resetEntries()
    kaiTries = nil
end

-- usado pela Fila diaria para ligar e desligar o macro de Summons
SummonsSwitch = {
    isOn = function() return data.on == true end,
    set = function(on)
        data.on = on == true
        holder.title:setOn(data.on)
        resetEntries()
        kaiTries = nil
    end,
}

-- ------------------------------------------------------------------ janela
local function field(id, y, label)
    return "  Label\n    anchors.top: parent.top\n    anchors.left: parent.left\n    margin-top: " .. y
        .. "\n    margin-left: 292\n    font: verdana-11px-rounded\n    color: #9A9A9A\n    text-auto-resize: true\n    text: " .. label
        .. "\n  TextEdit\n    id: " .. id .. "\n    anchors.top: parent.top\n    anchors.left: parent.left\n    anchors.right: parent.right\n"
        .. "    margin-top: " .. (y + 16) .. "\n    margin-left: 292\n    margin-right: 12\n"
end

local layout = [[
UIWindow
  size: 580 380
  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    text-align: center
    font: verdana-11px-rounded
    text: ~~ SUMMONS ~~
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

  ScrollablePanel
    id: listScroll
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-top: 36
    margin-left: 12
    margin-bottom: 44
    width: 258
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

  Label
    id: formTitle
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 36
    margin-left: 292
    font: verdana-11px-rounded
    text-auto-resize: true
    text: NOVO SUMMON

]]
.. field("spell", 58, "Jutsu (o que se digita no jogo)")
.. field("names", 102, "Nomes na tela (virgula; vazio = clone)")
.. field("count", 146, "Quantidade na tela (opcional)")
.. field("orange", 190, "Mensagem laranja (vazio = jutsu)")
.. field("cooldown", 234, "Recarga do jutsu (s)")
.. [[
  CheckBox
    id: allowKai
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 280
    margin-left: 292
    margin-right: 12
    font: verdana-11px-rounded
    text: Permitir Kai com este summon ativo

  Button
    id: save
    text: Adicionar
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 304
    margin-left: 292
    size: 110 22
    font: verdana-11px-rounded

  Button
    id: cancel
    text: Cancelar
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 304
    margin-left: 410
    size: 90 22
    font: verdana-11px-rounded

  Label
    id: status
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 332
    margin-left: 292
    margin-right: 12
    font: verdana-11px-rounded
    color: #9A9A9A

  Button
    id: closeButton
    text: Fechar
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    margin-bottom: 10
    size: 100 22
    font: verdana-11px-rounded
]]

local window = setupUI(layout, g_ui.getRootWidget())
window:hide()
window:breakAnchors()
do
    local ok, w, h = pcall(function()
        local root = g_ui.getRootWidget()
        return root:getWidth(), root:getHeight()
    end)
    if ok and type(w) == "number" then
        window:setPosition({ x = math.max(0, math.floor((w - 580) / 2)), y = math.max(0, math.floor((h - 380) / 2)) })
    else
        window:setPosition({ x = 200, y = 100 })
    end
end
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, false) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end

local function child(id) return window:recursiveGetChildById(id) end
local rows, status, formTitle = child("rows"), child("status"), child("formTitle")
local inputs = {}
for _, id in ipairs({ "spell", "names", "count", "orange", "cooldown" }) do inputs[id] = child(id) end
formTitle:setColor(accent)

local editing = nil
local refresh

local function clearForm()
    editing = nil
    for _, input in pairs(inputs) do input:setText("") end
    inputs.cooldown:setText("4")
    child("allowKai"):setChecked(true)
    formTitle:setText("NOVO SUMMON")
    child("save"):setText("Adicionar")
end

local function note(text, color)
    status:setText(text)
    status:setColor(color or GRAY)
end

local ROW = [[
UIWidget
  height: 40
  background-color: #FFFFFF12
  Label
    id: name
    phantom: true
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 5
    margin-left: 8
    width: 180
    font: verdana-11px-rounded
  Label
    id: info
    phantom: true
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 22
    margin-left: 8
    width: 180
    font: verdana-11px-rounded
    color: #9A9A9A
  Button
    id: toggle
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 10
    margin-right: 28
    size: 34 20
    font: verdana-11px-rounded
  Button
    id: remove
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 10
    margin-right: 4
    size: 20 20
    text: X
    color: #FF5555
    font: verdana-11px-rounded
]]

refresh = function()
    rows:destroyChildren()
    for index, entry in ipairs(data.list) do
        local row = setupUI(ROW, rows)
        local names = trim(entry.names)
        if names == "" then names = "clones" end
        row.name:setText(trim(entry.spell):sub(1, 28))
        row.name:setColor(entry.enabled and WHITE or GRAY)
        row.info:setText((names .. " x" .. wanted(entry) .. " | " .. (tonumber(entry.cooldown) or 0) .. "s"
            .. (allowsKai(entry) and "" or " (sem kai)")):sub(1, 40))
        row.toggle:setText(entry.enabled and "ON" or "OFF")
        row.toggle:setColor(entry.enabled and GREEN or RED)
        row.toggle.onClick = function()
            entry.enabled = not entry.enabled
            refresh()
        end
        row.remove.onClick = function()
            table.remove(data.list, index)
            clearForm()
            refresh()
            note("Removido.")
        end
        row.onClick = function()
            editing = entry
            for id, input in pairs(inputs) do input:setText(tostring(entry[id] or "")) end
            child("allowKai"):setChecked(allowsKai(entry))
            formTitle:setText("EDITANDO")
            child("save"):setText("Salvar")
            note("")
        end
    end
end

child("save").onClick = function()
    local spell = trim(inputs.spell:getText())
    if spell == "" then return note("Digite o jutsu.", RED) end
    if spell:lower() == "kai" then return note("O kai e usado pela propria macro.", RED) end
    local count = trim(inputs.count:getText())
    if count ~= "" and not (tonumber(count) and tonumber(count) >= 1) then return note("Quantidade invalida.", RED) end
    local cooldown = tonumber((trim(inputs.cooldown:getText()):gsub(",", ".")))
    if not cooldown or cooldown < 0 then return note("Recarga invalida.", RED) end
    local entry = editing
    if not entry then
        entry = { enabled = true }
        data.list[#data.list + 1] = entry
    end
    entry.spell, entry.names, entry.count = spell, trim(inputs.names:getText()), count
    entry.orange, entry.cooldown = trim(inputs.orange:getText()), cooldown
    entry.allowKai = child("allowKai"):isChecked() == true
    clearForm()
    resetEntries()
    refresh()
    note("Salvo.", GREEN)
end

child("cancel").onClick = function()
    clearForm()
    note("")
end

local function close() window:hide() end
child("closeButton").onClick = close
child("closeX").onClick = close

local function openPanel(widget, mousePos, mouseButton)
    if mouseButton ~= 2 then return false end          -- 2 = botao direito
    clearForm()
    refresh()
    note("Clique num summon da lista para editar.")
    window:show()
    window:raise()
    window:focus()
    return true
end
holder.title.onMouseRelease = openPanel
holder.onMouseRelease = openPanel
