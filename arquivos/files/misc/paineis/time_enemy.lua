-- Painel de Time Spell Enemy (novo visual). Abre com o botao direito em TIME SPELL ENEMY, como antes.
-- Usa os MESMOS dados do painel antigo (enemy_data.spells: spellName, onScreen, cooldownActive, cooldownTotal, enabled;
-- arquivo time_enemy_<mundo>.json) e o mesmo macro de contadores do "Time Spell Enemys.lua". O painel antigo continua
-- la, so fica escondido. Tempos em SEGUNDOS (como ja eram neste modulo).
-- Esquerda: lista de jutsus dos inimigos (arraste para ordenar). Direita: formulario (adicionar/editar).
if not (timeEnemy and timeEnemy.buttons and timeEnemy.interface and timeEnemy.save and enemy_data and storage) then return end

local accent = corText or "#F072DC"
local RED, GRAY, TEXT, WHITE, GREEN, CYAN, PINK = "#FF6B6B", "#9A9A9A", "#E6E6E6", "#FFFFFF", "#7EE08A", "#00FFFF", "#FF7FB0"

local window = setupUI([[
UIWindow
  size: 740 460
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
    text: ~~ TIME SPELL ENEMY ~~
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

  Label
    id: hint
    anchors.top: header.bottom
    anchors.left: parent.left
    width: 330
    height: 44
    margin-top: 8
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
      text: NOVO JUTSU

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 24
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Jutsu do inimigo (mensagem laranja)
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
      text: Nome na tela
    TextEdit
      id: onScreen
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
      id: total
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
      id: help
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 164
      height: 96
      font: verdana-11px-rounded
      color: #9A9A9A
      text-wrap: true
      text-align: left

    Label
      id: status
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 266
      height: 16
      font: verdana-11px-rounded
      color: #FF6B6B

    Button
      id: save
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 290
      width: 130
      height: 22
      font: verdana-11px-rounded
      text: Adicionar jutsu
      color: #7EE08A
    Button
      id: cancel
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 290
      margin-left: 138
      width: 100
      height: 22
      font: verdana-11px-rounded
      text: Novo jutsu
    Button
      id: sendAll
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 324
      width: 238
      height: 22
      font: verdana-11px-rounded
      text: Sincronizar jutsus com os outros bots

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
    minimum: 440
    maximum: 760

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
timeEnemy.interface:hide()

-- tamanho: arraste a borda de baixo (minimo 440 para os botoes continuarem visiveis); altura lembrada entre sessoes
local MIN_HEIGHT, MAX_HEIGHT = 440, 760
storage.timeEnemyPanel = storage.timeEnemyPanel or {}
local panelConfig = storage.timeEnemyPanel
window:breakAnchors()
do
    local ok, rootWidth, rootHeight = pcall(function()
        local root = g_ui.getRootWidget()
        return root:getWidth(), root:getHeight()
    end)
    local height = math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, tonumber(panelConfig.height) or 460))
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
for _, id in ipairs({ "formTitle", "spell", "onScreen", "total", "active", "help", "status", "save", "cancel", "sendAll" }) do F[id] = child(id) end
F.help:setText("Jutsu: o texto que sobe quando o inimigo usa." .. NL
    .. "Nome na tela: como aparece no contador." .. NL
    .. "Recarga: ate o inimigo poder usar de novo." .. NL
    .. "Dura: quanto tempo o efeito dura (mostra AC)." .. NL
    .. "Vale para o alvo e para inimigos sem emblema de amigo.")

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
    margin-right: 66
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
    id: en
    text: ON
    anchors.top: parent.top
    anchors.right: rm.left
    margin-top: 5
    margin-right: 3
    size: 32 18
    font: verdana-11px-rounded
]]

-- ---------------------------------------------------------------- dados
local function list() return (enemy_data and enemy_data.spells) or {} end
local function save() timeEnemy.save() end
local function trim(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function nowSeconds() local ok, t = pcall(function() return os.time() end) return ok and t or 0 end

local selected = nil
local rows = {}
local build

-- quantos inimigos estao com esse jutsu em contagem agora (da lista que o macro do modulo mantem)
local function tracked(entry)
    local active, cooling = 0, 0
    local t = nowSeconds()
    for _, item in ipairs(storage._enemy or {}) do
        if item.onScreen == entry.onScreen and (item.totalCooldown or 0) > t then
            if (item.activeCooldown or 0) >= t then active = active + 1 else cooling = cooling + 1 end
        end
    end
    return active, cooling
end

local function paintRow(row)
    local entry = row.entry
    row.name:setText(tostring(entry.onScreen))
    row.info:setText("usa: " .. tostring(entry.spellName) .. "  |  recarga " .. tostring(entry.cooldownTotal) .. "s  |  dura "
        .. tostring(entry.cooldownActive) .. "s")
    row.en:setText(entry.enabled and "ON" or "OFF")
    row.en:setColor(entry.enabled and GREEN or GRAY)
    row.widget:setBackgroundColor(entry == selected and "#FFFFFF38" or "#FFFFFF12")
end

local function paintState(row)
    local entry = row.entry
    if not entry.enabled then
        row.state:setText("DESLIGADO")
        row.state:setColor(GRAY)
        return
    end
    local active, cooling = tracked(entry)
    if active > 0 then
        row.state:setText(active .. " inimigo(s) com efeito ativo")
        row.state:setColor(CYAN)
    elseif cooling > 0 then
        row.state:setText(cooling .. " inimigo(s) em recarga")
        row.state:setColor(PINK)
    else
        row.state:setText("nenhum inimigo em contagem")
        row.state:setColor(GRAY)
    end
end

local function renumber()
    local position = 0
    for _, widget in ipairs(rowsPanel:getChildren()) do
        position = position + 1
        if widget.row then widget.row.num:setText(tostring(position)) end
    end
end

-- ---------------------------------------------------------------- formulario
local function note(text, color)
    F.status:setText(text or "")
    F.status:setColor(color or RED)
end

local function clearForm()
    selected = nil
    F.formTitle:setText("NOVO JUTSU")
    F.save:setText("Adicionar jutsu")
    F.cancel:setVisible(false)
    F.spell:setText("")
    F.onScreen:setText("")
    F.total:setText("")
    F.active:setText("")
end

local function loadForm(entry)
    F.formTitle:setText("EDITANDO JUTSU")
    F.save:setText("Salvar alteracoes")
    F.cancel:setVisible(true)
    F.spell:setText(tostring(entry.spellName or ""))
    F.onScreen:setText(tostring(entry.onScreen or ""))
    F.total:setText(tostring(entry.cooldownTotal or ""))
    F.active:setText(tostring(entry.cooldownActive or ""))
end

local function choose(entry)
    selected = entry
    for _, row in ipairs(rows) do paintRow(row) end
    loadForm(entry)
    note("")
end

local function readForm()
    local spell = trim(F.spell:getText()):lower()
    if spell == "" then return nil, "Digite o jutsu do inimigo." end
    local onScreen = trim(F.onScreen:getText())
    if onScreen == "" then return nil, "Digite o nome que aparece na tela." end
    local total = tonumber(trim(F.total:getText()))
    if not total or total <= 0 or total > 3600 then return nil, "Recarga deve ser de 1 a 3600 segundos." end
    local active = tonumber(trim(F.active:getText()))
    if not active or active <= 0 or active > 3600 then return nil, "Dura deve ser de 1 a 3600 segundos." end
    return { spell = spell, onScreen = onScreen, total = math.floor(total), active = math.floor(active) }
end

F.save.onClick = function()
    local data, problem = readForm()
    if not data then return note(problem) end
    local spells = list()
    for _, entry in ipairs(spells) do
        if entry ~= selected and entry.spellName == data.spell and entry.onScreen == data.onScreen then
            return note("Esse jutsu com esse nome na tela ja existe.")
        end
    end
    if selected then
        selected.spellName, selected.onScreen = data.spell, data.onScreen
        selected.cooldownTotal, selected.cooldownActive = data.total, data.active
        save()
        for _, row in ipairs(rows) do paintRow(row) end
        return note("Alteracoes salvas.", GREEN)
    end
    spells[#spells + 1] = { enabled = true, spellName = data.spell, onScreen = data.onScreen,
        cooldownActive = data.active, cooldownTotal = data.total }
    save()
    build()
    clearForm()
    note("Jutsu adicionado.", GREEN)
end

F.sendAll:setTooltip("Traz para este personagem os jutsus que os outros bots ja tem e envia os jutsus novos ou alterados desta lista para os outros bots (que ja tem esta atualizacao). So adiciona o que ainda nao existe; nada e trocado nem removido.")
F.sendAll.onClick = function()
    local ok, message = TimeEnemySync.syncWithOthers()
    note(message, ok and GREEN or RED)
end

F.cancel.onClick = function()
    clearForm()
    for _, row in ipairs(rows) do paintRow(row) end
    note("")
end

F.spell:setTooltip("Mensagem laranja que sobe quando o inimigo usa o jutsu.")
F.onScreen:setTooltip("O que vai aparecer no contador da tela.")
F.total:setTooltip("Tempo ate o inimigo poder usar de novo, em segundos.")
F.active:setTooltip("Quanto tempo o efeito dura depois de usado, em segundos.")

-- ---------------------------------------------------------------- lista
local function makeRow(entry)
    local widget = setupUI(ROW, rowsPanel)
    local row = { widget = widget, entry = entry }
    for _, id in ipairs({ "num", "name", "info", "state", "rm", "en" }) do row[id] = widget:recursiveGetChildById(id) end
    widget.row = row
    rows[#rows + 1] = row

    widget.onClick = function() choose(entry) end
    row.en.onClick = function()
        entry.enabled = not entry.enabled
        save()
        paintRow(row)
        paintState(row)
    end
    row.en:setTooltip("Ligar/desligar este jutsu")
    row.rm:setTooltip("Remover (clique duas vezes)")
    local armed = 0
    row.rm.onClick = function()
        if now - armed > 3000 then
            armed = now
            row.rm:setText("?")
            schedule(3100, function() if row.rm then pcall(function() row.rm:setText("X") end) end end)
            return
        end
        local spells = list()
        for position, value in ipairs(spells) do
            if value == entry then table.remove(spells, position) break end
        end
        if selected == entry then clearForm() end
        save()
        build()
    end

    -- arrastar para reordenar (a lista e salva na ordem das linhas)
    widget.onDragEnter = function(self, mousePos)
        self:setOpacity(0.6)
        return true
    end
    widget.onDragMove = function(self, mousePos, moved)
        for _, other in ipairs(rowsPanel:getChildren()) do
            if other ~= self and mousePos.y >= other:getY() and mousePos.y < other:getY() + other:getHeight() then
                rowsPanel:moveChildToIndex(self, rowsPanel:getChildIndex(other))
                break
            end
        end
        return true
    end
    widget.onDragLeave = function(self)
        self:setOpacity(1)
        local spells, ordered = list(), {}
        for _, other in ipairs(rowsPanel:getChildren()) do
            if other.row then ordered[#ordered + 1] = other.row.entry end
        end
        if #ordered == #spells then
            for position = 1, #spells do spells[position] = nil end
            for position, value in ipairs(ordered) do spells[position] = value end
            save()
        end
        renumber()
        return true
    end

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
        local empty = setupUI("Label" .. NL .. "  height: 30" .. NL .. "  font: verdana-11px-rounded" .. NL .. "  text-align: left" .. NL .. "  color: #9A9A9A" .. NL, rowsPanel)
        empty:setText("Nenhum jutsu ainda. Use o formulario ao lado.")
    end
end

-- ---------------------------------------------------------------- janela
local function updateHint()
    local on = enemy_data.enabled == true
    local count = 0
    local t = nowSeconds()
    for _, item in ipairs(storage._enemy or {}) do if (item.totalCooldown or 0) > t then count = count + 1 end end
    hint:setText((on and "TIME SPELL ENEMY ligado." or "TIME SPELL ENEMY DESLIGADO (ligue em CONFIGS > Jutsus).") .. NL
        .. count .. " contador(es) de inimigos agora" .. NL .. "ON/OFF liga | X remove | arraste ordena")
    hint:setColor(on and GREEN or RED)
end

local function close()
    rememberHeight()
    window:hide()
    save()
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

-- botao direito em TIME SPELL ENEMY abre este painel (clique normal continua como antes)
local previousRelease = timeEnemy.buttons.onMouseRelease
-- a lista muda sozinha (sincronizacao com fugas/time spell, jutsus recebidos de outros bots): refaz as linhas se estiver aberta
timeEnemy.afterSync = function()
    if window:isVisible() then build() end
end

timeEnemy.buttons.onMouseRelease = function(widget, mousePos, mouseButton)
    if mouseButton == 2 then
        local ok, err = pcall(open)
        if not ok then warn("[Time Spell Enemy] erro ao abrir o painel: " .. tostring(err)) end
        return true
    end
    window:hide()
    if previousRelease then return previousRelease(widget, mousePos, mouseButton) end
end
if ConfigsParts then ConfigsParts.launcher("jutsus", 16, "TIME SPELL ENEMY (LISTA)", open, "Abre a lista de jutsus do TIME SPELL ENEMY (tambem com o botao direito na chave TIME SPELL ENEMY).") end

-- situacao em tempo real
macro(500, function()
    if not window:isVisible() then return end
    for _, row in ipairs(rows) do paintState(row) end
    updateHint()
    rememberHeight()
end)

clearForm()
