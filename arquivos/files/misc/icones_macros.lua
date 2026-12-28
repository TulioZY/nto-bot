-- ICONES DAS MACROS: lista TODOS os icones da tela (os que o bot ja cria e os criados aqui). O usuario pode criar icone para
-- qualquer macro do bot que liga/desliga (macro + ID de item + texto), editar imagem/texto de qualquer icone, e remover:
-- remover um icone criado aqui apaga ele; remover um icone nativo so o OCULTA (da para mostrar de novo na mesma lista).
-- Lista de imagens: IDs de item do jogo ate MAX_ITEM_ID (galeria com paginas, como a do efeito do Sense). A lista so e montada
-- na primeira vez que a galeria e aberta (fica em memoria depois); abrir este painel nao custa nada ao bot.
-- Abre pelo painel CONFIGS > VISUAL. O registro dos icones e as regras de ocultar/trocar ficam em main/icones_hub.lua.
-- Dados (storage.macroIcons): list = { { id = "mi<n>", macro = "<nome da macro>", item = <ID>, text = "<texto>" } }.
-- O estado ligado/desligado e a posicao de cada icone ficam em storage._icons (do proprio bot), como nos icones nativos.
local accent = corText or "#F072DC"
local RED, GRAY, GREEN = "#FF6B6B", "#9A9A9A", "#7EE08A"
local NL = string.char(10)

if not IconHub then
    warn("[Icones] a base dos icones (main/icones_hub) nao carregou: painel ICONES DAS MACROS desativado.")
    return
end
local db = storage.macroIcons

-- ---------------------------------------------------------------- macros e icones
-- Duas origens de icone: MACROS (as que tem botao liga/desliga na lista de macros) e BOTOES (os botoes liga/desliga que o bot
-- cria por conta propria: Atacar Time, Jutsus Especiais, Time Spell, Combo, Fugas, Manual Keys, Auto Jump, Auto Escadas...).
-- No botao, o icone aperta o botao e acompanha o estado dele (1 verificacao leve a cada 500 ms, so dos icones de botao).
local SWITCH_TAG = "  (botao)"
local live = {}   -- por id do icone: { switch = <widget do botao>, sync = <funcao> } (so em memoria; o storage grava JSON)

local function macroFor(name, owner)   -- macro com esse nome que ainda nao tem icone (ou que ja tem o icone `owner`)
    for _, candidate in ipairs(_macros) do
        if candidate.name == name and candidate.switch and (not candidate.icon or candidate.icon == owner) then return candidate end
end
return nil
end

local function macroOf(record)   -- a macro que este icone controla (se houver)
    for _, candidate in ipairs(_macros) do
        if candidate.icon and candidate.icon == record.widget then return candidate end
end
return nil
end

local function collectSwitches()   -- botoes liga/desliga do bot que nao sao de macro: { widget =, name = <texto do botao> }
    local macroSwitch, found = {}, {}
    for _, candidate in ipairs(_macros) do
        if candidate.switch then macroSwitch[candidate.switch] = true end
    end
    local function walk(widget)
        for _, child in ipairs(widget:getChildren() or {}) do
            local okStyle, style = pcall(function() return child:getStyleName() end)
            if okStyle and style == "BotSwitch" and not macroSwitch[child] and type(child.onClick) == "function" then
                local okText, text = pcall(function() return child:getText() end)
                if okText and type(text) == "string" and text ~= "" then found[#found + 1] = { widget = child, name = text } end
            end
            walk(child)
        end
    end
    pcall(walk, modules.game_bot.contentsPanel)
    return found
end

local function switchClaimed(widget, owner)   -- ja e o icone de outra entrada?
    for _, entry in ipairs(db.list) do
        if entry ~= owner and live[entry.id] and live[entry.id].switch == widget then return true end
end
return false
end

local function findSwitch(name, owner)
    for _, candidate in ipairs(collectSwitches()) do
        if candidate.name == name and not switchClaimed(candidate.widget, owner) then return candidate.widget end
    end
    return nil
end

-- o que o usuario ve na gaveta: macros pelo nome; botoes pelo nome + "(botao)"
local function sourceLabel(entry) return entry.kind == "switch" and (entry.macro .. SWITCH_TAG) or entry.macro end

local function parseLabel(label)   -- -> nome, tipo
    if label:sub(-#SWITCH_TAG) == SWITCH_TAG then return label:sub(1, #label - #SWITCH_TAG), "switch" end
    return label, nil
end

local function availableSources(include)   -- include = rotulo da origem do icone em edicao (continua na lista)
    local labels, seen = {}, {}
    for _, candidate in ipairs(_macros) do
        local name = candidate.name
        if type(name) == "string" and name ~= "" and candidate.switch and not seen[name] and (not candidate.icon or name == include) then
            seen[name] = true
            labels[#labels + 1] = name
        end
    end
    for _, candidate in ipairs(collectSwitches()) do
        local label = candidate.name .. SWITCH_TAG
        local claimedByOthers = false
        for _, entry in ipairs(db.list) do
            if live[entry.id] and live[entry.id].switch == candidate.widget and sourceLabel(entry) ~= include then claimedByOthers = true end
        end
        if not seen[label] and not claimedByOthers then
            seen[label] = true
            labels[#labels + 1] = label
        end
    end
    table.sort(labels, function(a, b) return a:lower() < b:lower() end)
    return labels
end

-- Icone novo nasce na posicao 400/400 (px, a partir do canto da tela do jogo) para ser facil de achar. O bot guarda a posicao em
-- fracao (0 a 1) da area livre da tela, entao convertemos aqui. Icone que ja tem posicao salva nao e movido.
local ICON_START_X, ICON_START_Y, ICON_SIZE = 400, 400, 50
local function startPosition(id)
    local config = storage._icons[id]
    if type(config.x) == "number" and type(config.y) == "number" then return end
    local ok, width, height = pcall(function()
        local rect = modules.game_interface.gameMapPanel:getRect()
        return rect.width, rect.height
    end)
    if not ok or type(width) ~= "number" or width <= ICON_SIZE + 10 or height <= ICON_SIZE + 10 then return end
    config.x = math.min(1, math.max(0, ICON_START_X / (width - ICON_SIZE)))
    config.y = math.min(1, math.max(0, ICON_START_Y / (height - ICON_SIZE)))
end

local function build(entry)   -- cria o icone na tela (false se a macro/botao ainda nao existe)
    local existing = IconHub.byId[entry.id]
    if existing and existing.widget then return true end
    if type(storage._icons) ~= "table" then storage._icons = {} end
    local ok, widget
    if entry.kind == "switch" then
        local target = findSwitch(entry.macro, entry)
        if not target then return false end
        storage._icons[entry.id] = type(storage._icons[entry.id]) == "table" and storage._icons[entry.id] or {}
        storage._icons[entry.id].enabled = target:isOn()   -- o icone nasce igual ao estado atual do botao
        startPosition(entry.id)
        live[entry.id] = { switch = target }
        ok, widget = pcall(addIcon, entry.id, { item = entry.item > 0 and entry.item or nil, text = entry.text }, function(_, state)
            if state ~= target:isOn() then pcall(function() target.onClick(target) end) end
        end)
        if ok and widget then
            live[entry.id].sync = function()   -- o botao mudou por outro caminho (painel, atalho): o icone acompanha
                local want = target:isOn()
                if widget.status:isOn() ~= want then widget.setOn(want) end
            end
        else
            live[entry.id] = nil
        end
    else
        local target = macroFor(entry.macro, nil)
        if not target then return false end
        storage._icons[entry.id] = type(storage._icons[entry.id]) == "table" and storage._icons[entry.id] or {}
        storage._icons[entry.id].enabled = target.isOn()   -- o icone nasce igual ao estado atual da macro
        startPosition(entry.id)
        ok, widget = pcall(addIcon, entry.id, { item = entry.item > 0 and entry.item or nil, text = entry.text }, target)
    end
    if not ok or not widget then return false end
    local record = IconHub.byId[entry.id]
    if record then record.custom = entry end
    return true
end

local function destroy(entry)
    local record = IconHub.byId[entry.id]
    if record and record.widget then
        for _, candidate in ipairs(_macros) do
            if candidate.icon == record.widget then candidate.icon = nil end
        end
        pcall(function() record.widget:destroy() end)
        IconHub.forget(record)
    end
    live[entry.id] = nil
    if type(storage._icons) == "table" then storage._icons[entry.id] = nil end
end

macro(500, function()   -- icones de botao: acompanham o estado do botao
    for _, entry in ipairs(db.list) do
        local state = live[entry.id]
        if state and state.sync then state.sync() end
end
end)

local function buildAll()
    local missing = 0
    for _, entry in ipairs(db.list) do
        if not build(entry) then missing = missing + 1 end
    end
    return missing
end

-- os arquivos de farm criam macros depois deste: tenta de novo mais tarde
for _, entry in ipairs(db.list) do entry.switch, entry.sync, entry.widget = nil, nil, nil end
buildAll()
schedule(3000, function() if buildAll() > 0 then schedule(7000, buildAll) end end)

-- ---------------------------------------------------------------- IDs validos (galeria)
local ITEM_CATEGORY = 0
-- ultimo ID de item que existe no servidor hoje (os de cima sao vazios). Atualizar aqui quando o servidor ganhar itens novos.
local MAX_ITEM_ID = 17010
local PROBE_ID = 2160   -- item que sempre existe: se o cliente nao o reconhece, a validacao nao responde
local validIds, unchecked = nil, false

local function isValidItem(id)
    local ok, valid = pcall(function() return g_things.isValidDatId(id, ITEM_CATEGORY) end)
    if ok and valid then return true end
    local okThing, thing = pcall(function() return g_things.getThingType(id, ITEM_CATEGORY) end)
    if okThing and thing then
        local okNull, isNull = pcall(function() return thing:isNull() end)
        return okNull and isNull == false
    end
    return false
end

local function loadIds()
    if validIds then return validIds end
    validIds = {}
    if isValidItem(PROBE_ID) then   -- a validacao responde: confere um a um
        for id = 100, MAX_ITEM_ID do
            if isValidItem(id) then validIds[#validIds + 1] = id end
    end
    end
    if #validIds == 0 then   -- o cliente nao respondeu a validacao: mostra toda a faixa que existe (sem validar)
        unchecked = true
        for id = 100, MAX_ITEM_ID do validIds[#validIds + 1] = id end
    end
    return validIds
end

-- ---------------------------------------------------------------- janela principal
local window = setupUI([[
UIWindow
  size: 520 610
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
    text: ~~ ICONES DAS MACROS ~~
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
    anchors.right: parent.right
    height: 44
    margin-top: 8
    margin-left: 14
    margin-right: 14
    font: verdana-11px-rounded
    color: #9A9A9A
    text-wrap: true
    text-align: left

  Label
    id: formTitle
    anchors.top: hint.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    margin-left: 14
    font: verdana-11px-rounded
    color: #F072DC

  Label
    id: macroLabel
    anchors.top: formTitle.bottom
    anchors.left: parent.left
    margin-top: 6
    margin-left: 14
    font: verdana-11px-rounded
    color: #9A9A9A
    text: Macro ou botao liga/desliga

  ComboBox
    id: macroList
    anchors.top: macroLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 2
    margin-left: 14
    margin-right: 14
    height: 20
    font: verdana-11px-rounded

  Label
    id: idLabel
    anchors.top: macroList.bottom
    anchors.left: parent.left
    margin-top: 8
    margin-left: 14
    font: verdana-11px-rounded
    color: #9A9A9A
    text: ID da imagem (vazio ou 0 = sem imagem, so texto)

  TextEdit
    id: itemId
    anchors.top: idLabel.bottom
    anchors.left: parent.left
    margin-top: 2
    margin-left: 14
    width: 90

  UIItem
    id: preview
    anchors.top: idLabel.bottom
    anchors.left: itemId.right
    margin-top: -6
    margin-left: 10
    size: 34 34
    virtual: true
    phantom: true
    background-color: #00000066

  Button
    id: pick
    anchors.top: idLabel.bottom
    anchors.left: preview.right
    margin-top: 2
    margin-left: 10
    width: 170
    height: 20
    font: verdana-11px-rounded
    text: Escolher na galeria
    color: #FFCA70

  Label
    id: textLabel
    anchors.top: itemId.bottom
    anchors.left: parent.left
    margin-top: 10
    margin-left: 14
    font: verdana-11px-rounded
    color: #9A9A9A
    text: Texto do icone

  TextEdit
    id: iconText
    anchors.top: textLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 2
    margin-left: 14
    margin-right: 14

  Label
    id: status
    anchors.top: iconText.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    margin-left: 14
    height: 16
    font: verdana-11px-rounded
    color: #FF6B6B

  Button
    id: add
    anchors.top: status.bottom
    anchors.left: parent.left
    margin-top: 4
    margin-left: 14
    width: 150
    height: 22
    font: verdana-11px-rounded
    color: #7EE08A

  Button
    id: cancel
    anchors.top: status.bottom
    anchors.left: add.right
    margin-top: 4
    margin-left: 8
    width: 110
    height: 22
    font: verdana-11px-rounded
    text: Novo icone

  Button
    id: center
    anchors.top: status.bottom
    anchors.left: cancel.right
    margin-top: 4
    margin-left: 8
    width: 150
    height: 22
    font: verdana-11px-rounded
    text: Centralizar na tela
    color: #FFCA70

  Label
    id: listTitle
    anchors.top: add.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 12
    text-align: center
    font: verdana-11px-rounded
    color: #F072DC
    text: ICONES NA TELA

  ScrollablePanel
    id: listScroll
    anchors.top: listTitle.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: separator.top
    margin-top: 6
    margin-left: 14
    margin-right: 26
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
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, true) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end

local rowsPanel = window:recursiveGetChildById("rows")
window.hint:setText("Todos os icones da tela estao na lista. Clique em um para editar a imagem e o texto; X remove (os nativos so ficam ocultos)."
    .. NL .. "Para criar um icone novo, escolha a macro, o ID da imagem e o texto. Ctrl + arrastar move o icone na tela.")
local note = PanelKit and PanelKit.noteFor(window.status, RED) or function() end

-- ---------------------------------------------------------------- galeria de imagens
local COLUMNS, ROWS = 6, 5
local PER_PAGE = COLUMNS * ROWS

local galleryOtui = [[
UIWindow
  size: 420 540
  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.centerIn: parent
  padding-top: 38
  padding-left: 18
  padding-right: 18
  padding-bottom: 12

  Label
    id: galleryHeader
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: -28
    margin-left: -18
    margin-right: -18
    text-align: center
    font: verdana-11px-rounded
    text: ~~ IMAGENS (IDs DE ITEM) ~~
    color: #FFFFFF

  Button
    id: galleryX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: -32
    margin-right: -14
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded
]]
for i = 1, PER_PAGE do
    local column, row = (i - 1) % COLUMNS, math.floor((i - 1) / COLUMNS)
    galleryOtui = galleryOtui .. "\n  UIWidget\n    id: cell" .. i .. "\n    anchors.top: parent.top\n    anchors.left: parent.left\n"
        .. "    margin-top: " .. (row * 72 + 4) .. "\n    margin-left: " .. (column * 61) .. "\n    size: 58 68\n"
        .. "    border-width: 1\n    border-color: #000000\n    background-color: #00000066\n"
        .. "\n    UIItem\n      id: shot\n      anchors.top: parent.top\n      anchors.horizontalCenter: parent.horizontalCenter\n"
        .. "      margin-top: 4\n      size: 40 40\n      virtual: true\n      phantom: true\n"
        .. "\n    Label\n      id: label\n      anchors.bottom: parent.bottom\n      anchors.left: parent.left\n"
        .. "      anchors.right: parent.right\n      text-align: center\n      phantom: true\n"
end
galleryOtui = galleryOtui .. [[

  Button
    id: prevPage
    text: <
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-bottom: 36
    width: 36

  Button
    id: prevTen
    text: <<
    anchors.left: prevPage.right
    anchors.bottom: parent.bottom
    margin-bottom: 36
    margin-left: 4
    width: 36

  Label
    id: pageLabel
    anchors.verticalCenter: prevPage.verticalCenter
    anchors.left: prevTen.right
    margin-left: 8
    width: 90
    text-align: center

  Button
    id: nextTen
    text: >>
    anchors.verticalCenter: prevPage.verticalCenter
    anchors.left: pageLabel.right
    margin-left: 8
    width: 36

  Button
    id: nextPage
    text: >
    anchors.verticalCenter: prevPage.verticalCenter
    anchors.left: nextTen.right
    margin-left: 4
    width: 36

  Label
    id: jumpLabel
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-bottom: 8
    text: Ir para o ID:

  TextEdit
    id: jumpId
    anchors.verticalCenter: jumpLabel.verticalCenter
    anchors.left: jumpLabel.right
    margin-left: 6
    width: 80

  Button
    id: jump
    text: Ir
    anchors.verticalCenter: jumpLabel.verticalCenter
    anchors.left: jumpId.right
    margin-left: 6
    width: 40

  Button
    id: closeButton
    text: Fechar
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-bottom: 4
    width: 70
]]

local browser = setupUI(galleryOtui, g_ui.getRootWidget())
browser:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(browser, true) end
if BotPanelSkin then BotPanelSkin.register(browser, 82) end

local page, cellId = 1, {}

local function pages()
    return math.max(1, math.ceil(#loadIds() / PER_PAGE))
end

local function chosenItem() return tonumber(window.itemId:getText()) end

local function showPage()
    local list = loadIds()
    page = math.max(1, math.min(pages(), page))
    local current = chosenItem()
    for i = 1, PER_PAGE do
        local cell = browser["cell" .. i]
        local id = list[(page - 1) * PER_PAGE + i]
        cellId[i] = id
        cell:setVisible(id ~= nil)
        if id then
            cell.label:setText(tostring(id))
            cell:setBorderColor(id == current and "#FFD75E" or "#000000")
            pcall(function() cell.shot:setItemId(id) end)
        end
    end
    browser.pageLabel:setText(page .. " / " .. pages())
    browser.galleryHeader:setText(unchecked and "~~ IMAGENS (IDs DE ITEM, sem validacao) ~~" or "~~ IMAGENS (IDs DE ITEM) ~~")
end

local function showPreview()
    local id = chosenItem()
    pcall(function() window.preview:setItemId(id and id >= 100 and id or 0) end)
end

for i = 1, PER_PAGE do
    browser["cell" .. i].onClick = function()
        if not cellId[i] then return end
        window.itemId:setText(tostring(cellId[i]))
        showPreview()
        browser:hide()
    end
end
browser.prevPage.onClick = function() page = page - 1 showPage() end
browser.nextPage.onClick = function() page = page + 1 showPage() end
browser.prevTen.onClick = function() page = page - 10 showPage() end
browser.nextTen.onClick = function() page = page + 10 showPage() end
browser.jump.onClick = function()
    local target = tonumber(browser.jumpId:getText())
    if not target then return end
    local list = loadIds()
    local position = #list
    for index, id in ipairs(list) do
        if id >= target then position = index break end
    end
    page = math.floor((position - 1) / PER_PAGE) + 1
    showPage()
end
browser.closeButton.onClick = function() browser:hide() end
browser.galleryX.onClick = function() browser:hide() end

window.pick.onClick = function()
    local list = loadIds()
    local current = chosenItem()
    local position = 1
    if current then
        for index, id in ipairs(list) do
            if id >= current then position = index break end
        end
    end
    page = math.floor((position - 1) / PER_PAGE) + 1
    showPage()
    browser:show()
    browser:raise()
    browser:focus()
end

-- ---------------------------------------------------------------- lista de icones (nativos e criados aqui)
local ROW = [[
UIWidget
  height: 44
  background-color: #FFFFFF12
  focusable: true
  UIItem
    id: image
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 5
    margin-left: 6
    size: 34 34
    virtual: true
    phantom: true
  Label
    id: name
    phantom: true
    anchors.top: parent.top
    anchors.left: image.right
    anchors.right: parent.right
    margin-top: 6
    margin-left: 10
    margin-right: 40
    font: verdana-11px-rounded
    text-align: left
    color: #FFFFFF
  Label
    id: info
    phantom: true
    anchors.top: name.bottom
    anchors.left: image.right
    anchors.right: parent.right
    margin-top: 4
    margin-left: 10
    margin-right: 40
    font: verdana-11px-rounded
    text-align: left
    color: #9A9A9A
  Button
    id: rm
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 12
    margin-right: 6
    size: 20 18
    color: #FF5555
    font: verdana-11px-rounded
]]

local selected = nil   -- registro do icone em edicao (ou nil = criando um novo)
local rebuild
local autoText = ""    -- texto sugerido (nome da macro): troca sozinho enquanto o usuario nao digitar o dele

local function currentMacroName()
    local ok, option = pcall(function() return window.macroList:getCurrentOption() end)
    return (ok and type(option) == "table" and type(option.text) == "string") and option.text or ""
end

local function fillMacroList(include, keep)
    window.macroList:clearOptions()
    for _, label in ipairs(availableSources(include)) do window.macroList:addOption(label) end
    if keep and keep ~= "" then pcall(function() window.macroList:setCurrentOption(keep, true) end) end
end

local function oneLine(text) return (tostring(text or ""):gsub("\n", " ")) end

local function resetForm()
    selected = nil
    autoText = ""
    window.itemId:setText("")
    window.iconText:setText("")
    window.macroList:setEnabled(true)
    window.formTitle:setText("NOVO ICONE")
    window.add:setText("Adicionar icone")
    window.cancel:setVisible(false)
    window.center:setVisible(false)
    fillMacroList(nil, nil)
    showPreview()
end

local function labelOf(record)
    if record.custom then return record.custom.macro end
    local macro = macroOf(record)
    if macro and macro.name ~= "" then return macro.name end
    local text = oneLine(IconHub.textOf(record))
    return text ~= "" and text or record.id
end

local function choose(record)
    selected = record
    local macro = macroOf(record)
    window.formTitle:setText("EDITANDO: " .. labelOf(record))
    window.add:setText("Salvar alteracoes")
    window.cancel:setVisible(true)
    window.center:setVisible(record.widget ~= nil)
    window.itemId:setText(tostring(IconHub.itemOf(record)))
    autoText = ""
    window.iconText:setText(oneLine(IconHub.textOf(record)))
    if record.custom then   -- icone criado aqui: da para trocar a macro
        fillMacroList(sourceLabel(record.custom), sourceLabel(record.custom))
        window.macroList:setEnabled(true)
    else                    -- icone nativo: so imagem e texto
        fillMacroList(macro and macro.name or nil, macro and macro.name or nil)
        window.macroList:setEnabled(false)
    end
    showPreview()
    note("")
    rebuild()
end

local function makeRow(record)
    local widget = setupUI(ROW, rowsPanel)
    local hidden = IconHub.isHidden(record)
    local item = IconHub.itemOf(record)
    pcall(function() widget.image:setItemId(item) end)
    widget.name:setText(labelOf(record))
    local kind = record.custom and "criado aqui" or "nativo"
    local idText = item > 0 and ("ID " .. tostring(item)) or "sem imagem"
    local info = idText .. "  |  " .. kind .. (hidden and "  |  OCULTO" or "")
    local lost = record.custom and not record.widget
    if lost then info = idText .. "  |  macro nao encontrada" end
    widget.info:setText(info)
    widget.info:setColor((hidden or lost) and RED or GRAY)
    widget:setBackgroundColor(record == selected and "#FFFFFF38" or "#FFFFFF12")
    widget.onClick = function() if record.widget then choose(record) end end

    if hidden then   -- icone nativo oculto: um clique mostra de novo
        widget.rm:setText("+")
        widget.rm:setColor(GREEN)
        widget.rm:setTooltip("Mostrar o icone de novo")
        widget.rm.onClick = function()
            IconHub.setHidden(record, false)
            rebuild()
        end
    else
        widget.rm:setTooltip(record.custom and "Remover o icone (clique duas vezes)" or "Ocultar o icone (clique duas vezes; da para mostrar de novo)")
        PanelKit.confirmClick(widget.rm, function()
            if record.custom then
                destroy(record.custom)
                for position, value in ipairs(db.list) do
                    if value == record.custom then table.remove(db.list, position) break end
                end
                note("Icone removido.", GREEN)
            else
                IconHub.setHidden(record, true)
                note("Icone oculto. Use o + na lista para mostrar de novo.", GREEN)
            end
            if selected == record then resetForm() end
            rebuild()
        end)
    end
end

rebuild = function()
    for _, child in ipairs(rowsPanel:getChildren()) do child:destroy() end
    local shown = 0
    for _, record in ipairs(IconHub.list) do
        makeRow(record)
        shown = shown + 1
    end
    for _, entry in ipairs(db.list) do   -- icones criados aqui cuja macro ainda nao existe
        if not IconHub.byId[entry.id] then
            makeRow({ id = entry.id, custom = entry, options = { item = entry.item, text = entry.text } })
            shown = shown + 1
    end
    end
    if shown == 0 then PanelKit.emptyLabel(rowsPanel, "Nenhum icone na tela.") end
end

-- ---------------------------------------------------------------- formulario
window.itemId.onTextChange = function() showPreview() end

window.macroList.onOptionChange = function(widget, text)
    if selected and not selected.custom then return end
    local current = window.iconText:getText()
    if current == "" or current == autoText then
        autoText = parseLabel(text or "")
        window.iconText:setText(autoText)
    end
end

local function readForm()
    local raw = window.itemId:getText():gsub("^%s+", ""):gsub("%s+$", "")
    local item = raw == "" and 0 or tonumber(raw)   -- vazio ou 0 = sem imagem (so texto)
    if not item or item < 0 or (item > 0 and item < 100) then return nil, "ID da imagem invalido (use 0 para so texto)." end
    item = math.floor(item)
    if item > 0 and not unchecked and not isValidItem(item) then return nil, "Esse ID de imagem nao existe no jogo." end
    local text = window.iconText:getText():gsub("^%s+", ""):gsub("%s+$", "")
    return item, text
end

window.add.onClick = function()
    local item, text = readForm()
    if not item then return note(text) end
    if selected then   -- edicao
        local record = selected
        if record.custom then
            local entry = record.custom
            local label = currentMacroName()
            if label == "" then label = sourceLabel(entry) end
            local name, kind = parseLabel(label)
            if text == "" then text = name end
            entry.item, entry.text = item, text
            if label ~= sourceLabel(entry) then   -- trocou a macro/botao: recria o icone
                destroy(entry)
                entry.macro, entry.kind = name, kind
                if not build(entry) then return note("Nao foi possivel criar o icone dessa macro.") end
            else
                IconHub.restyle(record, item, text)
            end
        else
            local over = db.overrides[record.id] or {}
            over.item = item
            if text == "" and item == 0 then text = IconHub.textOf(record) end   -- sem imagem o icone precisa do texto
            if text ~= "" then over.text = text end
            db.overrides[record.id] = over
            IconHub.restyle(record, item, text)
        end
        resetForm()
        rebuild()
        return note("Alteracoes salvas.", GREEN)
    end
    local label = currentMacroName()
    if label == "" then return note("Nao ha macro ou botao disponivel para escolher (todos ja tem icone?).") end
    local name, kind = parseLabel(label)
    if text == "" then text = name end
    local entry = { id = "mi" .. db.next, macro = name, kind = kind, item = item, text = text }
    db.next = db.next + 1
    if not build(entry) then return note("Nao foi possivel criar o icone dessa macro.") end
    db.list[#db.list + 1] = entry
    resetForm()
    rebuild()
    note("Icone criado: " .. name, GREEN)
end

window.center.onClick = function()
    if not (selected and selected.widget) then return end
    IconHub.center(selected)
    note("Icone centralizado na tela (se ele estiver visivel, e so mostrar de novo no +).", GREEN)
end

window.cancel.onClick = function()
    resetForm()
    rebuild()
    note("")
end

local function close()
    browser:hide()
    window:hide()
end
window.closeButton.onClick = close
window.closeX.onClick = close

local function open()
    resetForm()
    rebuild()
    note("")
    window:show()
    window:raise()
    window:focus()
end

if ConfigsParts then
    ConfigsParts.launcher("visual", 25, "ICONES DAS MACROS", function() open() end,
        "Lista os icones da tela: cria icones liga/desliga para qualquer macro do bot (macro, imagem por ID de item e texto), edita ou remove.")
end
