local storageBar = "playerBarSettings"
local config = storage[storageBar] or { enabled = true } -- Sempre ativa por padrão

-- Criação da Barra de Vida do Jogador
local playerBar = setupUI([[
Panel
  id: playerBar
  anchors.top: parent.top
  anchors.horizontalCenter: parent.horizontalCenter
  margin-top: 50
  size: 300 80  
  phantom: true
  draggable: false

  Label
    id: playerName
    anchors.top: parent.top
    anchors.horizontalCenter: parent.horizontalCenter
    font: sans-bold-14px 
    text-align: center
    text-offset: 0 0  
    margin-top: 15
    text-auto-resize: true
    phantom: true

  Panel
    id: background
    phantom: true
    anchors.top: playerName.bottom  
    anchors.horizontalCenter: parent.horizontalCenter  
    margin-top: 
    size: 285 45   
    image-source: /bot/mm9/img/vida

  ProgressBar
    id: playerHP
    anchors.centerIn: background  
    margin-top: -5
    size: 260 18  
    percent: 100
    background: #00FF00
    visible: true
    phantom: true

  Button
    id: toggle
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 8
    margin-right: 6
    size: 18 18
    font: sans-bold-14px
    text: -
    visible: false

]], g_ui.getRootWidget())
-- cor escolhida no painel Design do Bot (padrao verde)
playerBar:getChildById('playerHP'):setBackgroundColor((storage.botDesign and storage.botDesign.barColor) or "#00FF00")

-- Posicionamento e Movimento da Barra de Vida
local name = "playerBar"
storage.widgetPos = storage.widgetPos or {}
storage.widgetPos[name] = storage.widgetPos[name] or {}

playerBar:breakAnchors()

local savedPosition = storage.widgetPos[name]
if savedPosition.x and savedPosition.y then
    playerBar:setX(savedPosition.x)
    playerBar:setY(savedPosition.y)
else
    storage.widgetPos[name] = {x = 50, y = 50}
    playerBar:setPosition({x = 50, y = 50})
end

local function savePlayerBarPosition(x, y)
    storage.widgetPos[name] = {x = x, y = y}
end

playerBar.onDragMove = function(widget, mousePos, moved)
    local parentRect = widget:getParent():getRect()
    local x = math.min(math.max(parentRect.x, mousePos.x - widget.movingReference.x), parentRect.x + parentRect.width - widget:getWidth())
    local y = math.min(math.max(parentRect.y - widget:getParent():getMarginTop(), mousePos.y - widget.movingReference.y), parentRect.y + parentRect.height - widget:getHeight())
    widget:move(x, y)
    savePlayerBarPosition(x, y)
    return true
end

playerBar.onDragEnter = function(widget, mousePos)
    if not (g_keyboard.isCtrlPressed()) then
        return false
    end
    widget:breakAnchors()
    widget.movingReference = {x = mousePos.x - widget:getX(), y = mousePos.y - widget:getY()}
    return true
end

-- Atualização da Barra de Vida
local function updatePlayerBar()
    local player = g_game.getLocalPlayer()
    local playerName = playerBar:getChildById('playerName')
    local playerHP = playerBar:getChildById('playerHP')
    if player then
        playerName:setText(player:getName())
        playerHP:setPercent(player:getHealthPercent())
        playerHP:setText(player:getHealthPercent() .. "%")
    end
end

-- Ctrl: permite arrastar a barra e mostra o botao de esconder (-) / mostrar (+)
local function applyHidden()
    local hidden = storage.playerBarHidden == true
    for _, id in ipairs({ 'playerName', 'background', 'playerHP' }) do
        playerBar:getChildById(id):setVisible(not hidden)
    end
    playerBar:getChildById('toggle'):setText(hidden and '+' or '-')
end

local editing = nil
local function updateEditMode()
    local ctrl = g_keyboard.isCtrlPressed()
    if ctrl == editing then return end
    editing = ctrl
    -- sem Ctrl a barra ignora o mouse e os cliques passam para o jogo
    playerBar:setPhantom(not ctrl)
    playerBar:setDraggable(ctrl)
    playerBar:getChildById('toggle'):setVisible(ctrl)
    if ctrl then playerBar:raise() end
end

playerBar:getChildById('toggle').onClick = function()
    storage.playerBarHidden = not (storage.playerBarHidden == true)
    applyHidden()
end

applyHidden()
updateEditMode()
macro(50, updateEditMode)

-- Função para garantir que a barra de vida esteja sempre visível
local function ensurePlayerBarVisibility()
    playerBar:show()
    updatePlayerBar()
end

-- Atualiza a barra de vida quando a saúde do jogador muda
onCreatureHealthPercentChange(function(creature, healthPercent)
    local player = g_game.getLocalPlayer()
    if creature == player then
        updatePlayerBar()
    end
end)

-- Macro para garantir que a barra de vida esteja sempre visível
macro(100, function()
    ensurePlayerBarVisibility()
end)

-- Inicializa a barra de vida se o jogador já estiver logado
if g_game.getLocalPlayer() then
    ensurePlayerBarVisibility()
end

-- tamanho e visibilidade usados pelo painel Design do Bot
PlayerBarDesign = {}

function PlayerBarDesign.apply(percent)
    local function px(value) return math.floor(value * (percent or 100) / 100 + 0.5) end
    playerBar:setSize({ width = px(300), height = 35 + px(45) })
    playerBar:getChildById('background'):setSize({ width = px(285), height = px(45) })
    local hp = playerBar:getChildById('playerHP')
    hp:setSize({ width = px(260), height = px(18) })
    hp:setMarginTop(-px(5))
end

function PlayerBarDesign.setHidden(hidden)
    storage.playerBarHidden = hidden == true
    applyHidden()
end

PlayerBarDesign.apply(storage.botDesign and storage.botDesign.barScale)
