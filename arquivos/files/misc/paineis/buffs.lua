-- Painel de Buffs (novo visual). Abre com o botao direito em BUFFS, como antes.
-- Usa os MESMOS dados do painel antigo (storage.especiaisConfig[mundo][personagem].spells, chave = mensagem laranja):
-- formato, ordem (index) e o macro de buffs do C_Loader nao mudam. O painel antigo continua no C_Loader, escondido.
-- Esquerda: lista de buffs (arraste para mudar a prioridade). Direita: formulario (adicionar/editar).
-- Uso do buff: AUTOMATICO (usa sozinho quando pronto) ou TECLA (so usa enquanto a tecla estiver segurada).
if not (spellsCaster and spellsCaster.macro and spellsCaster.refreshSpells and storage and storage.especiaisConfig and PanelKit) then return end

local accent = corText or "#F072DC"
local RED, GRAY, TEXT, WHITE, GREEN, CYAN, PINK, ORANGE = "#FF6B6B", "#9A9A9A", "#E6E6E6", "#FFFFFF", "#7EE08A", "#00FFFF", "#FF7FB0", "#FFA64D"

local window = setupUI([[
UIWindow
  size: 740 520
  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    text-align: center
    font: verdana-11px-rounded
    text: ~~ BUFFS ~~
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

  Panel
    id: importBar
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 8
    margin-left: 12
    margin-right: 14
    height: 22
    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 4
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Buffs de outro personagem ou bot:
    Button
      id: pickButton
      anchors.top: parent.top
      anchors.left: parent.left
      margin-left: 236
      width: 200
      height: 20
      font: verdana-11px-rounded
      text: Buscar e escolher...
      color: #00FFFF

  Label
    id: hint
    anchors.top: importBar.bottom
    anchors.left: parent.left
    width: 330
    height: 30
    margin-top: 6
    margin-left: 12
    font: verdana-11px-rounded
    color: #9A9A9A
    text-wrap: true
    text-align: left

  ScrollablePanel
    id: listScroll
    anchors.top: hint.bottom
    anchors.left: parent.left
    anchors.bottom: separator.top
    width: 330
    margin-top: 6
    margin-left: 12
    margin-bottom: 8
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

  VerticalSeparator
    id: divider
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: listBar.right
    margin-left: 8

  Panel
    id: form
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: divider.right
    anchors.right: parent.right
    margin-left: 12
    margin-right: 14

    Label
      id: formTitle
      anchors.top: parent.top
      anchors.left: parent.left
      font: verdana-11px-rounded
      color: #F072DC
      text: NOVO BUFF

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 24
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Jutsu (o que se digita no jogo)
    TextEdit
      id: spell
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 40

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 68
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Mensagem laranja
    CheckBox
      id: same
      anchors.top: parent.top
      anchors.right: parent.right
      margin-top: 68
      width: 120
      font: verdana-11px-rounded
      text: igual ao jutsu
    TextEdit
      id: orange
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 84

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 112
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Recarga (s)
    TextEdit
      id: cooldown
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 128
      width: 110

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 112
      margin-left: 122
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Dura (s)
    TextEdit
      id: active
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 128
      margin-left: 122
      width: 110

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 158
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Uso
    BotSwitch
      id: auto
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 174
      width: 110
      height: 20
      text: Automatico
      font: verdana-11px-rounded
      image-source:
      background-color: #FFFFFF14
      $on:
        color: #F072DC
      $!on:
        color: #FFFFFF
    TextEdit
      id: keyText
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 174
      margin-left: 118
      width: 100
      editable: false
    Button
      id: capture
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 174
      margin-left: 224
      width: 114
      height: 20
      font: verdana-11px-rounded
      text: Capturar tecla
      color: #FFCA70

    CheckBox
      id: mlOn
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 204
      width: 190
      font: verdana-11px-rounded
      text: Garantir pelo ML (ML ate:)
    TextEdit
      id: mlMax
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 202
      margin-left: 196
      width: 60
    Button
      id: mlNow
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 202
      margin-left: 262
      width: 76
      height: 20
      font: verdana-11px-rounded
      text: ML atual
      color: #FFCA70

    Label
      id: help
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 232
      height: 88
      font: verdana-11px-rounded
      color: #9A9A9A
      text-wrap: true
      text-align: left

    Label
      id: status
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 324
      height: 16
      font: verdana-11px-rounded
      color: #FF6B6B

    Button
      id: save
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 348
      width: 130
      height: 22
      font: verdana-11px-rounded
      text: Adicionar buff
      color: #7EE08A
    Button
      id: cancel
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 348
      margin-left: 138
      width: 100
      height: 22
      font: verdana-11px-rounded
      text: Novo buff
    Button
      id: test
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 348
      margin-left: 246
      width: 90
      height: 22
      font: verdana-11px-rounded
      text: Testar
      color: #00FFFF

  UIWidget
    id: grip
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 2
    size: 60 3
    background-color: #FFFFFF88
    phantom: true

  ResizeBorder
    id: bottomResizeBorder
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    height: 8
    minimum: 500
    maximum: 840

  HorizontalSeparator
    id: separator
    anchors.right: parent.right
    anchors.left: parent.left
    anchors.bottom: closeButton.top
    margin-bottom: 6
    margin-left: 8
    margin-right: 8

  Button
    id: closeButton
    text: Fechar
    font: verdana-11px-rounded
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    margin-bottom: 10
    size: 100 22
]], g_ui.getRootWidget())
window:hide()
if BotPanelSkin then BotPanelSkin.register(window, 69) end

-- tamanho: arraste a borda de baixo (minimo 500 para os botoes continuarem visiveis); altura lembrada entre sessoes
local MIN_HEIGHT, MAX_HEIGHT = 500, 840
storage.buffsPanel = storage.buffsPanel or {}
local panelConfig = storage.buffsPanel
window:breakAnchors()
do
    local ok, rootWidth, rootHeight = pcall(function()
        local root = g_ui.getRootWidget()
        return root:getWidth(), root:getHeight()
    end)
    local height = math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, tonumber(panelConfig.height) or 520))
    window:setHeight(height)
    if ok and type(rootWidth) == "number" and type(rootHeight) == "number" then
        window:setPosition({ x = math.max(0, math.floor((rootWidth - 740) / 2)), y = math.max(0, math.floor((rootHeight - height) / 2)) })
    else
        window:setPosition({ x = 200, y = 100 })
    end
end
local function rememberHeight()
    local height = window:getHeight()
    if type(height) == "number" and height ~= panelConfig.height then panelConfig.height = height end
end

local NL = string.char(10)
local function child(id) return window:recursiveGetChildById(id) end
local rowsPanel = child("rows")
local hint = child("hint")
local F = {}
for _, id in ipairs({ "formTitle", "spell", "same", "orange", "cooldown", "active", "auto", "keyText", "capture", "mlOn", "mlMax", "mlNow", "help", "status",
    "save", "cancel", "test", "pickButton" }) do F[id] = child(id) end
F.help:setText("Automatico: usa sozinho quando estiver pronto." .. NL
    .. "Tecla: so usa enquanto a tecla estiver segurada." .. NL
    .. "Recarga e Dura contam da mensagem laranja." .. NL
    .. "Tela: mostra o contador no jogo (segure Ctrl para mover)." .. NL
    .. "ML: usa de novo se o ML cair ate o valor (buff removido)." .. NL
    .. "A ordem da lista e a prioridade (arraste).")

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
    anchors.right: parent.right
    margin-top: 5
    margin-right: 108
    font: verdana-11px-rounded
    text-align: left
    color: #FFFFFF
  Label
    id: info
    phantom: true
    anchors.top: name.bottom
    anchors.left: num.right
    anchors.right: parent.right
    margin-top: 2
    font: verdana-11px-rounded
    text-align: left
    color: #9A9A9A
  Label
    id: state
    phantom: true
    anchors.top: info.bottom
    anchors.left: num.right
    anchors.right: parent.right
    margin-top: 2
    font: verdana-11px-rounded
    text-align: left
  Button
    id: rm
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 5
    margin-right: 6
    size: 20 18
    color: #FF5555
    font: verdana-11px-rounded
  Button
    id: ts
    text: Tela
    anchors.top: parent.top
    anchors.right: rm.left
    margin-top: 5
    margin-right: 3
    size: 38 18
    font: verdana-11px-rounded
  Button
    id: en
    text: ON
    anchors.top: parent.top
    anchors.right: ts.left
    margin-top: 5
    margin-right: 3
    size: 32 18
    font: verdana-11px-rounded
]]

-- ---------------------------------------------------------------- dados
local worldName, characterName = g_game.getWorldName(), g_game.getCharacterName()
local function config()
    local world = storage.especiaisConfig[worldName]
    return world and world[characterName]
end
local function buffType() local c = config() return (c and c.selected and c.selected.type) or "Buffs" end

-- buffs ordenados por index (so do tipo mostrado)
local function list()
    local out = {}
    local c = config()
    for _, entry in pairs(c and c.spells or {}) do
        if entry.type == nil or entry.type == buffType() then out[#out + 1] = entry end
    end
    table.sort(out, function(a, b) return (a.index or 0) < (b.index or 0) end)
    return out
end

local function refreshGame() pcall(spellsCaster.refreshSpells) end   -- refaz os contadores na tela e a lista de uso

local trim = PanelKit.trim
local function nowSeconds() local ok, t = pcall(function() return os.time() end) return ok and t or 0 end

local selected = nil
local rows = {}
local build

local function stateOf(entry)
    if not entry.enabled then return "DESLIGADO", GRAY end
    local t = nowSeconds()
    if entry.activeTime and entry.activeTime >= t then return "ATIVO " .. (entry.activeTime - t) .. "s", ORANGE end
    if entry.cooldownTime and entry.cooldownTime >= t then return "RECARGA " .. (entry.cooldownTime - t) .. "s", PINK end
    return "PRONTO", GREEN
end

local function paintRow(row)
    local entry = row.entry
    row.name:setText(firstLetterUpper(tostring(entry.castSpellName or entry.spellName or "?")))
    local use = (entry.key == nil or entry.key == "AUTO") and "automatico" or ("tecla [" .. tostring(entry.key) .. "]")
    row.info:setText("recarga " .. tostring(entry.cooldownTotal) .. "s  |  dura " .. tostring(entry.activeTotal) .. "s  |  " .. use
        .. (entry.mlCheck and ("  |  ML<=" .. tostring(entry.mlMax)) or ""))
    row.en:setText(entry.enabled and "ON" or "OFF")
    row.en:setColor(entry.enabled and GREEN or GRAY)
    row.ts:setColor(entry.showTimer and accent or GRAY)
    row.widget:setBackgroundColor(entry == selected and "#FFFFFF38" or "#FFFFFF12")
    row.widget:setTooltip("Jutsu: " .. tostring(entry.spellName) .. string.char(10) .. "Mensagem laranja: " .. tostring(entry.castSpellName))
end

local function paintState(row)
    local text, color = stateOf(row.entry)
    row.state:setText(text)
    row.state:setColor(color)
end

local function renumber() PanelKit.numberRows(rowsPanel) end

-- ---------------------------------------------------------------- formulario
local capturing, capturedKey = false, ""

local note = PanelKit.noteFor(F.status, RED)

local function setCapturing(on)
    capturing = on
    F.capture:setText(on and "Aperte a tecla..." or "Capturar tecla")
    F.capture:setColor(on and accent or "#FFCA70")
end

local function setKey(text)
    capturedKey = text or ""
    F.keyText:setText(capturedKey)
end

local function setAuto(on)
    F.auto.flag = on
    F.auto:setOn(on)
    F.keyText:setEnabled(not on)
    F.capture:setEnabled(not on)
    if on then setCapturing(false) end
end

local function clearForm()
    selected = nil
    setCapturing(false)
    setKey("")
    setAuto(true)
    F.spell:setText("")
    F.orange:setText("")
    F.same:setChecked(true)
    F.orange:setEnabled(false)
    F.cooldown:setText("")
    F.active:setText("")
    F.mlOn:setChecked(false)
    F.mlMax:setText("")
    F.formTitle:setText("NOVO BUFF")
    F.save:setText("Adicionar buff")
    F.cancel:setVisible(false)
end

local function loadForm(entry)
    setCapturing(false)
    F.spell:setText(tostring(entry.spellName or ""))
    local same = entry.castSpellName == nil or entry.castSpellName == entry.spellName
    F.same:setChecked(same)
    F.orange:setText(tostring(entry.castSpellName or entry.spellName or ""))
    F.orange:setEnabled(not same)
    F.cooldown:setText(tostring(entry.cooldownTotal or ""))
    F.active:setText(tostring(entry.activeTotal or 0))
    F.mlOn:setChecked(entry.mlCheck == true)
    F.mlMax:setText(entry.mlMax and tostring(entry.mlMax) or "")
    local auto = entry.key == nil or entry.key == "AUTO"
    setKey(auto and "" or tostring(entry.key))
    setAuto(auto)
    F.formTitle:setText("EDITANDO BUFF")
    F.save:setText("Salvar alteracoes")
    F.cancel:setVisible(true)
end

local function choose(entry)
    selected = entry
    for _, row in ipairs(rows) do paintRow(row) end
    loadForm(entry)
    note("")
end

-- captura de tecla: um unico onKeyPress, so age enquanto "capturing"
onKeyPress(function(keys)
    if not capturing then return end
    local name = tostring(keys or "")
    if name == "Escape" then
        setCapturing(false)
        return note("Captura cancelada.")
    end
    if name == "" or name == "Ctrl" or name == "Shift" or name == "Alt" then return end
    setKey(name)
    setCapturing(false)
    note("Tecla capturada: " .. name, GREEN)
end)

F.capture.onClick = function()
    if F.auto.flag then return end
    setCapturing(not capturing)
    if capturing then note("Aperte a tecla (ou combinacao) que quer usar.", CYAN) else note("") end
end
F.auto.onClick = function() setAuto(not F.auto.flag) end
F.auto:setTooltip("Automatico: usa sozinho quando estiver pronto. Desligado: so usa enquanto a tecla escolhida estiver segurada.")
F.capture:setTooltip("Clique e aperte a tecla ou combinacao (ex.: Ctrl+Q). Esc cancela.")
F.same.onCheckChange = function(self, checked)
    F.orange:setEnabled(not checked)
    if not checked and trim(F.orange:getText()) == "" then F.orange:setText(F.spell:getText()) end
end
F.spell.onTextChange = function(self, text)
    if F.same:isChecked() then F.orange:setText(text) end
end
F.cooldown:setTooltip("Tempo ate poder usar de novo, em segundos.")
F.active:setTooltip("Quanto tempo o buff dura depois de usado, em segundos (0 = sem contagem).")
F.mlOn:setTooltip("Se algum jutsu remover este buff, usa de novo quando o ML cair ate o valor ao lado, mesmo com a recarga correndo." .. NL
    .. "Valor sugerido ao ligar: 25 para o 1o buff e 60 para o 2o (os do antigo Buffs Alt); mude se quiser." .. NL
    .. "Com espacamento e recuo automaticos: se o ML nao subir depois do uso, espera cada vez mais antes de tentar de novo." .. NL
    .. "Transformacoes que dao muito ML (ex.: Madara) contam como buff ativo: so usa quando o ML voltar ao normal.")
F.mlMax:setTooltip("Maior ML que o personagem tem SEM este buff. Se o ML ficar igual ou menor, o buff foi removido.")
F.mlNow:setTooltip("Usa o ML de agora como limite. Clique quando o buff estiver desligado.")
-- valores de antes, quando isto era o Buffs Alt: 1o buff com ML ate 25, 2o buff com ML ate 60 (o jogador muda se quiser)
local ML_DEFAULTS = { 25, 60 }
F.mlOn.onCheckChange = function(self, checked)
    if not checked or trim(F.mlMax:getText()) ~= "" then return end
    local others = 0
    for _, entry in ipairs(list()) do
        if entry ~= selected and entry.mlCheck then others = others + 1 end
    end
    F.mlMax:setText(tostring(ML_DEFAULTS[math.min(others + 1, #ML_DEFAULTS)]))
end
F.mlNow.onClick = function()
    local ok, value = pcall(function() return player:getSkillLevel(3) end)
    if not ok or type(value) ~= "number" then return note("Nao consegui ler o ML.") end
    F.mlMax:setText(tostring(value))
    note("Limite = ML atual (" .. value .. "). Use com o buff DESLIGADO.", CYAN)
end

local function readForm()
    local spell = trim(F.spell:getText()):lower()
    if spell == "" then return nil, "Digite o jutsu." end
    local orange = F.same:isChecked() and spell or trim(F.orange:getText()):lower()
    if orange == "" then orange = spell end
    local cooldown = tonumber(trim(F.cooldown:getText()))
    if not cooldown or cooldown < 1 or cooldown > 3600 then return nil, "Recarga deve ser de 1 a 3600 segundos." end
    local active = tonumber(trim(F.active:getText())) or 0
    if active < 0 or active > 3600 then return nil, "Dura deve ser de 0 a 3600 segundos." end
    local key
    if F.auto.flag then
        key = "AUTO"
    else
        key = capturedKey
        if key == "" then return nil, "Capture uma tecla ou ligue Automatico." end
    end
    local mlCheck, mlMax = F.mlOn:isChecked(), nil
    if mlCheck then
        mlMax = tonumber(trim(F.mlMax:getText()))
        if not mlMax or mlMax < 1 or mlMax > 99999 then return nil, "ML ate: digite o ML sem o buff (ou clique ML atual com o buff desligado)." end
        mlMax = math.floor(mlMax)
    else
        mlMax = tonumber(trim(F.mlMax:getText()))
    end
    return { spell = spell, orange = orange, cooldown = math.floor(cooldown), active = math.floor(active), key = key,
        mlCheck = mlCheck, mlMax = mlMax }
end

local function reindex()
    for position, entry in ipairs(list()) do entry.index = position end
end

F.save.onClick = function()
    local data, problem = readForm()
    if not data then return note(problem) end
    local c = config()
    if not c then return note("Configuracao de buffs indisponivel.") end
    if selected then
        local oldKey = selected.castSpellName
        if data.orange ~= oldKey then
            if c.spells[data.orange] ~= nil then return note("Ja existe um buff com essa mensagem laranja.") end
            c.spells[oldKey] = nil                                   -- a chave e a mensagem laranja
            c.spells[data.orange] = selected
        end
        selected.castSpellName, selected.spellName = data.orange, data.spell
        selected.cooldownTotal, selected.activeTotal, selected.key = data.cooldown, data.active, data.key
        selected.mlCheck, selected.mlMax = data.mlCheck, data.mlMax
        refreshGame()
        for _, row in ipairs(rows) do paintRow(row) end
        return note("Alteracoes salvas.", GREEN)
    end
    if c.spells[data.orange] ~= nil then return note("Esse buff ja existe (mesma mensagem laranja). Selecione-o para editar.") end
    c.spells[data.orange] = {
        castSpellName = data.orange, spellName = data.spell, activeTotal = data.active, cooldownTotal = data.cooldown,
        index = #list() + 1, type = buffType(), enabled = true, key = data.key, showTimer = true,
        mlCheck = data.mlCheck, mlMax = data.mlMax,
    }
    refreshGame()
    build()
    clearForm()
    for _, row in ipairs(rows) do paintRow(row) end
    note("Buff adicionado.", GREEN)
end

F.cancel.onClick = function()
    clearForm()
    for _, row in ipairs(rows) do paintRow(row) end
    note("")
end

F.test.onClick = function()
    local spell = trim(F.spell:getText()):lower()
    if spell == "" then return note("Digite o jutsu para testar.") end
    say(spell)
    note("Testando: " .. spell, GREEN)
end
F.test:setTooltip("Lanca o jutsu agora, para conferir se o nome esta certo")

-- ---------------------------------------------------------------- lista
local function makeRow(entry)
    local widget = setupUI(ROW, rowsPanel)
    local row = { widget = widget, entry = entry }
    for _, id in ipairs({ "num", "name", "info", "state", "rm", "ts", "en" }) do row[id] = widget:recursiveGetChildById(id) end
    widget.row = row
    rows[#rows + 1] = row

    widget.onClick = function() choose(entry) end
    row.en.onClick = function()
        entry.enabled = not entry.enabled
        refreshGame()
        paintRow(row)
        paintState(row)
    end
    row.ts.onClick = function()
        entry.showTimer = not entry.showTimer
        refreshGame()
        paintRow(row)
    end
    row.en:setTooltip("Ligar/desligar este buff")
    row.ts:setTooltip("Tela: mostra ou esconde o contador deste buff no jogo")
    row.rm:setTooltip("Remover (clique duas vezes)")
    PanelKit.confirmClick(row.rm, function()
        local c = config()
        if c then c.spells[entry.castSpellName] = nil end
        if selected == entry then clearForm() end
        reindex()
        refreshGame()
        build()
    end)

    -- arrastar para reordenar (a ordem da lista e a prioridade de uso)
    PanelKit.enableReorder(widget, rowsPanel, {
        onDrop = function(ordered)
            for position, buff in ipairs(ordered) do buff.index = position end
            -- a lista de uso guarda as mesmas tabelas: basta reordenar por index (sem refazer os contadores na tela)
            local used = spellsCaster.spells and spellsCaster.spells[buffType()]
            if type(used) == "table" then table.sort(used, function(a, b) return (a.index or 0) < (b.index or 0) end) end
            renumber()
        end,
    })

    paintRow(row)
    paintState(row)
    return row
end

build = function()
    for _, widget in ipairs(rowsPanel:getChildren()) do widget:destroy() end
    rows = {}
    local entries = list()
    for _, entry in ipairs(entries) do makeRow(entry) end
    renumber()
    if #entries == 0 then
        PanelKit.emptyLabel(rowsPanel, "Nenhum buff ainda. Use o formulario ao lado.")
    end
end

-- ---------------------------------------------------------------- copiar de outro personagem / outro bot
-- Varre TODAS as pastas em /bot/ (qualquer nome, inclusive as dos amigos) e le storage/profile_*.json.
-- O que vale e a ESTRUTURA (especiaisConfig -> mundo -> personagem -> spells), nao o nome da pasta.
-- Bots que guardam em outro formato simplesmente nao aparecem. So le; nada e alterado nas outras pastas.
local scanItems = {}          -- rotulo da opcao -> { world, character, folder, spells }
local PLACEHOLDER = "(clique em Buscar bots)"

local function ownFolder()
    local ok, name = pcall(function() return modules.game_bot.contentsPanel.config:getCurrentOption().text end)
    return ok and name or ""
end

local function countBuffs(spells)
    local n = 0
    if type(spells) ~= "table" then return 0 end
    for _, entry in pairs(spells) do
        if type(entry) == "table" and entry.spellName and entry.cooldownTotal then n = n + 1 end
    end
    return n
end

-- nome simples de uma entrada da listagem (aceita "pasta", "pasta/" ou caminho completo)
local function baseName(entry)
    return (tostring(entry):gsub("/+$", ""):match("([^/]+)$"))
end

local scanStats = { folders = 0, storages = 0, profiles = 0, parsed = 0, especiais = 0 }

local function scanBots()
    local found = {}
    scanStats = { folders = 0, storages = 0, profiles = 0, parsed = 0, especiais = 0 }
    local own = ownFolder()
    local ok, folders = pcall(g_resources.listDirectoryFiles, "/bot/", false, false)   -- com a barra final: o sandbox so aceita caminhos que comecam com "/bot/"
    if not ok or type(folders) ~= "table" then return found end
    for _, entry in ipairs(folders) do
        local folder = baseName(entry)
        if folder and folder ~= "" then
            scanStats.folders = scanStats.folders + 1
            local dir = "/bot/" .. folder .. "/storage"
            local okFiles, files = pcall(g_resources.listDirectoryFiles, dir, false, false)
            if okFiles and type(files) == "table" and #files > 0 then
                scanStats.storages = scanStats.storages + 1
                for _, fileEntry in ipairs(files) do
                    local file = baseName(fileEntry)
                    if file and file:match("^profile_%d+%.json$") then
                        scanStats.profiles = scanStats.profiles + 1
                        local okRead, data = pcall(function() return json.decode(g_resources.readFileContents(dir .. "/" .. file)) end)
                        if okRead and type(data) == "table" then
                            scanStats.parsed = scanStats.parsed + 1
                            local especiais = data.especiaisConfig
                            if type(especiais) == "table" then
                                scanStats.especiais = scanStats.especiais + 1
                                for world, chars in pairs(especiais) do
                                    if type(chars) == "table" then
                                        for character, conf in pairs(chars) do
                                            local count = type(conf) == "table" and countBuffs(conf.spells) or 0
                                            if count > 0 and not (folder == own and character == characterName and world == worldName) then
                                                found[#found + 1] = { world = world, character = character, folder = folder, spells = conf.spells, count = count }
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    table.sort(found, function(a, b)
        local aSame, bSame = a.world == worldName, b.world == worldName
        if aSame ~= bSame then return aSame end
        if a.folder ~= b.folder then return a.folder:lower() < b.folder:lower() end
        return a.character:lower() < b.character:lower()
    end)
    return found
end

-- mesmo personagem repetido em varias pastas com os mesmos buffs vira UMA linha (so conta "+N pastas")
local function signature(spells)
    local parts = {}
    for key, entry in pairs(spells) do
        if type(entry) == "table" then
            parts[#parts + 1] = table.concat({ tostring(key), tostring(entry.spellName), tostring(entry.cooldownTotal),
                tostring(entry.activeTotal), tostring(entry.key), tostring(entry.index) }, "|")
        end
    end
    table.sort(parts)
    return table.concat(parts, ";")
end

local function dedupe(items)
    local out, seen = {}, {}
    for _, item in ipairs(items) do
        local id = item.world .. "/" .. item.character .. "/" .. signature(item.spells)
        local first = seen[id]
        if first then
            first.others[#first.others + 1] = item.folder
        else
            item.others = {}
            seen[id] = item
            out[#out + 1] = item
        end
    end
    return out
end

local pickerWindow = setupUI([[
UIWindow
  size: 520 460
  background-color: #000000D0
  focusable: true
  draggable: true
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    id: pHeader
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    text-align: center
    font: verdana-11px-rounded
    text: ~~ COPIAR BUFFS DE ~~
    color: #FFFFFF

  Button
    id: pCloseX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 6
    margin-right: 6
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded

  Label
    id: pFilterLabel
    anchors.top: pHeader.bottom
    anchors.left: parent.left
    margin-top: 12
    margin-left: 12
    font: verdana-11px-rounded
    color: #9A9A9A
    text: Filtrar:
  TextEdit
    id: pFilter
    anchors.top: pHeader.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    margin-left: 62
    margin-right: 14
    height: 20

  Label
    id: pInfo
    anchors.top: pFilter.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    margin-left: 12
    margin-right: 12
    height: 16
    font: verdana-11px-rounded
    color: #9A9A9A

  ScrollablePanel
    id: pList
    anchors.top: pInfo.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: pSeparator.top
    margin-top: 6
    margin-left: 12
    margin-right: 32
    margin-bottom: 8
    vertical-scrollbar: pBar
    Panel
      id: pRows
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        spacing: 2
        fit-children: true

  VerticalScrollBar
    id: pBar
    anchors.top: pList.top
    anchors.bottom: pList.bottom
    anchors.right: parent.right
    margin-right: 14
    step: 22
    pixels-scroll: true

  HorizontalSeparator
    id: pSeparator
    anchors.right: parent.right
    anchors.left: parent.left
    anchors.bottom: pStatus.top
    margin-bottom: 6
    margin-left: 8
    margin-right: 8

  Label
    id: pStatus
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: pCopy.top
    margin-bottom: 6
    margin-left: 12
    margin-right: 12
    height: 16
    font: verdana-11px-rounded
    color: #FF6B6B

  Button
    id: pCopy
    text: Copiar (substitui)
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-left: 12
    margin-bottom: 10
    width: 190
    height: 22
    font: verdana-11px-rounded
    color: #FFCA70

  Button
    id: pCancel
    text: Cancelar
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-right: 14
    margin-bottom: 10
    width: 100
    height: 22
    font: verdana-11px-rounded
]], g_ui.getRootWidget())
pickerWindow:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(pickerWindow, false) end
if BotPanelSkin then BotPanelSkin.register(pickerWindow, 82) end
pickerWindow:breakAnchors()
pickerWindow:setPosition({ x = 260, y = 120 })

local function pchild(id) return pickerWindow:recursiveGetChildById(id) end
local P = {}
for _, id in ipairs({ "pFilter", "pInfo", "pRows", "pStatus", "pCopy", "pCancel", "pCloseX" }) do P[id] = pchild(id) end

local PROW = [[
UIWidget
  height: 22
  background-color: #FFFFFF12
  focusable: true
  Label
    id: text
    phantom: true
    anchors.fill: parent
    margin-left: 8
    margin-right: 8
    font: verdana-11px-rounded
    text-align: left
    color: #FFFFFF
]]

local pickerItems, pickerRows, pickerSelected = {}, {}, nil

local function pickerLabel(item)
    return item.character .. (item.world ~= worldName and ("  (" .. item.world .. ")") or "")
end

local function renderPicker()
    for _, widget in ipairs(P.pRows:getChildren()) do widget:destroy() end
    pickerRows = {}
    local filter = trim(P.pFilter:getText()):lower()
    local shown = 0
    for _, item in ipairs(pickerItems) do
        local label = pickerLabel(item)
        if filter == "" or label:lower():find(filter, 1, true) then
            shown = shown + 1
            local widget = setupUI(PROW, P.pRows)
            widget:recursiveGetChildById("text"):setText(label)
            -- ao passar o mouse: quais buffs o personagem tem
            local lines = {}
            local ordered = {}
            for _, entry in pairs(item.spells) do
                if type(entry) == "table" and entry.spellName then ordered[#ordered + 1] = entry end
            end
            table.sort(ordered, function(a, b) return (a.index or 0) < (b.index or 0) end)
            for _, entry in ipairs(ordered) do
                local use = (entry.key == nil or entry.key == "AUTO") and "auto" or ("tecla " .. tostring(entry.key))
                lines[#lines + 1] = firstLetterUpper(tostring(entry.spellName)) .. "  (recarga " .. tostring(entry.cooldownTotal) .. "s, dura "
                    .. tostring(entry.activeTotal) .. "s, " .. use .. ")"
            end
            widget:setTooltip(table.concat(lines, string.char(10)))
            pickerRows[#pickerRows + 1] = { widget = widget, item = item }
            widget:setBackgroundColor(item == pickerSelected and "#FFFFFF38" or "#FFFFFF12")
            widget.onClick = function()
                pickerSelected = item
                for _, row in ipairs(pickerRows) do row.widget:setBackgroundColor(row.item == pickerSelected and "#FFFFFF38" or "#FFFFFF12") end
                P.pStatus:setText("")
            end
        end
    end
    P.pInfo:setText(shown .. " de " .. #pickerItems .. " personagens (passe o mouse para ver os buffs)")
end

P.pFilter.onTextChange = function() renderPicker() end

local function openPicker()
    local ok, found = pcall(scanBots)
    if not ok then return note("Nao foi possivel varrer as pastas: " .. tostring(found)) end
    pickerItems = dedupe(found)
    pickerSelected = nil
    P.pFilter:setText("")
    P.pStatus:setText("")
    local okRoot, rw, rh = pcall(function() local r = g_ui.getRootWidget() return r:getWidth(), r:getHeight() end)
    if okRoot and type(rw) == "number" and type(rh) == "number" then
        pickerWindow:setPosition({ x = math.max(0, math.floor((rw - 520) / 2)), y = math.max(0, math.floor((rh - 460) / 2)) })
    end
    renderPicker()
    if #pickerItems == 0 then
        P.pStatus:setText("0 encontrados. Pastas " .. scanStats.folders .. ", storage " .. scanStats.storages .. ", profile "
            .. scanStats.profiles .. ", lidos " .. scanStats.parsed .. ", com buffs " .. scanStats.especiais .. ".")
    end
    pickerWindow:show()
    pickerWindow:raise()
    pickerWindow:focus()
end

local function closePicker() pickerWindow:hide() end
P.pCancel.onClick = closePicker
P.pCloseX.onClick = closePicker
F.pickButton.onClick = function() local okOpen, err = pcall(openPicker) if not okOpen then note("Erro ao abrir a busca: " .. tostring(err)) end end
F.pickButton:setTooltip("Procura buffs nas outras pastas de bot (qualquer nome) e deixa escolher de quem copiar. So le os arquivos.")

local importArmed = 0
P.pCopy.onClick = function()
    local item = pickerSelected
    if not item then return P.pStatus:setText("Clique em um personagem da lista primeiro.") end
    if now - importArmed > 4000 then
        importArmed = now
        P.pCopy:setText("Certeza? substitui tudo")
        schedule(4100, function() pcall(function() P.pCopy:setText("Copiar (substitui)") end) end)
        return
    end
    importArmed = 0
    P.pCopy:setText("Copiar (substitui)")
    local c = config()
    if not c then return P.pStatus:setText("Configuracao de buffs indisponivel.") end
    -- guarda os buffs atuais antes de substituir
    storage.buffsAntesDaCopia = { character = characterName, world = worldName, spells = c.spells }
    local copy = json.decode(json.encode(item.spells))          -- copia independente (nao compartilha a tabela)
    for _, entry in pairs(copy) do
        entry.cooldownTime, entry.activeTime = nil, nil
        entry.mlCheck, entry.mlMax = nil, nil            -- o ML sem buff e de cada personagem: refazer aqui
        entry.type = entry.type or buffType()
    end
    c.spells = copy
    reindex()
    refreshGame()
    clearForm()
    build()
    closePicker()
    note("Buffs copiados de " .. item.character .. " (" .. item.folder .. "). Os anteriores ficaram guardados no storage (buffsAntesDaCopia).", GREEN)
end
P.pCopy:setTooltip("Copia os buffs escolhidos e SUBSTITUI os atuais (clique duas vezes). Os atuais ficam guardados no storage (buffsAntesDaCopia)")

-- ---------------------------------------------------------------- janela
local function updateHint()
    local on = spellsCaster.macro and spellsCaster.macro.isOn and spellsCaster.macro:isOn()
    hint:setText((on and "BUFFS ligado." or "BUFFS DESLIGADO (ligue no botao da aba).") .. NL
        .. "ON/OFF liga | Tela mostra o contador | X remove")
    hint:setColor(on and GREEN or RED)
end

local function close()
    setCapturing(false)
    rememberHeight()
    window:hide()
    pickerWindow:hide()
end
child("closeButton").onClick = close
child("closeX").onClick = close

local function open()
    build()
    clearForm()
    note("")
    updateHint()
    window:show()
    window:raise()
    window:focus()
end

-- botao direito em BUFFS abre este painel (clique normal continua ligando/desligando, como antes)
local previousRelease = spellsCaster.macro.onMouseRelease
spellsCaster.macro.onMouseRelease = function(widget, mousePos, mouseButton)
    if mouseButton == 2 then
        local ok, err = pcall(open)
        if not ok then warn("[Buffs] erro ao abrir o painel: " .. tostring(err)) end
        return true
    end
    if previousRelease then return previousRelease(widget, mousePos, mouseButton) end
end

-- ---------------------------------------------------------------- garantir pelo ML
-- Entrada com "Garantir pelo ML": alem do uso normal (recarga pronta), tambem usa o buff quando o ML do personagem
-- cai ate o limite (algum jutsu removeu o buff) mesmo com a recarga ainda correndo. Passa pelo mesmo caminho do uso normal
-- (spellsCaster.doCasting: PZ, stopCombo, espaco de 100 ms, prioridade da lista, tecla), com protecoes extras:
--   * tentativa espacada (3 s) e recuo dobrando a cada tentativa em que o ML nao subiu (ate 60 s)
--   * nao tenta com outro jutsu recem lancado, com o jutsu em recarga/exhaust, com pouca vida ou sem o ML legivel
--   * ML acima do limite (inclusive transformacao que da muito ML) conta como buff presente: nao faz nada
local ML_SKILL = 3                   -- o mesmo "ML" que o Buffs Alt usa
local ML_GAP, ML_MAX_GAP, ML_WAIT, ML_QUIET = 3000, 60000, 1800, 900
local mlState = setmetatable({}, { __mode = "k" })     -- por entrada
local lastOwnSpellAt = 0

local function currentML()
    local ok, value = pcall(function() return player:getSkillLevel(ML_SKILL) end)
    return ok and type(value) == "number" and value or nil
end

local function mlGate(entry)
    local limit = tonumber(entry.mlMax)
    if not (entry.mlCheck and entry.enabled and limit) then return false end
    local ml = currentML()
    if not ml then return false end
    local state = mlState[entry]
    if not state then state = { fails = 0, nextTry = 0 } mlState[entry] = state end
    if state.attemptAt then
        if ml > limit then state.attemptAt, state.fails, state.nextTry = nil, 0, 0 return false end   -- o buff voltou
        if now - state.attemptAt < ML_WAIT then return false end                                     -- esperando o ML subir
        state.attemptAt = nil
        state.fails = math.min(state.fails + 1, 10)                                                   -- usou e o ML nao subiu
    end
    if ml > limit then state.fails = 0 return false end                                             -- buff presente
    if now < state.nextTry then return false end
    if hppercent() < 50 then return false end
    if now - lastOwnSpellAt < ML_QUIET then return false end                                        -- outro jutsu acabou de sair
    local spell = entry.spellName
    if type(getSpellCoolDown) == "function" and getSpellCoolDown(spell) then return false end
    if type(canCast) == "function" and canCast(spell, true) == false then return false end
    state.attemptAt = now
    state.nextTry = now + math.min(ML_MAX_GAP, ML_GAP * (2 ^ state.fails))
    return true
end

local baseCanCast = spellsCaster.canCast
spellsCaster.canCast = function(entry)
    local ready = baseCanCast(entry)
    if ready ~= false or not entry.mlCheck then return ready end      -- pronto, desligado ou sem ML: como sempre
    if entry.key and entry.key ~= "AUTO" and not baseCanCast({ enabled = true, key = entry.key }) then return false end
    return mlGate(entry)
end

-- um uso por ML nao passa pelo contador do C_Loader (a recarga ja estava correndo e ele ignora a fala): recomeca aqui a recarga
-- e a duracao, como num uso normal. Sem isso a recarga antiga zerava e o buff era usado de novo com ele ainda ativo.
onTalk(function(name, level, mode, text)
    if mode ~= 44 or name ~= characterName then return end
    lastOwnSpellAt = now
    local c = config()
    local entry = c and c.spells[tostring(text or ""):lower():trim()]
    if entry and entry.mlCheck and entry.cooldownTime and entry.cooldownTime >= nowSeconds() then
        local second = nowSeconds()
        entry.cooldownTime = second + (entry.cooldownTotal or 0)
        if (entry.activeTotal or 0) > 0 then entry.activeTime = second + entry.activeTotal end
    end
end)

-- situacao (pronto / ativo / recarga) em tempo real
macro(400, function()
    if not window:isVisible() then return end
    for _, row in ipairs(rows) do paintState(row) end
    updateHint()
    rememberHeight()
end)

-- Migracao do antigo Buffs Alt (uma vez por personagem): "kekkei genkai" com ML ate 25 e o 2o jutsu do Buffs Alt
-- (storage.buffzConfig) com ML ate 60. So roda na pasta que tem o arquivo ml_padrao.txt (nao faz parte do pacote de
-- atualizacao: quem quiser cria o arquivo) e so em entradas que ainda nao tiveram a caixa mexida.
pcall(function()
    local marked = g_resources.fileExists("/bot/" .. ownFolder() .. "/ml_padrao.txt")
    local c = config()
    if not (marked and c and not c.mlMigrated) then return end
    c.mlMigrated = true
    local second = trim((tostring(storage.buffzConfig or ""):split(",")[2]) or ""):lower()
    for _, entry in pairs(c.spells or {}) do
        if (entry.type == nil or entry.type == "Buffs") and entry.mlCheck == nil then
            local name = trim(entry.spellName):lower()
            if name == "kekkei genkai" then
                entry.mlCheck, entry.mlMax = true, 25
            elseif second ~= "" and name == second then
                entry.mlCheck, entry.mlMax = true, 60
            end
        end
    end
end)

clearForm()
