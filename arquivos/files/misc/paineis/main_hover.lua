-- Botoes da aba MAIN: (1) ao passar o mouse, um brilho suave cresce de leve atras do botao e some ao sair;
-- (2) todos os botoes ficam parados ao clicar (o estilo 'pressed' do cliente deslocava o texto de alguns).
-- O BOTAO em si nao muda de tamanho nem de posicao (isso fazia o cliente disparar sair/entrar do mouse e o botao
-- "piscar"): quem cresce e um retangulo de brilho separado, que ignora o mouse (phantom).
-- Para desligar: apagar este arquivo. Nao troca fonte nem cor do texto e nao altera nenhuma funcao dos botoes.
local GROW_W = 8          -- px a mais na largura do brilho (total) no maximo
local GROW_H = 4          -- px a mais na altura do brilho (total) no maximo
local GLOW = 30           -- opacidade maxima do brilho (0-255, branco)
local EASE = 0.30         -- 0-1: quanto da distancia ate o alvo anda por passo (maior = mais rapido)
local STEP_MS = 20        -- passo da animacao

local contents = modules.game_bot and modules.game_bot.contentsPanel
if not (contents and contents.botTabs and contents.botTabs.tabs) then return end

local mainPanel
for _, tab in pairs(contents.botTabs.tabs) do
    local ok, text = pcall(function() return tostring(tab:getText()):gsub("^%s+", ""):gsub("%s+$", ""):lower() end)
    if ok and text == "main" then mainPanel = tab.tabPanel end
end
if not mainPanel then return end

local active = {}    -- estados em animacao (chave = o proprio estado: o cliente pode devolver outro objeto Lua do widget)

local function isTarget(widget)
    local style = tostring(widget:getStyleName())
    if style:find("TextEdit", 1, true) or style:find("ComboBox", 1, true) or style:find("ScrollBar", 1, true)
        or style:find("TextList", 1, true) or style:find("CheckBox", 1, true) then return false end
    return style:find("Button", 1, true) ~= nil or style:find("Switch", 1, true) ~= nil
end

-- Botao parado ao clicar: o estilo "pressed" do cliente desloca o texto (e alguns botoes mexem nas margens).
-- Guardamos o natural e voltamos a ele toda vez que o estilo do botao for reaplicado.
local function freeze(widget)
    local gotOffset, offset = pcall(function() return widget:getTextOffset() end)
    local natural = {
        ox = (gotOffset and type(offset) == "table" and offset.x) or 0,
        oy = (gotOffset and type(offset) == "table" and offset.y) or 0,
        mt = widget:getMarginTop(), mb = widget:getMarginBottom(),
    }
    local previousStyle = widget.onStyleApply
    widget.onStyleApply = function(self, ...)
        pcall(function()
            widget:setTextOffset({ x = natural.ox, y = natural.oy })
            if widget:getMarginTop() ~= natural.mt then widget:setMarginTop(natural.mt) end
            if widget:getMarginBottom() ~= natural.mb then widget:setMarginBottom(natural.mb) end
        end)
        if previousStyle then return previousStyle(self, ...) end
    end
end

local function attach(widget)
    local w, h = widget:getWidth(), widget:getHeight()
    if type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return end
    local glow = setupUI("UIWidget\n  id: designHoverGlow\n  anchors.centerIn: parent\n  phantom: true\n  size: "
        .. w .. " " .. h .. "\n  background-color: #FFFFFF00\n", widget)
    if not glow then return end
    widget.hoverAttached = true       -- marca no proprio widget: nao liga duas vezes
    pcall(freeze, widget)
    local state = { progress = 0, target = 0, glow = glow, w = w, h = h }
    local previous = widget.onHoverChange
    widget.onHoverChange = function(self, hovered)
        -- tamanho natural do botao (pode mudar se o bot for redimensionado): atualiza em repouso
        if hovered and state.progress < 0.05 then
            local nw, nh = widget:getWidth(), widget:getHeight()
            if type(nw) == "number" and nw > 0 then state.w = nw end
            if type(nh) == "number" and nh > 0 then state.h = nh end
        end
        state.target = hovered and 1 or 0
        active[state] = true
        if previous then return previous(self, hovered) end
    end
end

local function scan(widget, depth)
    if not widget or depth > 8 then return end
    for _, child in ipairs(widget:getChildren() or {}) do
        local id = tostring(child:getId())
        if id ~= "designHoverGlow" then
            if isTarget(child) and not child.hoverAttached then attach(child) end
            scan(child, depth + 1)
        end
    end
end
scan(mainPanel, 0)

macro(STEP_MS, function()
    for state in pairs(active) do
        local ok = pcall(function()
            state.progress = state.progress + (state.target - state.progress) * EASE
            if math.abs(state.target - state.progress) < 0.02 then state.progress = state.target end
            local p = state.progress
            state.glow:setWidth(math.floor(state.w + GROW_W * p + 0.5))
            state.glow:setHeight(math.floor(state.h + GROW_H * p + 0.5))
            state.glow:setBackgroundColor(string.format("#FFFFFF%02X", math.floor(GLOW * p + 0.5)))
        end)
        if not ok or (state.target == 0 and state.progress == 0) then active[state] = nil end
    end
end)

-- botoes criados depois (por outros arquivos) tambem entram
macro(5000, function() pcall(scan, mainPanel, 0) end)
