-- Painel de Manual Keys (novo visual). Abre com o botao direito em MANUAL KEYS, como antes.
-- Usa os MESMOS dados do painel antigo (storageProfiles.keySpells: index, spellCast, keyPress, enabled): formato e o
-- macro de teclas do C_Loader nao mudam. O painel antigo continua no C_Loader, so fica escondido.
-- Esquerda: lista de teclas (arraste para reordenar). Direita: formulario (capturar tecla + jutsu).
-- Jutsu vazio = a tecla so PAUSA o combo enquanto estiver pressionada (como no painel antigo).
if not (keyIcon and keyInterface and scriptFuncs and firstLetterUpper) then return end

local accent = corText or "#F072DC"
local RED, GRAY, TEXT, WHITE, GREEN, CYAN = "#FF6B6B", "#9A9A9A", "#E6E6E6", "#FFFFFF", "#7EE08A", "#00FFFF"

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
    text: ~~ MANUAL KEYS ~~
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
    height: 30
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
      text: NOVA TECLA

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 24
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Tecla
    TextEdit
      id: keyText
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 40
      width: 100
      editable: false
    Button
      id: capture
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 40
      margin-left: 108
      width: 230
      height: 20
      font: verdana-11px-rounded
      text: Capturar tecla
      color: #FFCA70

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 70
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Jutsu (vazio = so pausa o combo)
    TextEdit
      id: cast
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 86

    BotSwitch
      id: onlyTarget
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 118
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
      margin-top: 148
      height: 110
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
      text: Adicionar tecla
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
      text: Nova tecla
    Button
      id: test
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 290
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
    minimum: 450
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
keyInterface:hide()

-- tamanho: arraste a borda de baixo (minimo 450 para os botoes continuarem visiveis); altura lembrada entre sessoes
local MIN_HEIGHT, MAX_HEIGHT = 450, 800
storage.manualKeysPanel = storage.manualKeysPanel or {}
local panelConfig = storage.manualKeysPanel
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
for _, id in ipairs({ "formTitle", "keyText", "capture", "cast", "onlyTarget", "help", "status", "save", "cancel", "test" }) do F[id] = child(id) end
F.help:setText("Segure a tecla para repetir o jutsu." .. NL
  .. "Nao funciona com o chat aberto." .. NL
  .. "Precisa do botao MANUAL KEYS ligado." .. NL
  .. "So com alvo: so age enquanto ataca um alvo." .. NL
  .. "Jutsu vazio: so pausa o combo (tecla segurada)." .. NL
  .. "Capturar: clique e aperte a tecla ou um botao do mouse (meio/lateral). Esc cancela.")

local ROW = [[
UIWidget
  height: 44
  background-color: #FFFFFF12
  focusable: true
  draggable: true
  UIWidget
    id: badge
    phantom: true
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    width: 112
    background-color: #00000066
  Label
    id: keyCaption
    phantom: true
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 5
    width: 112
    font: verdana-11px-rounded
    text-align: center
    color: #9A9A9A
    text: TECLA
  Label
    id: key
    phantom: true
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 22
    width: 112
    font: verdana-11px-rounded
    text-align: center
    color: #F072DC
  Label
    id: name
    phantom: true
    anchors.top: parent.top
    anchors.left: badge.right
    anchors.right: parent.right
    margin-top: 6
    margin-left: 8
    margin-right: 66
    font: verdana-11px-rounded
    text-align: left
    color: #FFFFFF
  Label
    id: state
    phantom: true
    anchors.top: name.bottom
    anchors.left: badge.right
    margin-top: 4
    margin-left: 8
    width: 90
    font: verdana-11px-rounded
    text-align: left
  Label
    id: tags
    phantom: true
    anchors.top: name.bottom
    anchors.left: state.right
    anchors.right: parent.right
    margin-top: 4
    font: verdana-11px-rounded
    text-align: left
    color: #9A9A9A
  Button
    id: rm
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 6
    margin-right: 6
    size: 20 18
    color: #FF5555
    font: verdana-11px-rounded
  Button
    id: en
    text: ON
    anchors.top: parent.top
    anchors.right: rm.left
    margin-top: 6
    margin-right: 3
    size: 32 18
    font: verdana-11px-rounded
]]

-- o C_Loader pergunta aqui antes de usar/pausar por uma tecla ("So com alvo")
function ManualKeyAllowed(entry)
  if entry and entry.onlyWithTarget then
    local ok, attacking = pcall(function() return g_game.isAttacking() and g_game.getAttackingCreature() ~= nil end)
    return ok and attacking == true
  end
  return true
end

-- ---------------------------------------------------------------- dados
local function list() return (storageProfiles and storageProfiles.keySpells) or {} end
local function save() scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles) end
local function renumberData()
  for position, entry in ipairs(list()) do entry.index = position end
end

local selected = nil
local rows = {}
local build

local function trim(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- tecla segurada agora? (mesma ordem de preferencia do C_Loader)
local function pressed(keys)
  keys = tostring(keys or "")
  if keys == "" then return false end
  if ManualMouseHeld then
    local mouse = ManualMouseHeld(keys)
    if mouse ~= nil then return mouse end
  end
  local ok, result = pcall(function()
    if type(areKeysPressed) == "function" then return areKeysPressed(keys) end
    if type(isKeyPressed) == "function" then return isKeyPressed(keys) end
    return false
  end)
  return ok and result == true
end

local function paintRow(row)
  local entry = row.entry
  row.key:setText("[ " .. tostring(entry.keyPress or "?") .. " ]")
  row.tags:setText(entry.onlyWithTarget and "so com alvo" or "")
  local spell = trim(entry.spellCast)
  row.name:setText(spell ~= "" and firstLetterUpper(spell) or "(so pausa o combo)")
  row.name:setColor(spell ~= "" and WHITE or GRAY)
  row.en:setText(entry.enabled and "ON" or "OFF")
  row.en:setColor(entry.enabled and GREEN or GRAY)
  row.widget:setBackgroundColor(entry == selected and "#FFFFFF38" or "#FFFFFF12")
  row.widget:setTooltip("Tecla: " .. tostring(entry.keyPress) .. "\nJutsu: " .. (spell ~= "" and spell or "nenhum (pausa o combo)"))
end

local function paintState(row)
  local entry = row.entry
  if not entry.enabled then
    row.state:setText("DESLIGADA")
    row.state:setColor(GRAY)
  elseif pressed(entry.keyPress) then
    row.state:setText("SEGURADA")
    row.state:setColor(CYAN)
  else
    row.state:setText("aguardando")
    row.state:setColor(GREEN)
  end
end

-- ---------------------------------------------------------------- formulario
local capturing = false
local capturedKey = ""

local function note(text, color)
  F.status:setText(text or "")
  F.status:setColor(color or RED)
end

local function setCapturing(on)
  capturing = on
  F.capture:setText(on and "Aperte a tecla... (Esc cancela)" or "Capturar tecla")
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
  F.cast:setText("")
  F.onlyTarget.flag = false
  F.onlyTarget:setOn(false)
  F.formTitle:setText("NOVA TECLA")
  F.save:setText("Adicionar tecla")
  F.cancel:setVisible(false)
end

local function loadForm(entry)
  setCapturing(false)
  setKey(tostring(entry.keyPress or ""))
  F.cast:setText(tostring(entry.spellCast or ""))
  F.onlyTarget.flag = entry.onlyWithTarget == true
  F.onlyTarget:setOn(F.onlyTarget.flag)
  F.formTitle:setText("EDITANDO TECLA")
  F.save:setText("Salvar alteracoes")
  F.cancel:setVisible(true)
end

local function choose(entry)
  selected = entry
  for _, row in ipairs(rows) do paintRow(row) end
  loadForm(entry)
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
  if name == "" or name == "Ctrl" or name == "Shift" or name == "Alt" then return end   -- espera a tecla de verdade
  setKey(name)
  setCapturing(false)
  note("Tecla capturada: " .. name, GREEN)
end)

-- captura de botao do mouse (3 em diante; esquerdo/direito ficam livres para clicar na interface)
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
  if capturing then note("Aperte a tecla (ou combinacao) que quer usar.", CYAN) else note("") end
end
F.onlyTarget.onClick = function()
  F.onlyTarget.flag = not F.onlyTarget.flag
  F.onlyTarget:setOn(F.onlyTarget.flag)
end
F.onlyTarget:setTooltip("So age enquanto voce estiver atacando um alvo (sem alvo, a tecla nao faz nada nem pausa o combo).")
F.capture:setTooltip("Clique e aperte a tecla, combinacao (ex.: Ctrl+Q) ou botao do mouse (meio/lateral; aparece como Mouse<n>). Esc cancela.")

local function conflictWith(key, ignore)
  for _, entry in ipairs(list()) do
    if entry ~= ignore and entry.keyPress == key then return entry end
  end
  return nil
end

F.save.onClick = function()
  local key = capturedKey
  if key == "" then return note("Capture uma tecla primeiro.") end
  local spell = trim(F.cast:getText()):lower()
  local other = conflictWith(key, selected)
  if other then
    return note("A tecla " .. key .. " ja esta em uso" .. (trim(other.spellCast) ~= "" and (" por " .. trim(other.spellCast)) or "") .. ".")
  end
  if selected then
    selected.keyPress, selected.spellCast = key, spell
    selected.onlyWithTarget = F.onlyTarget.flag == true and true or nil
    save()
    for _, row in ipairs(rows) do paintRow(row) end
    return note("Alteracoes salvas.", GREEN)
  end
  local keys = list()
  keys[#keys + 1] = { index = #keys + 1, spellCast = spell, keyPress = key, enabled = true,
    onlyWithTarget = F.onlyTarget.flag == true and true or nil }
  save()
  build()
  clearForm()
  note("Tecla adicionada.", GREEN)
end

F.cancel.onClick = function()
  clearForm()
  for _, row in ipairs(rows) do paintRow(row) end
  note("")
end

F.test.onClick = function()
  local spell = trim(F.cast:getText()):lower()
  if spell == "" then return note("Digite o jutsu para testar.") end
  say(spell)
  note("Testando: " .. spell, GREEN)
end
F.test:setTooltip("Lanca o jutsu agora, para conferir se o nome esta certo")

-- ---------------------------------------------------------------- lista
local function makeRow(entry)
  local widget = setupUI(ROW, rowsPanel)
  local row = { widget = widget, entry = entry }
  for _, id in ipairs({ "key", "name", "state", "tags", "rm", "en" }) do row[id] = widget:recursiveGetChildById(id) end
  widget.row = row
  rows[#rows + 1] = row

  widget.onClick = function() choose(entry) end
  row.en.onClick = function()
    entry.enabled = not entry.enabled
    save()
    paintRow(row)
    paintState(row)
  end
  row.en:setTooltip("Ligar/desligar esta tecla")
  row.rm:setTooltip("Remover (clique duas vezes)")
  local armed = 0
  row.rm.onClick = function()
    if now - armed > 3000 then
      armed = now
      row.rm:setText("?")
      schedule(3100, function() if row.rm then pcall(function() row.rm:setText("X") end) end end)
      return
    end
    local keys = list()
    for position, value in ipairs(keys) do
      if value == entry then table.remove(keys, position) break end
    end
    if selected == entry then clearForm() end
    renumberData()
    save()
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
    local keys, ordered = list(), {}
    for _, other in ipairs(rowsPanel:getChildren()) do
      if other.row then ordered[#ordered + 1] = other.row.entry end
    end
    if #ordered == #keys then
      for position = 1, #keys do keys[position] = nil end
      for position, value in ipairs(ordered) do keys[position] = value end
      renumberData()
      save()
    end
    return true
  end

  paintRow(row)
  paintState(row)
  return row
end

build = function()
  for _, widget in ipairs(rowsPanel:getChildren()) do widget:destroy() end
  rows = {}
  local keys = list()
  for _, entry in ipairs(keys) do makeRow(entry) end
  if #keys == 0 then
    local empty = setupUI("Label\n  height: 30\n  font: verdana-11px-rounded\n  text-align: left\n  color: #9A9A9A\n", rowsPanel)
    empty:setText("Nenhuma tecla ainda. Use o formulario ao lado.")
  end
end

local function updateHint()
  local on = keyIcon.title and keyIcon.title:isOn()
  hint:setText((on and "MANUAL KEYS ligado." or "MANUAL KEYS DESLIGADO (ligue no botao da aba).") .. NL
    .. "ON/OFF liga a tecla | X remove | arraste para ordenar")
  hint:setColor(on and GREEN or RED)
end

local function close()
  setCapturing(false)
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

-- botao direito em MANUAL KEYS abre este painel; clique normal fecha (como antes)
keyIcon.onMouseRelease = function(widget, mousePos, mouseButton)
  if mouseButton == 2 then
    local ok, err = pcall(open)
    if not ok then warn("[Manual Keys] erro ao abrir o painel: " .. tostring(err)) end
  else
    window:hide()
    save()
  end
end

-- mostra em tempo real qual tecla esta segurada
macro(200, function()
  if not window:isVisible() then return end
  for _, row in ipairs(rows) do paintState(row) end
  updateHint()
  rememberHeight()
end)

clearForm()
