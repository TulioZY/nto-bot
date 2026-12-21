-- Painel unico "Automacoes" (aba Macros): reune os botoes dos paineis de automacao em uma janela so.
-- Fica de fora: Fila diaria. Os botoes originais continuam existindo (escondidos) e a janela chama o mesmo clique deles,
-- entao cada painel funciona exatamente como antes. Este arquivo precisa carregar ANTES dos arquivos que criam os botoes.
setDefaultTab("Macros")

local accent = corText or "#F072DC"
local ORDER = {
    "AUTO HAGOROMO", "AUTO DUNGEONS", "BATTLE PASS TASKS", "AUTO TASK ZOLTAN",
    "AUTO SELAR BIJUU",
}
local WANTED = {}
for index, name in ipairs(ORDER) do WANTED[name] = index end

local captured = {}   -- nome -> { button = botao original (escondido), click = funcao do clique }
local hubButton = nil
local window = nil
local rows = {}

local ROW_HEIGHT, ROW_GAP, PAD = 24, 4, 10

local function ensureWindow()
    if window then return end
    window = setupUI([[
UIWindow
  size: 230 100
  padding: 10
  background-color: #000000CC
  draggable: true
  focusable: true
  anchors.top: parent.top
  anchors.left: parent.left
  layout:
    type: verticalBox
    spacing: 4

  Label
    id: header
    height: 16
    text-align: center
    font: verdana-11px-rounded
    text: ~~ AUTO HUB ~~
    color: ]] .. accent .. [[

]], g_ui.getRootWidget())
    window:breakAnchors()
    window:setPosition(storage.automacoesPos or { x = 140, y = 170 })
    window:hide()
    window.onDragLeave = function(widget)
        storage.automacoesPos = widget:getPosition()
        return true
    end
end

local function mirrorColors()
    for _, row in ipairs(rows) do
        local item = captured[row.name]
        if item then
            pcall(function() row.widget:setColor(item.button:getColor()) end)
        end
    end
end

local function build()
    ensureWindow()
    for _, row in ipairs(rows) do pcall(function() row.widget:destroy() end) end
    rows = {}
    local count = 0
    for _, name in ipairs(ORDER) do
        local item = captured[name]
        if item then
            local widget = setupUI("Button\n  height: " .. ROW_HEIGHT .. "\n  font: verdana-11px-rounded\n  text: " .. name .. "\n", window)
            widget.onClick = function()
                window:hide()
                local ok, err = pcall(item.click)
                if not ok then warn("[Auto Hub] erro ao abrir " .. name .. ": " .. tostring(err)) end
            end
            rows[#rows + 1] = { name = name, widget = widget }
            count = count + 1
        end
    end
    local closeButton = setupUI("Button\n  height: " .. ROW_HEIGHT .. "\n  font: verdana-11px-rounded\n  text: Fechar\n", window)
    closeButton.onClick = function() window:hide() end
    rows[#rows + 1] = { name = "", widget = closeButton }
    window:setHeight(PAD * 2 + 16 + (count + 1) * (ROW_HEIGHT + ROW_GAP))
    mirrorColors()
end

local function openHub()
    if window and window:isVisible() then window:hide() return end
    build()
    window:show()
    window:raise()
    window:focus()
end

-- o botao do painel unico nasce na posicao do primeiro botao capturado
local function ensureHubButton()
    if hubButton then return end
    hubButton = UI.Button("AUTO HUB", openHub)
    pcall(function() hubButton:setColor(accent) end)
    pcall(function() hubButton:setHeight(25) end)   -- mesma altura do botao EXTRA MACROS
    UI.Separator()   -- vira o espaco entre grupos (o design troca a linha por um espaco)
end

-- captura os botoes dos paineis de automacao quando eles sao criados (so por nome e so sem pai explicito)
UI.buttonSemAutomacoes = UI.buttonSemAutomacoes or UI.Button   -- se o bot recarregar, nao empilha dois capturadores
local originalButton = UI.buttonSemAutomacoes
UI.Button = function(text, callback, parent, ...)
    local button = originalButton(text, callback, parent, ...)
    local order = parent == nil and WANTED[text]
    if order and not captured[text] then
        captured[text] = { button = button, click = callback or function() end }
        ensureHubButton()
        pcall(function() button:hide() end)
        pcall(function() button:setVisible(false) end)
        pcall(function() button:setHeight(0) end)
        pcall(function() button:setMarginTop(0) end)
        pcall(function() button:setMarginBottom(0) end)
        if window and window:isVisible() then build() end
    end
    return button
end

-- cores que os botoes originais mudam (ex.: Auto Selar Bijuu liga/desliga) aparecem tambem na janela
macro(500, function()
    if window and window:isVisible() then mirrorColors() end
end)
