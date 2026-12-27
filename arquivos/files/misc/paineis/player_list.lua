-- Player List (novo visual). Abre pelo mesmo botao "Player List" da aba Macros.
-- Usa os MESMOS dados do painel antigo (storage.playerList.friendList: lista de nomes) e limpa o cache de amigos
-- (CachedFriends) a cada mudanca, como o antigo. A janela antiga continua em finndev/playerlist.lua, so fica escondida.
if not (storage and type(storage.playerList) == "table" and type(storage.playerList.friendList) == "table") then return end

-- acha a janela antiga (criada em finndev/playerlist.lua) para trocar a abertura dela por esta
local legacy
for _, child in ipairs(g_ui.getRootWidget():getChildren()) do
    local ok, style = pcall(function() return child:getStyleName() end)
    if ok and style == "PlayerListWindow" then legacy = child break end
end
if not legacy then return end
legacy:hide()

local accent = corText or "#F072DC"
local RED, GRAY, WHITE, GREEN = "#FF6B6B", "#9A9A9A", "#FFFFFF", "#7EE08A"

local window = setupUI([[
UIWindow
  size: 460 560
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
    text: ~~ PLAYER LIST ~~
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
    id: info
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    margin-left: 14
    margin-right: 14
    height: 56
    text-wrap: true
    font: verdana-11px-rounded
    color: #9A9A9A
    text: Jogadores desta lista que aparecerem na tela recebem o convite de PT automaticamente (macro Invita PT ligada). Quem voce convidar para uma PT entra na lista sozinho (caixa abaixo).

  CheckBox
    id: autoAdd
    anchors.top: info.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 4
    margin-left: 14
    margin-right: 14
    text: Adicionar automaticamente quem eu convidar para PT
    font: verdana-11px-rounded

  Label
    id: filterLabel
    anchors.top: autoAdd.bottom
    anchors.left: parent.left
    margin-top: 12
    margin-left: 14
    font: verdana-11px-rounded
    color: #9A9A9A
    text: Filtrar:
  TextEdit
    id: filter
    anchors.top: autoAdd.bottom
    anchors.left: parent.left
    anchors.right: sortButton.left
    margin-top: 10
    margin-left: 62
    margin-right: 8
    height: 20
  Button
    id: sortButton
    text: Ordenar A-Z
    anchors.top: autoAdd.bottom
    anchors.right: parent.right
    margin-top: 10
    margin-right: 14
    width: 100
    height: 20
    font: verdana-11px-rounded

  Label
    id: count
    anchors.top: filter.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    margin-left: 14
    margin-right: 14
    height: 16
    font: verdana-11px-rounded
    color: #9A9A9A

  ScrollablePanel
    id: listScroll
    anchors.top: count.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: addLabel.top
    margin-top: 6
    margin-left: 14
    margin-right: 30
    margin-bottom: 8
    vertical-scrollbar: listBar
    Panel
      id: rows
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        spacing: 2
        fit-children: true

  VerticalScrollBar
    id: listBar
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.right: parent.right
    margin-right: 14
    step: 14
    pixels-scroll: true

  Label
    id: addLabel
    anchors.left: parent.left
    anchors.bottom: addInput.top
    margin-left: 14
    margin-bottom: 4
    font: verdana-11px-rounded
    color: #9A9A9A
    text: Adicionar (varios nomes separados por virgula)

  TextEdit
    id: addInput
    anchors.left: parent.left
    anchors.right: addButton.left
    anchors.bottom: separator.top
    margin-left: 14
    margin-right: 8
    margin-bottom: 10
    height: 22

  Button
    id: addButton
    text: Adicionar
    anchors.right: parent.right
    anchors.bottom: separator.top
    margin-right: 14
    margin-bottom: 10
    width: 100
    height: 22
    color: #7EE08A
    font: verdana-11px-rounded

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
    minimum: 400
    maximum: 900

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

-- tamanho: arraste a borda de baixo (minimo 330); altura lembrada entre sessoes
local MIN_HEIGHT, MAX_HEIGHT = 400, 900
storage.playerListPanel = storage.playerListPanel or {}
local panelConfig = storage.playerListPanel
window:breakAnchors()
do
    local ok, rootWidth, rootHeight = pcall(function()
        local root = g_ui.getRootWidget()
        return root:getWidth(), root:getHeight()
    end)
    local height = math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, tonumber(panelConfig.height) or 560))
    window:setHeight(height)
    if ok and type(rootWidth) == "number" and type(rootHeight) == "number" then
        window:setPosition({ x = math.max(0, math.floor((rootWidth - 460) / 2)), y = math.max(0, math.floor((rootHeight - height) / 2)) })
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
local F = {}
for _, id in ipairs({ "filter", "autoAdd", "sortButton", "count", "rows", "addInput", "addButton", "closeButton", "closeX" }) do F[id] = child(id) end

local ROW = [[
UIWidget
  height: 26
  background-color: #FFFFFF12
  Label
    id: name
    phantom: true
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: copy.left
    margin-left: 8
    margin-right: 6
    font: verdana-11px-rounded
    text-align: left
    color: #FFFFFF
  Button
    id: rm
    text: X
    anchors.verticalCenter: parent.verticalCenter
    anchors.right: parent.right
    margin-right: 4
    size: 22 20
    color: #FF5555
    font: verdana-11px-rounded
  Button
    id: copy
    text: Copiar
    anchors.verticalCenter: parent.verticalCenter
    anchors.right: rm.left
    margin-right: 3
    size: 54 20
    font: verdana-11px-rounded
]]

-- ---------------------------------------------------------------- dados
local function names() return storage.playerList.friendList end
local function clearCache() CachedFriends = {} end
local function trim(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local rows = {}
local build

local function note(text, color)
    F.count:setText(text)
    F.count:setColor(color or GRAY)
end

local function updateCount(shown)
    local total = #names()
    note(shown == total and (total .. " jogador(es)") or (shown .. " de " .. total .. " jogador(es)"))
end

local function removeName(name)
    local list = names()
    for position, value in ipairs(list) do
        if value == name then table.remove(list, position) break end
    end
    clearCache()
    build()
end

build = function()
    for _, widget in ipairs(F.rows:getChildren()) do widget:destroy() end
    rows = {}
    local filter = trim(F.filter:getText()):lower()
    local shown = 0
    for _, name in ipairs(names()) do
        if filter == "" or name:lower():find(filter, 1, true) then
            shown = shown + 1
            local widget = setupUI(ROW, F.rows)
            local label = widget:recursiveGetChildById("name")
            label:setText(name)
            local armed = 0
            local remove = widget:recursiveGetChildById("rm")
            remove.onClick = function()
                if now - armed > 3000 then
                    armed = now
                    remove:setText("?")
                    schedule(3100, function() pcall(function() remove:setText("X") end) end)
                    return
                end
                removeName(name)
            end
            remove:setTooltip("Remover da lista (clique duas vezes)")
            widget:recursiveGetChildById("copy").onClick = function()
                local ok = pcall(function() g_window.setClipboardText(name) end)
                note(ok and ("Nome copiado: " .. name) or "Nao foi possivel copiar.", ok and GREEN or RED)
            end
            widget:recursiveGetChildById("copy"):setTooltip("Copia o nome para a area de transferencia")
            rows[#rows + 1] = { widget = widget, label = label, name = name }
        end
    end
    updateCount(shown)
end

F.filter.onTextChange = function() build() end

F.sortButton.onClick = function()
    table.sort(names(), function(a, b) return a:lower() < b:lower() end)
    clearCache()
    build()
end

local function addNames()
    local text = F.addInput:getText()
    local list = names()
    local added = 0
    for part in (text .. ","):gmatch("([^,;\n]*)[,;\n]") do
        local name = trim(part)
        if name ~= "" then
            local exists = false
            for _, value in ipairs(list) do if value:lower() == name:lower() then exists = true break end end
            if not exists then
                list[#list + 1] = name
                added = added + 1
            end
        end
    end
    if added == 0 then
        note(trim(text) == "" and "Digite um nome para adicionar." or "Esse nome ja esta na lista.", RED)
        return
    end
    F.addInput:setText("")
    clearCache()
    build()
    note(added .. " nome(s) adicionado(s).", GREEN)
end

F.addButton.onClick = addNames
F.addInput.onKeyPress = function(widget, keyCode)
    if keyCode == 5 then addNames() return true end   -- Enter
    return false
end

-- caixa "adicionar automaticamente": vem marcada por padrao
if panelConfig.autoAdd == nil then panelConfig.autoAdd = true end
F.autoAdd:setChecked(panelConfig.autoAdd == true)
F.autoAdd.onCheckChange = function(widget, checked) panelConfig.autoAdd = checked == true end
pcall(function() F.autoAdd:setTooltip("Marcada: todo jogador que voce convidar para uma PT (pelo cliente ou pela macro Invita PT) entra nesta lista.") end)

local function close()
    rememberHeight()
    window:hide()
end
F.closeButton.onClick = close
F.closeX.onClick = close

local function open()
    build()
    window:show()
    window:raise()
    window:focus()
end

-- o botao "Player List" da aba Macros chama show() na janela antiga: troca por esta
function legacy:show() open() end

-- ---------------------------------------------------------------- convites de PT
-- PlayerListAuto.add(nome): usado pela macro Invita PT (user_macros.lua) e pela varredura abaixo.
-- Aprende quem voce convidou: o jogador convidado fica com o escudo branco/azul (ShieldWhiteBlue = 2) ate aceitar. A varredura
-- so roda quando o proprio escudo mostra convite pendente ou PT como lider (0 = nada a fazer) e a cada 1,5 s.
-- Convite aceito na hora: o escudo branco/azul dura menos que a varredura, entao tambem entram os membros da PT (voce lider).
PlayerListAuto = PlayerListAuto or {}
function PlayerListAuto.add(name)
    if panelConfig.autoAdd ~= true or type(name) ~= "string" or trim(name) == "" then return false end
    name = trim(name)
    local list = names()
    for _, value in ipairs(list) do
        if value:lower() == name:lower() then return false end
    end
    list[#list + 1] = name
    clearCache()
    if window:isVisible() then build() end
    return true
end

macro(1500, function()
    if panelConfig.autoAdd ~= true then return end
    local mine = player:getShield()
    if mine == 0 or mine % 2 ~= 0 then return end   -- sem convite pendente / ou so membro de uma PT
    local leader = mine >= 4   -- escudo amarelo: voce e o lider; so o lider convida, entao os membros foram convidados por voce
    for _, creature in ipairs(getSpectators()) do
        if creature:isPlayer() and not creature:isLocalPlayer()
            and (creature:getShield() == 2 or (leader and creature:isPartyMember())) then
            PlayerListAuto.add(creature:getName())
        end
    end
end)
