-- Painel CONFIGS: reune as configuracoes que a pessoa faz uma vez e deixa la.
--   Locomocao: Auto Escadas (tecla, IDs de escadas e portas, IDs excluidos)
--   Itens: categorias de loot e bags de loot, abrir bolsa ao logar, limpar bags (bag de destino e itens guardados)
-- Cada arquivo registra seus widgets com ConfigsParts.add(aba, ordem, widget) (ver loader.lua); este arquivo carrega
-- por ultimo, move os widgets para as abas da janela e cria o botao CONFIGS no fim da aba Main.
local accent = corText or "#F072DC"

local TABS = {
    { id = "loco", label = "MOVIMENTO", tip = "Configuracoes de movimento: Auto Escadas (tecla, IDs de escadas e portas, IDs excluidos)." },
    { id = "itens", label = "ITENS", tip = "Loot por categorias, bags de loot, abrir bolsa ao logar e limpar bags." },
    { id = "jutsus", label = "JUTSUS", tip = "Atalhos para os paineis de jutsus (combo, fugas, keys, buffs, time spell, summons), stack shift e hotkeys." },
    { id = "visual", label = "VISUAL", tip = "Aparencia do bot: design, efeito do sense, icones das macros e barra do alvo." },
}

-- titulos de secao dentro das abas (ordem = posicao entre as partes registradas)
local SECTIONS = {
    { tab = "loco", order = 5, text = "~~ AUTO ESCADAS ~~" },
    { tab = "itens", order = 5, text = "~~ CATEGORIAS DE LOOT ~~" },
    { tab = "visual", order = 30, text = "Barra do alvo: segure Ctrl e arraste para mover." },
}

local MIN_HEIGHT, MAX_HEIGHT = 200, 1400

local window = setupUI([[
UIWindow
  size: 430 380
  padding: 10
  background-color: #000000CC
  draggable: true
  focusable: true
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    font: verdana-11px-rounded
    text: ~~ CONFIGS ~~
    color: ]] .. accent .. [[


  Panel
    id: tabs
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 4
    height: 22

    BotSwitch
      id: tabloco
      anchors.top: parent.top
      anchors.left: parent.left
      width: 98
      height: 22
      text: MOVIMENTO
      text-align: center
      font: verdana-11px-rounded
      image-source:
      background-color: #00000066
      $on:
        color: ]] .. accent .. [[

      $!on:
        color: #FFFFFF

    BotSwitch
      id: tabitens
      anchors.top: parent.top
      anchors.left: prev.right
      margin-left: 4
      width: 98
      height: 22
      text: ITENS
      text-align: center
      font: verdana-11px-rounded
      image-source:
      background-color: #00000066
      $on:
        color: ]] .. accent .. [[

      $!on:
        color: #FFFFFF

    BotSwitch
      id: tabjutsus
      anchors.top: parent.top
      anchors.left: prev.right
      margin-left: 4
      width: 98
      height: 22
      text: JUTSUS
      text-align: center
      font: verdana-11px-rounded
      image-source:
      background-color: #00000066
      $on:
        color: ]] .. accent .. [[

      $!on:
        color: #FFFFFF

    BotSwitch
      id: tabvisual
      anchors.top: parent.top
      anchors.left: prev.right
      margin-left: 4
      width: 98
      height: 22
      text: VISUAL
      text-align: center
      font: verdana-11px-rounded
      image-source:
      background-color: #00000066
      $on:
        color: ]] .. accent .. [[

      $!on:
        color: #FFFFFF

  ScrollablePanel
    id: scroll
    anchors.top: tabs.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: closeButton.top
    margin-top: 6
    margin-right: 18
    margin-bottom: 6
    vertical-scrollbar: scrollBar
    layout:
      type: verticalBox

    Panel
      id: loco
      height: 10
      layout:
        type: verticalBox

    Panel
      id: itens
      height: 10
      layout:
        type: verticalBox

    Panel
      id: jutsus
      height: 10
      layout:
        type: verticalBox

    Panel
      id: visual
      height: 10
      layout:
        type: verticalBox

  VerticalScrollBar
    id: scrollBar
    anchors.top: scroll.top
    anchors.bottom: scroll.bottom
    anchors.left: scroll.right
    margin-left: 2
    step: 14
    pixels-scroll: true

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
    minimum: 200
    maximum: 1400

  Button
    id: closeButton
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 10
    width: 80
    height: 22
    text: Fechar
    font: verdana-11px-rounded
]], g_ui.getRootWidget())
window:breakAnchors()
window:setPosition(storage.configsPos or { x = 110, y = 100 })
window:setHeight(math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, tonumber(storage.configsHeight) or 380)))   -- altura escolhida arrastando a borda de baixo
window:hide()
window.onDragLeave = function(widget)
    storage.configsPos = widget:getPosition()
    return true
end
window.onVisibilityChange = function(self, visible)
    if not visible then   -- fechou: guarda a altura escolhida
        local height = self:getHeight()
        if type(height) == "number" and height ~= storage.configsHeight then storage.configsHeight = height end
    end
end
window.closeButton.onClick = function() window:hide() end

local panels = {}
local tabButtons = {}
for _, tab in ipairs(TABS) do
    panels[tab.id] = window:recursiveGetChildById(tab.id)
    tabButtons[tab.id] = window:recursiveGetChildById("tab" .. tab.id)   -- os botoes ficam dentro do painel "tabs"
end

-- partes registradas pelos outros arquivos + titulos de secao (ordem = posicao dentro da aba)
local parts = ConfigsParts and ConfigsParts.items or {}
for _, section in ipairs(SECTIONS) do
    parts[#parts + 1] = { tab = section.tab, order = section.order, text = section.text, section = true, seq = -1 }
end
table.sort(parts, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.seq < b.seq
end)

-- cada item entra na aba dele na ordem: widget registrado (movido), titulo de secao ou atalho (botao que abre um painel
-- ja existente; o CONFIGS fecha ao abrir para nao cobrir o painel)
for _, part in ipairs(parts) do
    local target = panels[part.tab]
    if target then
        if part.section then
            local label = setupUI("Label\n  height: 16\n  margin-top: 6\n  text-align: center\n  font: verdana-11px-rounded\n  color: " .. accent .. "\n", target)
            label:setText(part.text)
        elseif part.launcher then
            local launch = setupUI("BotButton\n  height: 22\n  margin-top: 3\n  text: " .. part.text .. "\n  font: verdana-11px-rounded\n  color: #FFFFFF\n  image-source:\n  background-color: #00000066\n", target)
            launch.onClick = function()
                window:hide()
                local ok, err = pcall(part.fn)
                if not ok then warn("[Configs] erro ao abrir " .. part.text .. ": " .. tostring(err)) end
            end
            if part.tip then pcall(function() launch:setTooltip(part.tip) end) end
        elseif part.widget then
            local ok, err = pcall(function() part.widget:setParent(target) end)
            if not ok then warn("[Configs] nao foi possivel mover um item para a aba " .. tostring(part.tab) .. ": " .. tostring(err)) end
        end
    end
end

-- altura da aba = soma dos itens visiveis
local function contentHeight(widget)
    local total = 0
    for _, child in ipairs(widget:getChildren() or {}) do
        if child:isExplicitlyVisible() then
            total = total + child:getHeight() + (child:getMarginTop() or 0) + (child:getMarginBottom() or 0)
        end
    end
    return total
end

local current = "loco"

-- altura do painel da aba = soma dos itens (a rolagem da janela cuida do que passa da altura escolhida)
local function fit()
    panels[current]:setHeight(contentHeight(panels[current]) + 4)
end

local function showTab(tab)
    current = tab
    for id, widget in pairs(panels) do
        widget:setVisible(id == tab)
        tabButtons[id]:setOn(id == tab)
    end
    fit()
end

for _, tab in ipairs(TABS) do
    local button = tabButtons[tab.id]
    button.onClick = function() showTab(tab.id) end
    pcall(function() button:setTooltip(tab.tip) end)
end
pcall(function() window.closeButton:setTooltip("Fecha o painel (tudo e salvo na hora).") end)

ConfigsHub = {
    open = function(tab)
        if tab and panels[tab] then showTab(tab) else showTab(current) end
        window:show()
        window:raise()
        window:focus()
    end,
    refresh = fit,   -- chamado quando o conteudo de uma aba muda de tamanho (ex.: categorias de loot)
}
showTab("loco")

-- botao CONFIGS: fixo na borda de baixo da aba Main (fora da lista de botoes; acompanha o tamanho do bot).
-- Fica DENTRO do painel da propria aba Main (pai do mainTab). Nao pode ser filho do botPanel: o TabBar usa o ultimo
-- filho do botPanel para saber qual aba esta aberta (uitabbar.lua: selectTab) e um botao ali empilha as abas.
-- Mesmo estilo dos outros botoes da Main (ex.: AUTO JUMP): sem imagem de botao (image-source vazio), fonte do bot.
local mainPanel = mainTab:getParent()
local button = setupUI([[
BotButton
  id: designConfigsButton
  anchors.bottom: parent.bottom
  anchors.left: parent.left
  anchors.right: parent.right
  margin-left: 3
  margin-right: 11
  margin-bottom: 3
  height: 20
  text: CONFIGS
  font: verdana-11px-rounded
  color: #FFFFFF
  image-source:
]], mainPanel)
button.onClick = function()
    if window:isVisible() then window:hide() return end
    ConfigsHub.open()
end
pcall(function() button:setTooltip("Configuracoes que voce faz uma vez e deixa la: locomocao e itens.") end)

-- a lista de botoes da Main reserva o espaco do botao embaixo
mainTab:setMarginBottom(5 + 28)

-- so aparece com a aba Main selecionada: o TabBar avisa a cada troca de aba (sem macro)
local tabBar = modules.game_bot.contentsPanel.botTabs
local previousTabChange = tabBar.onTabChange
tabBar.onTabChange = function(bar, tab)
    button:setVisible(tab == bar.tabs[1])
    if type(previousTabChange) == "function" then return previousTabChange(bar, tab) end
end
button:setVisible(tabBar:getCurrentTab() == tabBar.tabs[1])
