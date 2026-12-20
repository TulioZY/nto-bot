-- Painel de Time Spell (novo visual). Abre com o botao direito em TIME SPELL, como antes.
-- Usa os MESMOS dados do painel antigo (TimeSpellConfig.spells, arquivo TimeSpell.json do bot): formato e o macro de
-- contadores do TiimeSpell.lua nao mudam. O painel antigo continua no TiimeSpell.lua, so fica escondido.
-- Esquerda: lista de jutsus com contador (arraste para ordenar). Direita: formulario (adicionar/editar).
-- Tempos em SEGUNDOS (o arquivo guarda em milissegundos). Posicao do contador na tela: segure Ctrl e arraste o texto.
if not (TimeSpellConfig and timeSpellConfigSave and timeSpellPanelName and TimeSpellWidgets) then return end

local accent = corText or "#F072DC"
local RED, GRAY, TEXT, WHITE, GREEN, CYAN, PINK = "#FF6B6B", "#9A9A9A", "#E6E6E6", "#FFFFFF", "#7EE08A", "#00FFFF", "#FF7FB0"

local window = setupUI([[
UIWindow
  size: 740 500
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
    text: ~~ TIME SPELL ~~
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
      text: NOVO CONTADOR

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 24
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Jutsu (como aparece ao usar)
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
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 158
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Posicao X (opcional)
    TextEdit
      id: posX
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 174
      width: 110

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 158
      margin-left: 122
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Posicao Y (opcional)
    TextEdit
      id: posY
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 174
      margin-left: 122
      width: 110

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 204
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Tecla manual (opcional)
    TextEdit
      id: keyText
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 220
      width: 96
      editable: false
    Button
      id: capture
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 220
      margin-left: 104
      width: 84
      height: 20
      font: verdana-11px-rounded
      text: Capturar
      color: #FFCA70
    Button
      id: keyClear
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 220
      margin-left: 194
      width: 56
      height: 20
      font: verdana-11px-rounded
      text: Limpar
      color: #FF8A8A
    BotSwitch
      id: onlyTarget
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 246
      width: 150
      height: 20
      text: So com alvo
      font: verdana-11px-rounded
      image-source:
      background-color: #FFFFFF14
      $on:
        color: #F072DC
      $!on:
        color: #FFFFFF

    Label
      id: help
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 274
      height: 66
      font: verdana-11px-rounded
      color: #9A9A9A
      text-wrap: true
      text-align: left

    Label
      id: status
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 342
      height: 16
      font: verdana-11px-rounded
      color: #FF6B6B

    Button
      id: save
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 366
      width: 130
      height: 22
      font: verdana-11px-rounded
      text: Adicionar contador
      color: #7EE08A
    Button
      id: cancel
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 366
      margin-left: 138
      width: 100
      height: 22
      font: verdana-11px-rounded
      text: Novo contador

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
    minimum: 480
    maximum: 800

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

-- tamanho: arraste a borda de baixo (minimo 480 para os botoes continuarem visiveis); altura lembrada entre sessoes
local MIN_HEIGHT, MAX_HEIGHT = 480, 800
storage.timeSpellPanel = storage.timeSpellPanel or {}
local panelConfig = storage.timeSpellPanel
window:breakAnchors()
do
    local ok, rootWidth, rootHeight = pcall(function()
        local root = g_ui.getRootWidget()
        return root:getWidth(), root:getHeight()
    end)
    local height = math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, tonumber(panelConfig.height) or 500))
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
for _, id in ipairs({ "formTitle", "spell", "onScreen", "total", "active", "posX", "posY", "help", "status", "save", "cancel", "keyText", "capture", "keyClear", "onlyTarget" }) do
    F[id] = child(id)
end
F.help:setText("Recarga: tempo ate usar de novo, em segundos (ex.: 30)." .. NL
    .. "Dura: quanto tempo o efeito dura (0 = sem efeito)." .. NL
    .. "Jutsu: o texto que aparece no chat ao usar." .. NL
    .. "Posicao X/Y: vazio = canto da tela." .. NL
    .. "Tecla manual: opcional. Vale tambem no painel Manual Keys (la voce liga/desliga)." .. NL
    .. "Mover o contador no jogo: segure Ctrl e arraste.")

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
local function spells() return TimeSpellConfig.spells end

-- contadores ordenados por index
local function list()
    local out = {}
    for _, entry in pairs(spells()) do out[#out + 1] = entry end
    table.sort(out, function(a, b)
        if (a.index or 0) ~= (b.index or 0) then return (a.index or 0) < (b.index or 0) end
        return tostring(a.spell) < tostring(b.spell)
    end)
    return out
end

local function reindex()
    for position, entry in ipairs(list()) do entry.index = position end
end

local function trim(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function seconds(ms)
    local value = (tonumber(ms) or 0) / 1000
    if value == math.floor(value) then return tostring(math.floor(value)) end
    return string.format("%.1f", value)
end

local selected = nil
local rows = {}
local build

-- ---------------------------------------------------------------- tecla manual (opcional, ligada ao painel Manual Keys pelo nome do jutsu)
local function keyList() return (storageProfiles and storageProfiles.keySpells) or {} end
local function keySave() pcall(Jutsus.save) end
local function keyFor(spell)
    spell = trim(spell):lower()
    if spell == "" then return nil end
    for _, entry in ipairs(keyList()) do
        if trim(entry.spellCast):lower() == spell then return entry end
    end
    return nil
end

local function stateOf(entry)
    if not entry.enabled then return "DESLIGADO", GRAY end
    if entry.activeCd and entry.activeCd >= now and (entry.totalCd or 0) >= now then
        return "ATIVO " .. math.ceil((entry.activeCd - now) / 1000) .. "s", CYAN
    end
    if entry.totalCd and entry.totalCd >= now then return "RECARGA " .. math.ceil((entry.totalCd - now) / 1000) .. "s", PINK end
    return "PRONTO", GREEN
end

local function paintRow(row)
    local entry = row.entry
    row.name:setText(tostring(entry.onScreen ~= nil and entry.onScreen ~= "" and entry.onScreen or entry.spell))
    local mk = keyFor(entry.spell)
    row.info:setText("recarga " .. seconds(entry.totalTime) .. "s  |  dura " .. seconds(entry.activeTime) .. "s"
        .. (mk and ("  |  tecla " .. tostring(mk.keyPress) .. (mk.enabled and "" or " (off)")) or ""))
    row.en:setText(entry.enabled and "ON" or "OFF")
    row.en:setColor(entry.enabled and GREEN or GRAY)
    row.widget:setBackgroundColor(entry == selected and "#FFFFFF38" or "#FFFFFF12")
    row.widget:setTooltip("Jutsu: " .. tostring(entry.spell) .. NL .. "Posicao na tela: " .. tostring(entry.x) .. ", " .. tostring(entry.y))
end

local function paintState(row)
    local text, color = stateOf(row.entry)
    row.state:setText(text)
    row.state:setColor(color)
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

local capturing = false
local capturedKey = ""

local function setCapturing(on)
    capturing = on
    F.capture:setText(on and "Aperte..." or "Capturar")
    F.capture:setColor(on and accent or "#FFCA70")
end

local function setKey(text)
    capturedKey = text or ""
    F.keyText:setText(capturedKey)
end

local function clearForm()
    selected = nil
    setCapturing(false)
    setKey("")
    F.onlyTarget.flag = false
    F.onlyTarget:setOn(false)
    F.formTitle:setText("NOVO CONTADOR")
    F.save:setText("Adicionar contador")
    F.cancel:setVisible(false)
    F.spell:setText("")
    F.onScreen:setText("")
    F.total:setText("")
    F.active:setText("")
    F.posX:setText("")
    F.posY:setText("")
end

local function loadForm(entry)
    setCapturing(false)
    local mk = keyFor(entry.spell)
    setKey(mk and tostring(mk.keyPress or "") or "")
    F.onlyTarget.flag = mk ~= nil and mk.onlyWithTarget == true
    F.onlyTarget:setOn(F.onlyTarget.flag)
    F.formTitle:setText("EDITANDO CONTADOR")
    F.save:setText("Salvar alteracoes")
    F.cancel:setVisible(true)
    F.spell:setText(tostring(entry.spell or ""))
    F.onScreen:setText(tostring(entry.onScreen or ""))
    F.total:setText(seconds(entry.totalTime))
    F.active:setText(seconds(entry.activeTime))
    F.posX:setText(tostring(entry.x or ""))
    F.posY:setText(tostring(entry.y or ""))
end

local function choose(entry)
    selected = entry
    for _, row in ipairs(rows) do paintRow(row) end
    loadForm(entry)
    note("")
end

local function readForm()
    local spell = trim(F.spell:getText()):lower()
    if spell == "" then return nil, "Digite o jutsu." end
    local onScreen = trim(F.onScreen:getText())
    if onScreen == "" then return nil, "Digite o nome que aparece na tela." end
    local total = tonumber((trim(F.total:getText()):gsub(",", ".")))
    if not total or total <= 0 then return nil, "Informe a recarga em segundos (maior que 0)." end
    local active = tonumber((trim(F.active:getText()):gsub(",", "."))) or 0
    if active < 0 then return nil, "Dura invalido." end
    local x = tonumber(trim(F.posX:getText())) or 0
    local y = tonumber(trim(F.posY:getText())) or 39
    return { spell = spell, onScreen = onScreen, total = math.floor(total * 1000 + 0.5), active = math.floor(active * 1000 + 0.5),
        x = math.floor(x), y = math.floor(y) }
end

-- o macro do TiimeSpell recria o contador sozinho (na posicao salva) quando o widget some
local function dropWidget(key)
    local widget = TimeSpellWidgets[key]
    if widget then
        pcall(function() widget:destroy() end)
        TimeSpellWidgets[key] = nil
    end
end

-- cria/atualiza/remove a tecla manual ligada a este jutsu (so mexe no Manual Keys se algo mudou)
local function applyManualKey(oldSpell, spell)
    local mk = keyFor(oldSpell)
    local flag = F.onlyTarget.flag == true and true or nil
    if capturedKey == "" then
        if not mk then return end
        for position, entry in ipairs(keyList()) do
            if entry == mk then table.remove(keyList(), position) break end
        end
        for position, entry in ipairs(keyList()) do entry.index = position end
    elseif mk then
        mk.keyPress, mk.spellCast, mk.onlyWithTarget = capturedKey, spell, flag
    else
        local keys = keyList()
        keys[#keys + 1] = { index = #keys + 1, spellCast = spell, keyPress = capturedKey, enabled = true, onlyWithTarget = flag }
    end
    keySave()
end

F.save.onClick = function()
    local data, problem = readForm()
    if not data then return note(problem) end
    if capturedKey ~= "" then
        local linked = keyFor(selected and selected.spell or data.spell)
        for _, entry in ipairs(keyList()) do
            if entry ~= linked and entry.keyPress == capturedKey then
                local other = trim(entry.spellCast)
                return note("A tecla " .. capturedKey .. " ja esta em uso" .. (other ~= "" and (" por " .. other) or "") .. " (Manual Keys).")
            end
        end
    end
    local all = spells()
    if selected then
        local oldKey = selected.spell
        if data.spell ~= oldKey then
            if all[data.spell] ~= nil then return note("Ja existe um contador para esse jutsu.") end
            all[oldKey] = nil
            all[data.spell] = selected
            dropWidget(oldKey)
        end
        selected.spell, selected.onScreen = data.spell, data.onScreen
        selected.activeTime, selected.totalTime = data.active, data.total
        if data.x ~= selected.x or data.y ~= selected.y then
            selected.x, selected.y = data.x, data.y
            local widget = TimeSpellWidgets[selected.spell]
            if widget then pcall(function() widget:setPosition({ x = data.x, y = data.y }) end) end
        end
        timeSpellConfigSave()
        applyManualKey(oldKey, data.spell)
        for _, row in ipairs(rows) do paintRow(row) end
        return note("Alteracoes salvas.", GREEN)
    end
    if all[data.spell] ~= nil then return note("Ja existe um contador para esse jutsu. Selecione-o para editar.") end
    all[data.spell] = {
        index = #list() + 1, spell = data.spell, onScreen = data.onScreen, activeTime = data.active, activeCd = 0,
        totalTime = data.total, totalCd = 0, x = data.x, y = data.y, enabled = true,
    }
    timeSpellConfigSave()
    applyManualKey(data.spell, data.spell)
    build()
    clearForm()
    note("Contador adicionado.", GREEN)
end

F.cancel.onClick = function()
    clearForm()
    for _, row in ipairs(rows) do paintRow(row) end
    note("")
end

-- captura: um unico onKeyPress para sempre (so age enquanto "capturing")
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

-- botoes do mouse (3 em diante; esquerdo/direito ficam livres para clicar na interface)
macro(20, function()
    if not capturing then return end
    for n = 3, 12 do
        local ok, held = pcall(function() return g_mouse and g_mouse.isPressed(n) end)
        if ok and held then
            local prefix = ""
            for _, mod in ipairs({ "Ctrl", "Shift", "Alt" }) do
                local okm, down = pcall(function() return isKeyPressed and isKeyPressed(mod) end)
                if okm and down then prefix = prefix .. mod .. "+" end
            end
            local name = prefix .. "Mouse" .. n
            setKey(name)
            setCapturing(false)
            note("Botao do mouse capturado: " .. name, GREEN)
            return
        end
    end
end)

F.capture.onClick = function()
    setCapturing(not capturing)
    if capturing then note("Aperte a tecla, combinacao ou botao do mouse (meio/lateral).", CYAN) else note("") end
end
F.keyClear.onClick = function()
    setCapturing(false)
    setKey("")
    note("Sem tecla manual (salve para aplicar).", GRAY)
end
F.onlyTarget.onClick = function()
    F.onlyTarget.flag = not F.onlyTarget.flag
    F.onlyTarget:setOn(F.onlyTarget.flag)
end
F.capture:setTooltip("Clique e aperte a tecla, combinacao (ex.: Ctrl+Q) ou botao do mouse. Esc cancela.")
F.keyClear:setTooltip("Tira a tecla manual deste jutsu (o contador continua).")
F.onlyTarget:setTooltip("So age enquanto voce estiver atacando um alvo.")

F.total:setTooltip("Tempo ate poder usar o jutsu de novo, em segundos.")
F.active:setTooltip("Quanto tempo o efeito dura depois de usado, em segundos (0 = sem efeito).")
F.posX:setTooltip("Posicao horizontal do contador na tela. Vazio = 0.")
F.posY:setTooltip("Posicao vertical do contador na tela. Vazio = 39.")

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
        timeSpellConfigSave()
        paintRow(row)
        paintState(row)
    end
    row.en:setTooltip("Mostrar/esconder este contador na tela")
    row.rm:setTooltip("Remover (clique duas vezes)")
    local armed = 0
    row.rm.onClick = function()
        if now - armed > 3000 then
            armed = now
            row.rm:setText("?")
            schedule(3100, function() if row.rm then pcall(function() row.rm:setText("X") end) end end)
            return
        end
        spells()[entry.spell] = nil
        dropWidget(entry.spell)
        if selected == entry then clearForm() end
        reindex()
        timeSpellConfigSave()
        build()
    end

    -- arrastar para reordenar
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
        local position = 0
        for _, other in ipairs(rowsPanel:getChildren()) do
            if other.row then
                position = position + 1
                other.row.entry.index = position
            end
        end
        timeSpellConfigSave()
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
        local empty = setupUI("Label\n  height: 30\n  font: verdana-11px-rounded\n  text-align: left\n  color: #9A9A9A\n", rowsPanel)
        empty:setText("Nenhum contador ainda. Use o formulario ao lado.")
    end
end

-- ---------------------------------------------------------------- janela
local panel = g_ui.getRootWidget():recursiveGetChildById(timeSpellPanelName)

local function updateHint()
    local on = TimeSpellConfig.enabled == true
    hint:setText((on and "TIME SPELL ligado." or "TIME SPELL DESLIGADO (ligue no botao da aba).") .. NL
        .. "ON/OFF mostra o contador | X remove" .. NL .. "Arraste uma linha para ordenar")
    hint:setColor(on and GREEN or RED)
end

local function close()
    setCapturing(false)
    rememberHeight()
    window:hide()
    timeSpellConfigSave()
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

-- botao direito em TIME SPELL abre este painel (clique normal continua ligando/desligando, como antes)
if panel then
    local previousRelease = panel.onMouseRelease
    panel.onMouseRelease = function(widget, mousePos, mouseButton)
        if mouseButton == 2 then
            local ok, err = pcall(open)
            if not ok then warn("[Time Spell] erro ao abrir o painel: " .. tostring(err)) end
            return true
        end
        if previousRelease then return previousRelease(widget, mousePos, mouseButton) end
    end
end

-- situacao em tempo real
macro(400, function()
    if not window:isVisible() then return end
    for _, row in ipairs(rows) do paintState(row) end
    updateHint()
    rememberHeight()
end)

clearForm()
