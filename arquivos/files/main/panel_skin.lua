-- Fundo dos paineis do bot (Fugas, Combo, Keys, Buffs, Time Spell, Sense, Registro de morte, Combo Lab, Player List...).
-- Carrega primeiro (nome com B). Cada painel chama BotPanelSkin.register(janela, opacidade_padrao_em_%).
-- Tambem faz cada painel registrado lembrar onde o usuario o deixou (storage.panelPos, por titulo do painel):
-- abre no mesmo lugar, inclusive depois de reiniciar o bot.
-- A opacidade unica fica em storage.botDesign.panelOpacity (DESIGN DO BOT > Mais ajustes); sem valor, cada painel
-- usa o seu padrao. Funciona sozinho: se este arquivo faltar, os paineis seguem com o fundo de sempre.
BotPanelSkin = BotPanelSkin or {}

local registered = {}

-- ---------------------------------------------------------------- posicao dos paineis
-- A posicao so e salva depois que o painel foi aberto uma vez (e a posicao lembrada ja foi aplicada), para um painel
-- recem-centralizado pelo proprio arquivo nunca sobrescrever o que o usuario escolheu. Posicao fora da tela e ignorada.
local function titleOf(window)
    local function scan(widget, depth)
        for _, child in ipairs(widget:getChildren() or {}) do
            local ok, text = pcall(function() return child:getText() end)
            if ok and type(text) == "string" and text:find("^~~") then return text end
            if depth < 2 then
                local found = scan(child, depth + 1)
                if found then return found end
            end
        end
        return nil
    end
    local ok, text = pcall(scan, window, 0)
    if not ok or not text then return nil end
    text = text:gsub("[~%s]+", " ")
    text = text:gsub("^%s+", "")
    text = text:gsub("%s+$", "")
    return text ~= "" and text or nil
end

local function onScreen(pos)
    if type(pos) ~= "table" or type(pos.x) ~= "number" or type(pos.y) ~= "number" then return false end
    local ok, width, height = pcall(function()
        local root = g_ui.getRootWidget()
        return root:getWidth(), root:getHeight()
    end)
    if not ok or type(width) ~= "number" then return true end
    return pos.x >= 0 and pos.y >= 0 and pos.x <= width - 80 and pos.y <= height - 40
end

local function restore(item)
    local saved = storage.panelPos and storage.panelPos[item.key]
    if not saved or not onScreen(saved) then return end
    pcall(function()
        item.window:breakAnchors()
        item.window:setPosition({ x = saved.x, y = saved.y })
    end)
end

local tracked = {}

local function track(window, explicitKey)
    local key = explicitKey or titleOf(window)
    if not key then return end
    local base, copy = key, 1
    while tracked[key] do copy = copy + 1 key = base .. " #" .. copy end
    local item = { window = window, key = key, armed = false }
    tracked[key] = item
    restore(item)
    local previous = window.onVisibilityChange
    window.onVisibilityChange = function(self, visible)
        if visible then
            restore(item)
            item.armed = true
        end
        if previous then return previous(self, visible) end
    end
end

-- para janelas sem o fundo do bot que tambem devem lembrar a posicao
function BotPanelSkin.remember(window, key)
    if window then track(window, key) end
end

macro(1000, function()
    for _, item in pairs(tracked) do
        if item.armed then
            pcall(function()
                if not item.window:isVisible() then return end
                local x, y = item.window:getX(), item.window:getY()
                storage.panelPos = storage.panelPos or {}
                local saved = storage.panelPos[item.key]
                if type(x) == "number" and type(y) == "number" and (not saved or saved.x ~= x or saved.y ~= y) then
                    storage.panelPos[item.key] = { x = x, y = y }
                end
            end)
        end
    end
end)

local function chosen()
    local ok, value = pcall(function() return storage.botDesign and tonumber(storage.botDesign.panelOpacity) end)
    if ok and value then return math.max(0, math.min(100, value)) end
    return nil
end

-- cor de fundo (preto) para uma opacidade em %
function BotPanelSkin.color(percent)
    return string.format("#000000%02X", math.floor(255 * math.max(0, math.min(100, percent)) / 100 + 0.5))
end

-- A borda de redimensionar (8 px na base) vai para TRAS dos outros widgets: botoes que ficam perto da borda de baixo
-- (Fechar, Zerar...) ficam por cima e recebem o clique; a borda so pega o que sobra livre.
local BORDER_IDS = { "bottomResizeBorder", "botGripBorder", "designResizeBorder" }

local function borderToBack(window)
    pcall(function()
        for _, id in ipairs(BORDER_IDS) do
            local border = window:getChildById(id)
            if border then window:moveChildToIndex(border, 1) end
        end
    end)
end

-- Folga minima embaixo: botao colado na borda de baixo (Fechar, Zerar...) cobria a barrinha de altura e nao dava mais para
-- arrastar. Todo widget perto da borda de baixo ganha margem para deixar GRIP_GAP px livres. Aplica ao abrir o painel
-- (o layout so tem tamanho certo depois de mostrado) e e idempotente: medida ja boa nao muda nada.
local GRIP_GAP = 14
local GRIP_SKIP = { bottomResizeBorder = true, botGripBorder = true, designResizeBorder = true, botGripBar = true }

local function keepBottomFree(window)
    pcall(function()
        local top, height = window:getY(), window:getHeight()
        if type(height) ~= "number" or height < 60 then return end
        for _, child in ipairs(window:getChildren() or {}) do
            local id = child:getId()
            if not GRIP_SKIP[id] and child:isExplicitlyVisible() and not child:isPhantom() then
                local gap = (top + height) - (child:getY() + child:getHeight())
                local lowHalf = child:getY() - top > height / 2
                if lowHalf and gap >= 0 and gap < GRIP_GAP then
                    child:setMarginBottom((child:getMarginBottom() or 0) + GRIP_GAP - gap)
                end
            end
        end
    end)
end

local function watchBottom(window)
    if window.botBottomWatch then return end
    window.botBottomWatch = true
    local previous = window.onVisibilityChange
    window.onVisibilityChange = function(self, visible)
        if visible then schedule(150, function() keepBottomFree(self) end) end
        if previous then return previous(self, visible) end
    end
    schedule(500, function() keepBottomFree(window) end)
end

function BotPanelSkin.register(window, defaultPercent, key)
    if not window then return end
    window.botPanel = true
    watchBottom(window)
    borderToBack(window)   -- vale tambem para as janelas que ja trazem a borda no proprio layout
    track(window, key)
    registered[#registered + 1] = { window = window, default = defaultPercent or 70 }
    pcall(function() window:setBackgroundColor(BotPanelSkin.color(chosen() or defaultPercent or 70)) end)
end

-- Altura ajustavel (padrao do Time Spell): barrinha branca na base + ResizeBorder nativo na borda de baixo.
-- Chame uma vez por janela, ANTES do register. center = true quando a janela nasce com `anchors.centerIn` (a ancora e
-- solta e a janela fica no mesmo lugar, senao a borda de baixo mexeria a janela toda). Janela que ja tem a borda e ignorada.
function BotPanelSkin.grip(window, center)
    if not window or window.botGrip then return end
    window.botGrip = true
    pcall(function()
        if window:getChildById("bottomResizeBorder") or window:getChildById("designResizeBorder") then return end
        local height = window:getHeight()
        local low = math.max(120, math.min(height, math.floor(height * 0.6)))
        local high = math.max(800, math.floor(height * 1.6))
        setupUI([[
UIWidget
  id: botGripBar
  anchors.bottom: parent.bottom
  anchors.horizontalCenter: parent.horizontalCenter
  margin-bottom: 2
  size: 60 3
  background-color: #FFFFFF88
  phantom: true
]], window)
        setupUI("ResizeBorder\n  id: botGripBorder\n  anchors.bottom: parent.bottom\n  anchors.left: parent.left\n  anchors.right: parent.right\n  height: 8\n  minimum: "
            .. low .. "\n  maximum: " .. high .. "\n", window)
        borderToBack(window)
        watchBottom(window)
        if center then
            local root = g_ui.getRootWidget()
            window:breakAnchors()
            window:setPosition({
                x = math.max(0, math.floor((root:getWidth() - window:getWidth()) / 2)),
                y = math.max(0, math.floor((root:getHeight() - window:getHeight()) / 2)),
            })
        end
    end)
end

-- percent = nil volta ao padrao de cada painel
function BotPanelSkin.apply(percent)
    for _, item in ipairs(registered) do
        pcall(function() item.window:setBackgroundColor(BotPanelSkin.color(percent or item.default)) end)
    end
end

function BotPanelSkin.current() return chosen() end
