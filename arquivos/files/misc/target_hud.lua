-- /images/ui/window
local ui = setupUI([[

Panel 
  image-border: 3
  anchors.horizontalCenter: parent.horizontalCenter
  anchors.top: parent.top
  height: 70
  width: 200
  visible: true
  margin-top: 300
  margin-left: 280
  draggable: true


  Panel
    id: bossPanel
    image-border: 6
    anchors.top: parent.top
    anchors.left: parent.left
    image-color: #d9d9d9
    size: 30 30

    UICreature
      id: bossOutfit
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.right: parent.right
      size: 35 35
      margin-top: 25
      margin-left: 5

  Panel
    id: bossPanel_Name
    image-border: 8
    image-color: #d9d9d9
    padding: 20
    height: 22
    margin-top: 8
    margin-right: 20
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.left: bossPanel.right

    Label
      id: bossName
      anchors.left: bossPanel.right
      text: Monster Name
      font: verdana-11px-rounded
      text-horizontal-auto-resize: true

    UIWidget
      id: skullUI
      size: 13 13
      anchors.left: bossPanel_Name.right
      anchors.right: parent.right
      image-border: 6

  Panel
    id: progressPanel
    image-border: 6
    image-color: #d9d9d9
    padding: 3
    height: 25
    margin-top: 12
    margin-right: 2
    anchors.top: bossPanel_Name.bottom
    anchors.left: bossPanel.right
    anchors.right: parent.right
  
    ProgressBar
      id: percent
      background-color: green
      height: 11
      anchors.left: parent.left
      text: 100%
      width: 160
      margin-right: 5

]], modules.game_interface.gameMapPanel)


local skull = {
    normal = "",
    white = "/images/game/skulls/skull_white",
    yellow = "/images/game/skulls/skull_yellow",
    green = "/images/game/skulls/skull_green",
    orange = "/images/game/skulls/skull_orange",
    red = "/images/game/skulls/skull_red",
    black = "/images/game/skulls/skull_black"
}


local skullIcons = {
    [0] = skull.normal, [1] = skull.yellow, [2] = skull.green,
    [3] = skull.white, [4] = skull.red, [5] = skull.black, [6] = skull.orange
}

macro(50, function()
    if not g_game.isAttacking() then
        ui:hide()

    elseif g_game.isAttacking() then
        ui:show()
        --- get attacking creature name
        local mob = g_game.getAttackingCreature()
        ui.bossPanel_Name.bossName:setText('Target: '.. mob:getName())

        --- get attacking creature outfit
        local monsOutfit = mob:getOutfit()
        ui.bossPanel.bossOutfit:setOutfit(monsOutfit)

        --- get attacking creature health percent
        local monsterHP = mob:getHealthPercent()
        ui.progressPanel.percent:setText(monsterHP.."%")
        ui.progressPanel.percent:setPercent(monsterHP)

        if monsterHP > 75 then
            ui.progressPanel.percent:setBackgroundColor("green")
        elseif monsterHP > 50 then
            ui.progressPanel.percent:setBackgroundColor("yellow")
        elseif monsterHP > 25 then
            ui.progressPanel.percent:setBackgroundColor("orange")
        elseif monsterHP > 1 then
            ui.progressPanel.percent:setBackgroundColor("red")
        end

        --- Preserve native skull values; unknown values retain the previous icon.
        local skullIcon = skullIcons[mob:getSkull()]
        if skullIcon then
            ui.bossPanel_Name.skullUI:setIcon(skullIcon)
        end
    end
end)

-- Mover a barra: segure Ctrl e arraste (a posicao fica salva em storage.targetHudPos).
-- O painel de fora tem o tamanho real do desenho (200x70): o cliente so entrega o clique e so mostra o que esta
-- DENTRO do pai; antes o painel tinha 100x50 e a barra verde ficava fora dele (area de clique pequena e barra cortada).
-- O painel de fora e menor que o desenho; por isso o arraste vale em CADA parte visivel (foto, nome, barra de vida)
-- e todas movem o painel inteiro.
local saved = storage.targetHudPos
if type(saved) == "table" and saved.x and saved.y then
    pcall(function()
        ui:breakAnchors()
        ui:setPosition({ x = saved.x, y = saved.y })
    end)
end

local dragOffset = nil

-- A barra verde e o nome passam da borda do painel de fora; se essa parte sair da area do jogo o cliente corta o desenho
-- (a barra some e nao da mais para agarrar). Por isso o limite considera TUDO que e desenhado, nao so o painel.
local function clampHud()
    local parent = ui:getParent()
    if not parent then return end
    local rect = parent:getRect()
    local minX, minY = ui:getX(), ui:getY()
    local maxX, maxY = minX + ui:getWidth(), minY + ui:getHeight()
    local function walk(widget)
        for _, child in ipairs(widget:getChildren() or {}) do
            local r = child:getRect()
            minX, minY = math.min(minX, r.x), math.min(minY, r.y)
            maxX, maxY = math.max(maxX, r.x + r.width), math.max(maxY, r.y + r.height)
            walk(child)
        end
    end
    walk(ui)
    local dx, dy = 0, 0
    if minX < rect.x then dx = rect.x - minX elseif maxX > rect.x + rect.width then dx = rect.x + rect.width - maxX end
    if minY < rect.y then dy = rect.y - minY elseif maxY > rect.y + rect.height then dy = rect.y + rect.height - maxY end
    if dx ~= 0 or dy ~= 0 then ui:move(ui:getX() + dx, ui:getY() + dy) end
end

local function onEnter(widget, mousePos)
    if not Spells.ctrlDown() then return false end
    ui:breakAnchors()
    dragOffset = { x = mousePos.x - ui:getX(), y = mousePos.y - ui:getY() }
    return true
end

local function onMove(widget, mousePos, moved)
    if not dragOffset then return false end
    ui:move(mousePos.x - dragOffset.x, mousePos.y - dragOffset.y)
    clampHud()
    return true
end

local function onLeave(widget, pos)
    clampHud()
    storage.targetHudPos = { x = ui:getX(), y = ui:getY() }
    dragOffset = nil
    return true
end

local function makeDraggable(widget)
    pcall(function()
        widget:setDraggable(true)
        widget.onDragEnter, widget.onDragMove, widget.onDragLeave = onEnter, onMove, onLeave
    end)
    for _, child in ipairs(widget:getChildren() or {}) do makeDraggable(child) end
end
makeDraggable(ui)

-- posicao salva fora da area (janela do jogo mudou de tamanho, ou salva antes desta correcao): volta para dentro
macro(250, function()
    if dragOffset or type(storage.targetHudPos) ~= "table" or not ui:isVisible() then return end
    local x, y = ui:getX(), ui:getY()
    clampHud()
    if ui:getX() ~= x or ui:getY() ~= y then storage.targetHudPos = { x = ui:getX(), y = ui:getY() } end
end)
