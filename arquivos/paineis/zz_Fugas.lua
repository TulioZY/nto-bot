-- Painel de Fugas (novo visual). Abre com o botao direito em FUGAS, como antes.
-- Usa os MESMOS dados do painel antigo (storageProfiles.fugaSpells): formato, ordem de prioridade
-- e o macro de fuga do C_Loader nao mudam. O painel antigo continua no C_Loader, so fica escondido.
-- Esquerda: lista de fugas (arraste uma linha para mudar a prioridade; de cima para baixo).
-- Direita: formulario para adicionar ou editar a fuga selecionada.
if not (fugaIcon and fugaInterface and refreshFugaList and scriptFuncs and firstLetterUpper) then return end

local accent = corText or "#F072DC"
local RED, GRAY, TEXT, WHITE, GREEN, CYAN, PINK = "#FF6B6B", "#9A9A9A", "#E6E6E6", "#FFFFFF", "#7EE08A", "#00FFFF", "#FF7FB0"

local window = setupUI([[
UIWindow
  size: 780 520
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
    text: ~~ FUGAS ~~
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
    width: 350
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
    width: 350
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
      text: NOVA FUGA

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 24
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Jutsu (o que se digita no jogo)
    TextEdit
      id: cast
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
      text: Nome na tela
    TextEdit
      id: onScreen
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 128

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 158
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Vida ate (%)
    TextEdit
      id: hp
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
      text: Recarga (s)
    TextEdit
      id: cdTotal
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 174
      margin-left: 122
      width: 110

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 158
      margin-left: 244
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Dura (s)
    TextEdit
      id: cdActive
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 174
      margin-left: 244
      width: 110

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 206
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Tipo
    BotSwitch
      id: revive
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 222
      width: 110
      height: 20
      text: Reviver
      font: verdana-11px-rounded
      image-source:
      background-color: #FFFFFF14
      $on:
        color: #F072DC
      $!on:
        color: #FFFFFF
    BotSwitch
      id: lifes
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 222
      margin-left: 122
      width: 110
      height: 20
      text: Vidas
      font: verdana-11px-rounded
      image-source:
      background-color: #FFFFFF14
      $on:
        color: #F072DC
      $!on:
        color: #FFFFFF
    BotSwitch
      id: multiple
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 222
      margin-left: 244
      width: 110
      height: 20
      text: Multiplas
      font: verdana-11px-rounded
      image-source:
      background-color: #FFFFFF14
      $on:
        color: #F072DC
      $!on:
        color: #FFFFFF

    Label
      id: lifesLabel
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 250
      width: 200
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Quantidade (1 a 10)
    TextEdit
      id: lifesValue
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 248
      margin-left: 210
      width: 50

    Label
      id: typeHelp
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 276
      height: 70
      font: verdana-11px-rounded
      color: #9A9A9A
      text-wrap: true
      text-align: left

    Label
      id: status
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 352
      height: 16
      font: verdana-11px-rounded
      color: #FF6B6B

    Button
      id: save
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 376
      width: 130
      height: 22
      font: verdana-11px-rounded
      text: Adicionar fuga
      color: #7EE08A
    Button
      id: cancel
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 376
      margin-left: 140
      width: 100
      height: 22
      font: verdana-11px-rounded
      text: Nova fuga
    Button
      id: test
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 376
      margin-left: 250
      width: 100
      height: 22
      font: verdana-11px-rounded
      text: Testar
      color: #00FFFF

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
fugaInterface:hide()

local function child(id) return window:recursiveGetChildById(id) end
local rowsPanel, form = child("rows"), child("form")
child("hint"):setText("Prioridade: de cima para baixo (arraste para mudar)." .. string.char(10) .. "ON/OFF liga | Tela mostra a recarga no jogo | X remove")
local F = {}
for _, id in ipairs({ "formTitle", "cast", "same", "orange", "onScreen", "hp", "cdTotal", "cdActive", "revive", "lifes",
  "multiple", "lifesLabel", "lifesValue", "typeHelp", "status", "save", "cancel", "test" }) do
  F[id] = child(id)
end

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
    margin-top: 2
    width: 92
    font: verdana-11px-rounded
    text-align: left
  Label
    id: tags
    phantom: true
    anchors.top: info.bottom
    anchors.left: state.right
    anchors.right: parent.right
    margin-top: 2
    font: verdana-11px-rounded
    text-align: left
    color: #9A9A9A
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

local TYPE_HELP = {
  none = "Fuga normal: usa o jutsu quando a vida chegar no valor e ele estiver pronto.",
  revive = "Reviver (ex.: izanagi): a recarga comeca na primeira confirmacao da magia.",
  lifes = "Vidas (ex.: jiongu): cada morte/renascimento com a fuga ativa gasta 1 vida.",
  multiple = "Multiplas (ex.: bangata karasu): varios usos por ciclo; a recarga comeca no ultimo uso.",
}

-- ---------------------------------------------------------------- dados
local function list() return (storageProfiles and storageProfiles.fugaSpells) or {} end
local function save() scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles) end

-- renumera (index = posicao), refaz os widgets de tempo na tela e salva
local function apply()
  local fugas = list()
  for position, entry in ipairs(fugas) do entry.index = position end
  refreshFugaList(fugaInterface, fugas)
  save()
end

-- os textos de recarga na tela (fugaSpellsWidgets) sao indexados pela posicao da fuga na lista.
-- Ao mudar a ordem, cada widget acompanha a sua fuga (nada e destruido nem recriado).
local function snapshotWidgets()
  local map = {}
  for _, entry in ipairs(list()) do map[entry] = fugaSpellsWidgets and fugaSpellsWidgets[entry.index] end
  return map
end

local function renumberAndRemap(map)
  local fugas = list()
  for position, entry in ipairs(fugas) do entry.index = position end
  if fugaSpellsWidgets then
    for key in pairs(fugaSpellsWidgets) do fugaSpellsWidgets[key] = nil end
    for position, entry in ipairs(fugas) do
      local widget = map[entry]
      if widget then
        fugaSpellsWidgets[position] = widget
        if attachSpellWidgetCallbacks then attachSpellWidgetCallbacks(widget, position, fugas) end
      end
    end
  end
  save()
end

local selected = nil
local rows = {}

local function trim(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function stateOf(entry)
  if not entry.enabled then return "DESLIGADA", GRAY end
  if entry.activeCooldown and entry.activeCooldown >= now then
    return "ATIVA " .. math.ceil((entry.activeCooldown - now) / 1000) .. "s", CYAN
  end
  if entry.totalCooldown and entry.totalCooldown > now then
    return "RECARGA " .. math.ceil((entry.totalCooldown - now) / 1000) .. "s", PINK
  end
  return "PRONTA", GREEN
end

local function tagsOf(entry)
  local tags = {}
  if entry.enableRevive then tags[#tags + 1] = "Reviver" end
  if entry.enableLifes then tags[#tags + 1] = "Vidas " .. tostring(entry.amountLifes or "?") end
  if entry.enableMultiple then tags[#tags + 1] = "Multiplas x" .. tostring(entry.amountMultiple or 3) end
  return table.concat(tags, " | ")
end

local function paintRow(row)
  local entry = row.entry
  row.name:setText((entry.onScreen and entry.onScreen ~= "") and entry.onScreen or firstLetterUpper(entry.spellCast))
  row.info:setText("HP ate " .. tostring(entry.selfHealth) .. "%  |  recarga " .. tostring(entry.cooldownTotal) .. "s  |  dura "
    .. tostring(entry.cooldownActive) .. "s")
  row.tags:setText(tagsOf(entry))
  row.en:setText(entry.enabled and "ON" or "OFF")
  row.en:setColor(entry.enabled and GREEN or GRAY)
  row.ts:setColor(entry.enableTimeSpell and accent or GRAY)
  row.widget:setBackgroundColor(entry == selected and "#FFFFFF38" or "#FFFFFF12")
  row.widget:setTooltip("Jutsu: " .. tostring(entry.spellCast) .. "\nMensagem laranja: " .. tostring(entry.orangeSpell))
end

local function paintState(row)
  local text, color = stateOf(row.entry)
  row.state:setText(text)
  row.state:setColor(color)
end

local function renumber()   -- so atualiza os numeros na ordem atual dos widgets (sem recriar nada)
  local position = 0
  for _, widget in ipairs(rowsPanel:getChildren()) do
    position = position + 1
    if widget.row then widget.row.num:setText(tostring(position)) end
  end
end

-- ---------------------------------------------------------------- formulario
local mode = nil   -- nil | "lifes" | "multiple"

local function showType()
  F.revive:setOn(F.revive.flag == true)
  F.lifes:setOn(mode == "lifes")
  F.multiple:setOn(mode == "multiple")
  F.lifesLabel:setVisible(mode ~= nil)
  F.lifesValue:setVisible(mode ~= nil)
  F.lifesLabel:setText(mode == "multiple" and "Quantos usos por ciclo (1-10)" or "Quantas vidas (1-10)")
  local lines = { TYPE_HELP[mode or "none"] }
  if F.revive.flag then lines[#lines + 1] = TYPE_HELP.revive end
  F.typeHelp:setText(table.concat(lines, "\n"))
end

local function note(text, color)
  F.status:setText(text or "")
  F.status:setColor(color or RED)
end

local function clearForm()
  selected = nil
  F.formTitle:setText("NOVA FUGA")
  F.save:setText("Adicionar fuga")
  F.cancel:setVisible(false)
  F.cast:setText("")
  F.orange:setText("")
  F.same:setChecked(true)
  F.orange:setEnabled(false)
  F.onScreen:setText("")
  F.hp:setText("")
  F.cdTotal:setText("")
  F.cdActive:setText("")
  F.lifesValue:setText("")
  F.revive.flag, mode = false, nil
  showType()
end

local function loadForm(entry)
  F.formTitle:setText("EDITANDO FUGA")
  F.save:setText("Salvar alteracoes")
  F.cancel:setVisible(true)
  F.cast:setText(tostring(entry.spellCast or ""))
  local same = entry.orangeSpell == nil or entry.orangeSpell == entry.spellCast
  F.same:setChecked(same)
  F.orange:setText(tostring(entry.orangeSpell or entry.spellCast or ""))
  F.orange:setEnabled(not same)
  F.onScreen:setText(tostring(entry.onScreen or ""))
  F.hp:setText(tostring(entry.selfHealth or ""))
  F.cdTotal:setText(tostring(entry.cooldownTotal or ""))
  F.cdActive:setText(tostring(entry.cooldownActive or 0))
  F.revive.flag = entry.enableRevive == true
  mode = entry.enableLifes and "lifes" or (entry.enableMultiple and "multiple" or nil)
  F.lifesValue:setText(tostring(mode == "multiple" and (entry.amountMultiple or entry.count or 3) or entry.amountLifes or ""))
  showType()
end

local function readForm()
  local cast = trim(F.cast:getText()):lower()
  if cast == "" then return nil, "Digite o jutsu." end
  local orange = F.same:isChecked() and cast or trim(F.orange:getText()):lower()
  if orange == "" then orange = cast end
  local onScreen = trim(F.onScreen:getText())
  if onScreen == "" then onScreen = firstLetterUpper(cast) end
  local hp = tonumber(trim(F.hp:getText()))
  if not hp or hp < 1 or hp > 100 then return nil, "Vida deve ser de 1 a 100." end
  local total = tonumber(trim(F.cdTotal:getText()))
  if not total or total < 1 then return nil, "Informe a recarga em segundos (maior que 0)." end
  local active = tonumber(trim(F.cdActive:getText())) or 0
  if active < 0 then return nil, "Tempo ativo invalido." end
  local amount
  if mode then
    amount = tonumber(trim(F.lifesValue:getText()))
    if not amount or amount < 1 or amount > 10 then
      return nil, (mode == "multiple" and "Usos" or "Vidas") .. " deve ser de 1 a 10."
    end
  end
  return { cast = cast, orange = orange, onScreen = onScreen, hp = math.floor(hp), total = total, active = active,
    amount = amount and math.floor(amount) or nil }
end

local function applyFlags(entry, data)
  if mode == "lifes" then
    entry.enableLifes, entry.amountLifes, entry.lifes = true, data.amount, entry.lifes or 0
  else
    entry.enableLifes, entry.amountLifes, entry.lifes = nil, nil, nil
  end
  if F.revive.flag then
    if not entry.enableRevive then entry.alreadyChecked = false end
    entry.enableRevive = true
  else
    entry.enableRevive, entry.alreadyChecked = nil, nil
  end
  if mode == "multiple" then
    -- count = usos que restam no ciclo; amountMultiple = usos por ciclo (o C_Loader recarrega com esse valor)
    if entry.amountMultiple ~= data.amount or not entry.count or entry.count > data.amount then entry.count = data.amount end
    entry.enableMultiple, entry.amountMultiple = true, data.amount
  else
    entry.enableMultiple, entry.count, entry.amountMultiple = nil, nil, nil
  end
end

-- ---------------------------------------------------------------- lista
local build
local dragMap = nil

local function choose(entry)
  selected = entry
  for _, row in ipairs(rows) do paintRow(row) end
  loadForm(entry)
  note("")
end

local function makeRow(entry)
  local widget = setupUI(ROW, rowsPanel)
  local row = { widget = widget, entry = entry }
  for _, id in ipairs({ "num", "name", "info", "state", "tags", "rm", "ts", "en" }) do row[id] = widget:recursiveGetChildById(id) end
  widget.row = row
  rows[#rows + 1] = row

  widget.onClick = function() choose(entry) end

  row.en.onClick = function()
    entry.enabled = not entry.enabled
    save()
    paintRow(row)
    paintState(row)
  end
  row.ts.onClick = function()
    entry.enableTimeSpell = not entry.enableTimeSpell
    local shown = fugaSpellsWidgets and fugaSpellsWidgets[entry.index]
    if shown then
      if entry.enableTimeSpell then shown:show() else shown:hide() end
    end
    save()
    paintRow(row)
  end
  row.ts:setTooltip("Tela: mostra ou esconde a recarga desta fuga na tela do jogo")
  row.en:setTooltip("Ligar/desligar esta fuga")
  row.rm:setTooltip("Remover (clique duas vezes)")
  local armed = 0
  row.rm.onClick = function()
    if now - armed > 3000 then
      armed = now
      row.rm:setText("?")
      schedule(3100, function() if row.rm then pcall(function() row.rm:setText("X") end) end end)
      return
    end
    local fugas, map = list(), snapshotWidgets()
    for position, value in ipairs(fugas) do
      if value == entry then table.remove(fugas, position) break end
    end
    if map[entry] then pcall(function() map[entry]:destroy() end) end
    if selected == entry then clearForm() end
    renumberAndRemap(map)
    build()
  end

  -- arrastar para reordenar: a linha vai trocando de lugar com a que estiver sob o mouse
  widget.onDragEnter = function(self, mousePos)
    self:setOpacity(0.6)
    dragMap = snapshotWidgets()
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
    local fugas, ordered = list(), {}
    for _, other in ipairs(rowsPanel:getChildren()) do
      if other.row then ordered[#ordered + 1] = other.row.entry end
    end
    if #ordered == #fugas and dragMap then
      for position = 1, #fugas do fugas[position] = nil end
      for position, value in ipairs(ordered) do fugas[position] = value end
      renumberAndRemap(dragMap)
      renumber()
    end
    dragMap = nil
    return true
  end

  paintRow(row)
  paintState(row)
  return row
end

build = function()
  for _, widget in ipairs(rowsPanel:getChildren()) do widget:destroy() end
  rows = {}
  local fugas = list()
  for _, entry in ipairs(fugas) do makeRow(entry) end
  renumber()
  if #fugas == 0 then
    local empty = setupUI("Label\n  height: 30\n  font: verdana-11px-rounded\n  text-align: left\n  color: #9A9A9A\n", rowsPanel)
    empty:setText("Nenhuma fuga ainda. Use o formulario ao lado.")
  end
end

-- ---------------------------------------------------------------- botoes e eventos
F.same.onCheckChange = function(self, checked)
  F.orange:setEnabled(not checked)
  if not checked and trim(F.orange:getText()) == "" then F.orange:setText(F.cast:getText()) end
end
F.cast.onTextChange = function(self, text)
  if F.same:isChecked() then F.orange:setText(text) end
end

F.revive.onClick = function()
  F.revive.flag = not F.revive.flag
  showType()
end
F.lifes.onClick = function()
  mode = (mode ~= "lifes") and "lifes" or nil
  showType()
end
F.multiple.onClick = function()
  mode = (mode ~= "multiple") and "multiple" or nil
  showType()
end
F.revive:setTooltip("Reviver: fuga de ressurreicao (ex.: izanagi).")
F.lifes:setTooltip("Vidas: numero de renascimentos suportados durante a fuga ativa (ex.: jiongu).")
F.multiple:setTooltip("Multiplas: 3 usos por ciclo (ex.: bangata karasu). Nao combina com Vidas.")
F.hp:setTooltip("A fuga dispara quando a vida chegar a esse valor. Sobe sozinho quando ha jogadores atacando.")
F.cdTotal:setTooltip("Tempo ate poder usar de novo, em segundos.")
F.cdActive:setTooltip("Quanto tempo a fuga dura depois de usada, em segundos.")

F.cancel.onClick = function()
  clearForm()
  for _, row in ipairs(rows) do paintRow(row) end
  note("")
end

F.save.onClick = function()
  local data, problem = readForm()
  if not data then return note(problem) end
  local fugas = list()
  if selected then
    selected.spellCast, selected.orangeSpell, selected.onScreen = data.cast, data.orange, data.onScreen
    selected.selfHealth, selected.cooldownTotal, selected.cooldownActive = data.hp, data.total, data.active
    applyFlags(selected, data)
    save()
    for _, row in ipairs(rows) do paintRow(row) end
    note("Alteracoes salvas.", GREEN)
    return
  end
  for _, value in ipairs(fugas) do
    if value.spellCast == data.cast then return note("Esse jutsu ja esta na lista. Selecione-o para editar.") end
  end
  local entry = {
    index = #fugas + 1, spellCast = data.cast, orangeSpell = data.orange, onScreen = data.onScreen,
    selfHealth = data.hp, cooldownActive = data.active, cooldownTotal = data.total, enableTimeSpell = true, enabled = true,
  }
  applyFlags(entry, data)
  fugas[#fugas + 1] = entry
  apply()
  build()
  clearForm()
  for _, row in ipairs(rows) do paintRow(row) end
  note("Fuga adicionada.", GREEN)
end

F.test.onClick = function()
  local cast = trim(F.cast:getText()):lower()
  if cast == "" then return note("Digite o jutsu para testar.") end
  say(cast)
  note("Testando: " .. cast, GREEN)
end
F.test:setTooltip("Lanca o jutsu agora, para conferir se o nome esta certo")

local function close()
  window:hide()
  save()
end
child("closeButton").onClick = close
window:recursiveGetChildById("closeX").onClick = close

local function open()
  build()
  clearForm()
  note("")
  window:show()
  window:raise()
  window:focus()
end

-- botao direito em FUGAS abre este painel; clique normal fecha (como antes)
fugaIcon.onMouseRelease = function(widget, mousePos, mouseButton)
  if mouseButton == 2 then
    local ok, err = pcall(open)
    if not ok then warn("[Fugas] erro ao abrir o painel: " .. tostring(err)) end
  else
    window:hide()
    save()
  end
end

-- situacao (pronta / ativa / recarga) em tempo real
macro(400, function()
  if not window:isVisible() then return end
  for _, row in ipairs(rows) do paintState(row) end
end)

clearForm()
