-- Efeito do Sense: "efeito" (missil do jogo) ou "seta" (imagem em sense/). Ligado e desligado
-- somente pelo botao Efeito Sense; as opcoes ficam no painel Design do Bot > Mais ajustes.
-- Sense.lua chama SenseFx.reply (resposta do sense), SenseFx.tick (macro) e SenseFx.reset.

local MISSILE = 3          -- categoria de missil nos dados do cliente
local REACH = 200          -- distancia da seta ao centro da tela, em px
local NEAR = 5             -- alvo a ate tantos sqm: a seta some
local BOB_PX, BOB_MS = 8, 1200
local DEFAULTS = { mode = "missile", missile = 156, interval = 1000, size = 80, color = "original",
    duration = 8, bob = true, speed = 0 }
local COLORS = { "original", "#FFFFFF", "#FF3333", "#FF9933", "#FFD75E", "#4DDB6E", "#33CCFF", "#3366FF", "#F072DC" }
-- direcao -> passo na tela e giro da imagem (a seta aponta para cima)
local DIRECTIONS = {
    north = { 0, -1, 0 }, ["north-east"] = { 1, -1, 45 }, east = { 1, 0, 90 }, ["south-east"] = { 1, 1, 135 },
    south = { 0, 1, 180 }, ["south-west"] = { -1, 1, 225 }, west = { -1, 0, 270 }, ["north-west"] = { -1, -1, 315 },
}
local ORDER = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" }

SenseFx = {}

local state = { name = nil, direction = nil, known = nil, shownUntil = 0, lastTick = -10000, lastShot = -10000 }

local function setting(key)
    local value = storage.senseFx and storage.senseFx[key]
    if value == nil then return DEFAULTS[key] end
    return value
end

local function change(key, value)
    storage.senseFx = storage.senseFx or {}
    storage.senseFx[key] = value
end

local function imagePath(color)
    return configDir .. "/sense/" .. (color == "original" and "arrow.png" or "arrow_white.png")
end

local function paint(widget, size)
    local color = setting("color")
    widget:setImageSource(imagePath(color))
    widget:setImageColor(color == "original" and "#FFFFFF" or color)
    widget:setSize({ width = size, height = size })
end

-- ---------------------------------------------------------------- missil
local missileCount = nil

local function countMissiles()
    if missileCount then return missileCount end
    local ok, list = pcall(function() return g_things.getThingTypes(MISSILE) end)
    missileCount = (ok and list and #list > 1) and (#list - 1) or 255
    return missileCount
end

local function validMissile(id)
    if not id or id < 1 or id > countMissiles() then return false end
    local ok, valid = pcall(function() return g_things.isValidDatId(id, MISSILE) end)
    return not ok or valid ~= false
end

-- distancia do disparo para a velocidade escolhida (1 = lento ... 10 = rapido; 0 = automatico)
local function flight()
    local speed = setting("speed")
    if speed <= 0 then return nil end
    local step = (speed - 1) / 9
    return 9 + 171 * step * step
end

-- mantem a direcao de "to" e muda so a distancia
local function stretch(from, to)
    local length = flight()
    local dx, dy = to.x - from.x, to.y - from.y
    local current = math.sqrt(dx * dx + dy * dy)
    if not length or current == 0 then return to end
    return { x = from.x + math.floor(dx / current * length + 0.5), y = from.y + math.floor(dy / current * length + 0.5), z = from.z }
end

local function shoot(from, to, id)
    if not from or not to or not validMissile(id) then return false end
    to = stretch(from, to)
    return pcall(function()
        local missile = Missile.create()
        missile:setId(id)
        missile:setPath(from, to)
        g_map.addThing(missile, from)
    end)
end

local function projected(from, direction, reach)
    local step = DIRECTIONS[direction] or DIRECTIONS.north
    return { x = from.x + step[1] * reach, y = from.y + step[2] * reach, z = from.z }
end

-- dispara o missil escolhido nas 8 direcoes, para ver como ele e
local function demo()
    local from = pos()
    for _, direction in ipairs(ORDER) do shoot(from, projected(from, direction, 5), setting("missile")) end
end

-- ---------------------------------------------------------------- seta na tela
local arrow = nil

local function createArrow()
    local root = g_ui.getRootWidget()
    local map = root and root:recursiveGetChildById("gameMapPanel")
    if not map then return nil end
    local old = map:recursiveGetChildById("senseArrow")
    if old then old:destroy() end
    local widget = setupUI("UIWidget\n  id: senseArrow\n  anchors.centerIn: parent\n  phantom: true\n"
        .. "  focusable: false\n  size: 80 80\n", map)
    widget:hide()
    return widget
end

local function hideArrow()
    if arrow then arrow:hide() end
end

-- quanto a seta esta deslocada agora, na direcao em que aponta (x, y)
local function swing(step)
    if not setting("bob") then return 0, 0 end
    local amount = math.sin(now / BOB_MS * 2 * math.pi) * BOB_PX
    local length = math.sqrt(step[1] * step[1] + step[2] * step[2])
    return math.floor(step[1] / length * amount + 0.5), math.floor(step[2] / length * amount + 0.5)
end

local function drawArrow()
    local step = DIRECTIONS[state.direction]
    if not arrow or not step then return hideArrow() end
    local dx, dy = swing(step)
    arrow:setMarginLeft(step[1] * REACH + dx)
    arrow:setMarginTop(step[2] * REACH + dy)
    arrow:setRotation(step[3])
    arrow:show()
end

local function targetNear()
    local target = state.name and getPlayerByName(state.name)
    if not target then return false end
    local mine, theirs = pos(), target:getPosition()
    return theirs and theirs.z == mine.z and getDistanceBetween(mine, theirs) <= NEAR
end

local nearAt, isNear = -10000, false

macro(40, function()
    -- so aparece com a macro Efeito Sense ligada (ela chama tick), no modo seta e dentro do tempo
    if setting("mode") ~= "arrow" or now - state.lastTick > 600 or now > state.shownUntil then
        return hideArrow()
    end
    if now - nearAt >= 500 then nearAt, isNear = now, targetNear() end
    if isNear then return hideArrow() end
    drawArrow()
end)

-- ---------------------------------------------------------------- chamadas do Sense.lua
function SenseFx.reply(name, direction)
    direction = tostring(direction or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if not DIRECTIONS[direction] then return end
    state.name, state.direction = tostring(name):gsub("^%s+", ""):gsub("%s+$", ""), direction
    state.known = projected(pos(), direction, 180)
    state.shownUntil = now + setting("duration") * 1000
    state.lastShot = -10000   -- no modo efeito, desenha ja no proximo tick
    nearAt = -10000
    if arrow then paint(arrow, setting("size")) end
end

function SenseFx.tick()
    state.lastTick = now
    if setting("mode") ~= "missile" or now - state.lastShot < setting("interval") then return end
    local name = state.name or (storage.senseNames and storage.senseNames.lastName)
    if not name then return end
    state.lastShot = now
    local from = pos()
    local target = getPlayerByName(name)
    if target and target:getPosition() then state.known = target:getPosition() end
    shoot(from, state.known or projected(from, storage.senseLastDirection, 180), setting("missile"))
end

function SenseFx.reset()
    state.name, state.direction, state.known, state.shownUntil = nil, nil, nil, 0
    hideArrow()
end

-- ---------------------------------------------------------------- janela de opcoes
local layout = [[
UIWindow
  size: 420 700
  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.centerIn: parent
  padding-top: 38
  padding-left: 18
  padding-right: 18
  padding-bottom: 12

  Label
    id: senseFxHeader
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: -28
    margin-left: -18
    margin-right: -18
    text-align: center
    font: verdana-11px-rounded
    text: ~~ EFEITO SENSE ~~
    color: #FFFFFF

  Button
    id: senseFxCloseX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: -32
    margin-right: -14
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded

  Button
    id: missileTab
    text: Efeito do jogo
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 6
    width: 178
    height: 26
    font: verdana-11px-rounded

  Button
    id: arrowTab
    text: Seta
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 6
    width: 178
    height: 26
    font: verdana-11px-rounded

  Label
    id: missileTitle
    anchors.top: missileTab.bottom
    anchors.left: parent.left
    margin-top: 12
    text-auto-resize: true
    text: EFEITO DO JOGO

  Button
    id: prevMissile
    text: <
    anchors.top: missileTitle.bottom
    anchors.left: parent.left
    margin-top: 6
    width: 34

  ComboBox
    id: missileList
    anchors.verticalCenter: prevMissile.verticalCenter
    anchors.left: prevMissile.right
    margin-left: 6
    width: 130
    &menuScroll: true
    &menuHeight: 250
    &menuScrollStep: 100

  Button
    id: nextMissile
    text: >
    anchors.verticalCenter: prevMissile.verticalCenter
    anchors.left: missileList.right
    margin-left: 6
    width: 34

  Button
    id: testButton
    text: Ver na tela
    anchors.verticalCenter: prevMissile.verticalCenter
    anchors.left: nextMissile.right
    margin-left: 10
    width: 110

  Panel
    id: missileStage
    anchors.top: prevMissile.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 8
    height: 70
    background-color: #00000066

    UICreature
      id: shot
      anchors.centerIn: parent
      phantom: true
      size: 64 64

  Button
    id: galleryButton
    text: Ver todos os efeitos (galeria)
    anchors.top: missileStage.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6

  Label
    id: speedLabel
    anchors.top: galleryButton.bottom
    anchors.left: parent.left
    margin-top: 8
    text-auto-resize: true

  HorizontalScrollBar
    id: speedScroll
    anchors.top: speedLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    minimum: 0
    maximum: 10
    step: 1

  Label
    id: intervalLabel
    anchors.top: speedScroll.bottom
    anchors.left: parent.left
    margin-top: 10
    text-auto-resize: true

  HorizontalScrollBar
    id: intervalScroll
    anchors.top: intervalLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    minimum: 200
    maximum: 3000
    step: 100

  HorizontalSeparator
    id: line
    anchors.top: intervalScroll.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 12

  Label
    id: arrowTitle
    anchors.top: line.bottom
    anchors.left: parent.left
    margin-top: 10
    text-auto-resize: true
    text: SETA

  Panel
    id: stage
    anchors.top: arrowTitle.bottom
    anchors.left: parent.left
    margin-top: 6
    size: 150 150
    background-color: #00000066

    UIWidget
      id: preview
      anchors.centerIn: parent
      phantom: true
      size: 80 80

  Button
    id: bobButton
    anchors.top: stage.top
    anchors.left: stage.right
    anchors.right: parent.right
    margin-left: 10

  Label
    id: sizeLabel
    anchors.top: bobButton.bottom
    anchors.left: bobButton.left
    margin-top: 10
    text-auto-resize: true

  HorizontalScrollBar
    id: sizeScroll
    anchors.top: sizeLabel.bottom
    anchors.left: bobButton.left
    anchors.right: parent.right
    margin-top: 6
    minimum: 30
    maximum: 200
    step: 5

  Label
    id: durationLabel
    anchors.top: sizeScroll.bottom
    anchors.left: bobButton.left
    margin-top: 10
    text-auto-resize: true

  HorizontalScrollBar
    id: durationScroll
    anchors.top: durationLabel.bottom
    anchors.left: bobButton.left
    anchors.right: parent.right
    margin-top: 6
    minimum: 3
    maximum: 60
    step: 1

  Label
    id: colorLabel
    anchors.top: stage.bottom
    anchors.left: parent.left
    margin-top: 10
    text-auto-resize: true
    text: Cor da seta (o primeiro e a original):
]]
for i, color in ipairs(COLORS) do
    layout = layout .. "\n  UIWidget\n    id: color" .. i .. "\n    anchors.top: colorLabel.bottom\n    anchors.left: parent.left\n"
        .. "    margin-top: 8\n    margin-left: " .. ((i - 1) * 30) .. "\n    size: 22 22\n    border-width: 1\n    border-color: #000000\n"
        .. "    background-color: " .. (color == "original" and "#B93FFF" or color) .. "\n"
end
layout = layout .. [[

  Button
    id: pickColor
    text: Escolher cor
    anchors.top: colorLabel.bottom
    anchors.left: parent.left
    margin-top: 8
    margin-left: 272
    width: 96

  Button
    id: closeButton
    text: Fechar
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-right: 6
    margin-bottom: 4
    width: 70
]]

local window = setupUI(layout, g_ui.getRootWidget())
window:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, true) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end
arrow = createArrow()
if arrow then paint(arrow, setting("size")) end

local filling = false

local function refresh()
    -- o modo em uso fica na cor do bot; o outro, apagado
    local arrowMode = setting("mode") == "arrow"
    for _, tab in ipairs({ { window.missileTab, not arrowMode }, { window.arrowTab, arrowMode } }) do
        tab[1]:setImageColor(tab[2] and corText or "#4A4A4A")
        tab[1]:setColor(tab[2] and "#FFFFFF" or "#9A9A9A")
    end
    window.bobButton:setText("Animacao")
    window.bobButton:setImageColor(setting("bob") and "#2FBF4A" or "#D93A3A")
    window.bobButton:setColor("#FFFFFF")
    window.speedLabel:setText("Velocidade do efeito: " .. (setting("speed") <= 0 and "automatica" or (setting("speed") .. " de 10")))
    window.intervalLabel:setText("Repetir o efeito a cada " .. setting("interval") .. " ms")
    window.sizeLabel:setText("Tamanho: " .. setting("size") .. " px")
    window.durationLabel:setText("Tempo na tela: " .. setting("duration") .. " s")
    paint(window.stage.preview, math.min(setting("size"), 130))
    if arrow then paint(arrow, setting("size")) end
end

-- mesmo recurso que o cliente usa para mostrar efeitos nas janelas de roupa
local function showShot()
    pcall(function() window.missileStage.shot:setOutfit({ auxType = setting("missile"), category = MISSILE }) end)
end

local function chooseMissile(id, show)
    if not validMissile(id) then return end
    change("missile", id)
    filling = true
    window.missileList:setCurrentOption("ID " .. id)
    filling = false
    showShot()
    if show then demo() end
end

local function stepMissile(step)
    local id = setting("missile")
    for _ = 1, countMissiles() do
        id = (id - 1 + step) % countMissiles() + 1
        if validMissile(id) then return chooseMissile(id, true) end
    end
end

local function useMode(mode)
    change("mode", mode)
    state.lastShot = -10000
    hideArrow()
    refresh()
end
window.missileTab.onClick = function() useMode("missile") end
window.arrowTab.onClick = function() useMode("arrow") end
window.prevMissile.onClick = function() stepMissile(-1) end
window.nextMissile.onClick = function() stepMissile(1) end
window.testButton.onClick = demo
window.missileList.onOptionChange = function(widget, text)
    local id = tonumber(tostring(text):match("%d+"))
    if not filling and id then chooseMissile(id, true) end
end
window.speedScroll.onValueChange = function(widget, value)
    if not filling then change("speed", value) refresh() end
end
window.intervalScroll.onValueChange = function(widget, value)
    if not filling then change("interval", value) refresh() end
end
window.sizeScroll.onValueChange = function(widget, value)
    if not filling then change("size", value) refresh() end
end
window.durationScroll.onValueChange = function(widget, value)
    if not filling then change("duration", value) refresh() end
end
window.bobButton.onClick = function()
    change("bob", not setting("bob"))
    refresh()
end
for i, color in ipairs(COLORS) do
    window["color" .. i].onClick = function()
        change("color", color)
        refresh()
    end
end
window.pickColor.onClick = function()
    if not ColorPicker then return end
    local color = setting("color")
    ColorPicker.open(color ~= "original" and color or "#B93FFF", function(hex)
        change("color", hex)
        refresh()
        window:raise()
    end)
end
window.closeButton.onClick = function() window:hide() end
window.senseFxCloseX.onClick = function() window:hide() end
-- X de fechar: sobe o botao e, se o clique nao chegar nele (fica acima da area util da janela), fecha pelo clique na janela
local function bindCloseX(win, x)
    pcall(function() x:raise() end)
    local prev = win.onMouseRelease
    win.onMouseRelease = function(self, pos, button)
        local ok, hit = pcall(function()
            local r = x:getRect()
            return x:isVisible() and r and pos.x >= r.x and pos.x < r.x + r.width and pos.y >= r.y and pos.y < r.y + r.height
        end)
        if ok and hit and (button == nil or button == 1 or button == MouseLeftButton) then win:hide() return true end
        if prev then return prev(self, pos, button) end
    end
end

bindCloseX(window, window.senseFxCloseX)

-- galeria: 30 efeitos por pagina, clique para escolher
local COLUMNS, ROWS = 6, 5
local PER_PAGE = COLUMNS * ROWS

local gallery = [[
UIWindow
  size: 420 500
  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.centerIn: parent
  padding-top: 38
  padding-left: 18
  padding-right: 18
  padding-bottom: 12

  Label
    id: senseFxGalleryHeader
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: -28
    margin-left: -18
    margin-right: -18
    text-align: center
    font: verdana-11px-rounded
    text: ~~ EFEITOS DO SENSE ~~
    color: #FFFFFF

  Button
    id: senseFxGalleryX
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
    gallery = gallery .. "\n  UIWidget\n    id: cell" .. i .. "\n    anchors.top: parent.top\n    anchors.left: parent.left\n"
        .. "    margin-top: " .. (row * 72 + 4) .. "\n    margin-left: " .. (column * 61) .. "\n    size: 58 68\n"
        .. "    border-width: 1\n    border-color: #000000\n    background-color: #00000066\n"
        .. "\n    UICreature\n      id: shot\n      anchors.top: parent.top\n      anchors.horizontalCenter: parent.horizontalCenter\n"
        .. "      size: 52 52\n      phantom: true\n"
        .. "\n    Label\n      id: label\n      anchors.bottom: parent.bottom\n      anchors.left: parent.left\n"
        .. "      anchors.right: parent.right\n      text-align: center\n      phantom: true\n"
end
gallery = gallery .. [[

  Button
    id: prevPage
    text: < Anterior
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-bottom: 4
    width: 90

  Label
    id: pageLabel
    anchors.verticalCenter: prevPage.verticalCenter
    anchors.left: prevPage.right
    margin-left: 8
    width: 80
    text-align: center

  Button
    id: nextPage
    text: Proxima >
    anchors.verticalCenter: prevPage.verticalCenter
    anchors.left: pageLabel.right
    margin-left: 8
    width: 90

  Button
    id: closeButton
    text: Fechar
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-bottom: 4
    width: 70
]]

local browser = setupUI(gallery, g_ui.getRootWidget())
browser:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(browser, true) end
if BotPanelSkin then BotPanelSkin.register(browser, 69) end

local ids, page, cellId = {}, 1, {}

local function pages()
    return math.max(1, math.ceil(#ids / PER_PAGE))
end

local function showPage()
    page = (page - 1) % pages() + 1
    for i = 1, PER_PAGE do
        local cell = browser["cell" .. i]
        local id = ids[(page - 1) * PER_PAGE + i]
        cellId[i] = id
        cell:setVisible(id ~= nil)
        if id then
            cell.label:setText(tostring(id))
            cell:setBorderColor(id == setting("missile") and "#FFD75E" or "#000000")
            pcall(function() cell.shot:setOutfit({ auxType = id, category = MISSILE }) end)
        end
    end
    browser.pageLabel:setText(page .. " / " .. pages())
end

for i = 1, PER_PAGE do
    browser["cell" .. i].onClick = function()
        if not cellId[i] then return end
        chooseMissile(cellId[i], true)
        showPage()
    end
end
browser.prevPage.onClick = function() page = page - 1 showPage() end
browser.nextPage.onClick = function() page = page + 1 showPage() end
browser.closeButton.onClick = function() browser:hide() end
browser.senseFxGalleryX.onClick = function() browser:hide() end
bindCloseX(browser, browser.senseFxGalleryX)

window.galleryButton.onClick = function()
    ids = {}
    local position = 1
    for id = 1, countMissiles() do
        if validMissile(id) then
            ids[#ids + 1] = id
            if id == setting("missile") then position = #ids end
        end
    end
    page = math.floor((position - 1) / PER_PAGE) + 1
    showPage()
    browser:show()
    browser:raise()
    browser:focus()
end

local listed = false

function SenseFx.open()
    filling = true
    if not listed then
        listed = true
        for id = 1, countMissiles() do
            if validMissile(id) then window.missileList:addOption("ID " .. id) end
        end
    end
    window.missileList:setCurrentOption("ID " .. setting("missile"))
    window.intervalScroll:setValue(setting("interval"))
    window.speedScroll:setValue(setting("speed"))
    window.sizeScroll:setValue(setting("size"))
    window.durationScroll:setValue(setting("duration"))
    filling = false
    refresh()
    showShot()
    window:show()
    window:raise()
    window:focus()
end

-- exemplo animado na janela: gira pelas 8 direcoes e sobe/desce como na tela
macro(40, function()
    if not window:isVisible() then return end
    local step = DIRECTIONS[ORDER[math.floor(now / 1500) % #ORDER + 1]]
    window.stage.preview:setRotation(step[3])
    local dx, dy = swing(step)
    window.stage.preview:setMarginLeft(dx)
    window.stage.preview:setMarginTop(dy)
    -- o efeito cruza a telinha, como um disparo
    local period = setting("speed") <= 0 and 1200 or (2400 - setting("speed") * 200)
    window.missileStage.shot:setMarginLeft(math.floor((now % period) / period * 240) - 120)
end)
