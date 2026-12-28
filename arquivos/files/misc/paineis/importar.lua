-- Importar configuracao de outro personagem (aba User, botao IMPORTAR CONFIG).
-- Copia as configuracoes de outro personagem (desta pasta ou de outra pasta de bot) para ESTE personagem.
-- Antes de copiar, um backup do personagem atual e salvo em storage/backup_<personagem>_<data>.json.
-- Depois de importar, recarregue o bot (para os paineis lerem os dados novos).
setDefaultTab("User")

local accent = corText or "#F072DC"
local RED, GRAY, GREEN = "#FF6B6B", "#9A9A9A", "#7EE08A"

local window = setupUI([[
UIWindow
  size: 380 250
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
    text: ~~ IMPORTAR CONFIGURACAO ~~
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
    margin-top: 10
    margin-left: 14
    margin-right: 14
    height: 44
    font: verdana-11px-rounded
    color: #9A9A9A
    text-wrap: true
    text-align: left

  Label
    id: fromLabel
    anchors.top: hint.bottom
    anchors.left: parent.left
    margin-top: 8
    margin-left: 14
    font: verdana-11px-rounded
    color: #9A9A9A
    text: Importar de:

  ComboBox
    id: source
    anchors.top: fromLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 4
    margin-left: 14
    margin-right: 14
    &menuScroll: true
    &menuHeight: 200
    &menuScrollStep: 100

  BotSwitch
    id: onlySpells
    anchors.top: source.bottom
    anchors.left: parent.left
    margin-top: 10
    margin-left: 14
    width: 250
    height: 20
    text: So jutsus (combo, fugas, manual keys)
    font: verdana-11px-rounded
    image-source:
    background-color: #FFFFFF14
    $on:
      color: #F072DC
    $!on:
      color: #FFFFFF

  Label
    id: status
    anchors.top: onlySpells.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    margin-left: 14
    margin-right: 14
    height: 30
    font: verdana-11px-rounded
    text-wrap: true
    text-align: left
    color: #FF6B6B

  Button
    id: importButton
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    margin-left: 14
    margin-bottom: 12
    width: 120
    height: 22
    font: verdana-11px-rounded
    text: Importar
    color: #7EE08A

  Button
    id: closeButton
    anchors.bottom: parent.bottom
    anchors.right: parent.right
    margin-right: 14
    margin-bottom: 12
    width: 100
    height: 22
    font: verdana-11px-rounded
    text: Fechar
]], g_ui.getRootWidget())
window:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, false) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end

window:breakAnchors()
do
    local ok, rootWidth, rootHeight = pcall(function()
        local root = g_ui.getRootWidget()
        return root:getWidth(), root:getHeight()
    end)
    if ok and type(rootWidth) == "number" and type(rootHeight) == "number" then
        window:setPosition({ x = math.max(0, math.floor((rootWidth - 380) / 2)), y = math.max(0, math.floor((rootHeight - 250) / 2)) })
    else
        window:setPosition({ x = 250, y = 150 })
    end
end

local sources = {} -- texto da lista -> personagem
local onlySpells = false

local function note(text, color)
    window.status:setText(text or "")
    window.status:setColor(color or RED)
end

local function fill()
    window.source:clearOptions()
    sources = {}
    for _, entry in ipairs(Bot.listCharacters()) do
        if entry.arquivo ~= Bot.file then
            local label = entry.nome .. (entry.atual and "" or ("   [" .. entry.pasta .. "]"))
            sources[label] = entry
            window.source:addOption(label)
        end
    end
end

local function open()
    fill()
    window.hint:setText("Copia as configuracoes de outro personagem para " .. tostring(Bot.characterName)
        .. ". Um backup do que voce tem agora e guardado antes. Depois de importar, recarregue o bot.")
    local count = 0
    for _ in pairs(sources) do count = count + 1 end
    if count == 0 then
        note("Nenhum outro personagem encontrado ainda. Eles aparecem depois que entrarem no jogo com o bot atualizado.", GRAY)
    else
        note("")
    end
    window.onlySpells:setOn(onlySpells)
    window:show()
    window:raise()
    window:focus()
end

local function close()
    window:hide()
end

window.onlySpells.onClick = function()
    onlySpells = not onlySpells
    window.onlySpells:setOn(onlySpells)
end

window.importButton.onClick = function()
    local option = window.source:getCurrentOption()
    local entry = option and sources[option.text]
    if not entry then return note("Escolha o personagem de origem.") end
    local ok, result = Bot.importFrom(entry.arquivo, onlySpells)
    if not ok then return note("Nao importou: " .. tostring(result)) end
    note("Pronto: " .. result .. " grupo(s) copiado(s) de " .. entry.nome .. ". Recarregue o bot.", GREEN)
end

window.closeButton.onClick = close
window.closeX.onClick = close

-- botao fixo na borda de baixo da aba User (fora da lista de botoes). Fica dentro do painel da propria aba
-- (pai do conteudo): aparece e some junto com ela. Nao pode ser filho do botPanel (ver configs.lua).
local userContent = panel
local importButton = setupUI([[
BotButton
  id: designImportButton
  anchors.bottom: parent.bottom
  anchors.left: parent.left
  anchors.right: parent.right
  margin-left: 3
  margin-right: 11
  margin-bottom: 3
  height: 20
  text: IMPORTAR CONFIG
  font: verdana-11px-rounded
  color: ]] .. (corText or "#F072DC") .. [[

]], userContent:getParent())
importButton.onClick = open
if DesignDarken then DesignDarken(importButton) end   -- mesmo fundo (preto translucido) dos outros botoes
userContent:setMarginBottom(5 + 28)   -- a lista de botoes da aba reserva o espaco do botao embaixo
