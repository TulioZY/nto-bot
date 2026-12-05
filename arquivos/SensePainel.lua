-- Painel de Sense: lista os jogadores vistos; clicar no nome da o sense nele.
-- Complementa o Sense.lua (T = alvo, V = ultimo sense, efeito/seta). Nao repete essas funcoes:
-- o nome escolhido vai para storage.senseNames.targetName, entao a tecla T o repete.
-- "*" marca favorito: fica no topo, continua na lista depois de relogar e nao sai com X/Limpar.
-- Chat: "xNome" escolhe e da sense; "x0" limpa o alvo (so com o painel ligado).
setDefaultTab("User")

local accent = corText or "#F072DC"
local COOLDOWN = 1200

storage.sensePanel = storage.sensePanel or { visible = false }
local config = storage.sensePanel

config.favorites = config.favorites or {}
local favorites = config.favorites
local ORDERS = { "A-Z", "Z-A", "Vistos agora", "Chegada" }

local names, rows, ignored = {}, {}, {}
local arrival, lastSeen, arrivals, shown = {}, {}, 0, ""
local lastSay = -COOLDOWN

local function trim(text)
  return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function target()
  return storage.senseNames and storage.senseNames.targetName
end

local function setTarget(name)
  storage.senseNames = storage.senseNames or {}
  storage.senseNames.targetName = name
end

local function sense(name)
  if stopCombo and stopCombo >= now then return end   -- so no instante de soltar a fuga
  if now - lastSay < COOLDOWN then return end
  lastSay = now
  say('sense "' .. name)
end

local window = setupUI([[
UIWindow
  size: 210 270
  padding: 8
  background-color: #00000099
  draggable: true
  focusable: false
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    font: verdana-11px-rounded
    text: ~~ SENSE ~~
    color: ]] .. accent .. [[

  Label
    id: target
    anchors.top: prev.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 5
    font: verdana-11px-rounded
    color: #FFFFFF

  Label
    id: last
    anchors.top: prev.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 2
    font: verdana-11px-rounded
    color: #9A9A9A

  ComboBox
    id: order
    anchors.top: last.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 5
    height: 18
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
    minimum: 180
    maximum: 700

  Button
    id: clear
    text: Limpar lista
    anchors.bottom: bottomResizeBorder.top
    margin-bottom: 4
    anchors.horizontalCenter: parent.horizontalCenter
    width: 100
    height: 18
    font: verdana-11px-rounded

  VerticalScrollBar
    id: scroll
    anchors.top: order.bottom
    anchors.bottom: clear.top
    anchors.right: parent.right
    margin-top: 6
    margin-bottom: 6
    step: 14
    pixels-scroll: true

  ScrollablePanel
    id: list
    anchors.top: scroll.top
    anchors.bottom: scroll.bottom
    anchors.left: parent.left
    anchors.right: scroll.left
    margin-right: 3
    vertical-scrollbar: scroll
    layout:
      type: verticalBox
      spacing: 2

  Button
    id: closeX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: -6
    margin-right: -6
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded
]], g_ui.getRootWidget())

if BotPanelSkin then BotPanelSkin.register(window, 60) end
window:breakAnchors()
config.pos = config.pos or { x = 60, y = 340 }
window:setPosition(config.pos)
window:setHeight(math.max(config.height or 270, 180))   -- arraste a barra de baixo para mudar

local function remember()   -- posicao e tamanho
  config.pos = { x = window:getX(), y = window:getY() }
  config.height = window:getHeight()
end

local ROW = [[
Panel
  height: 20

  Button
    id: fav
    text: *
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    width: 20
    font: verdana-11px-rounded

  Button
    id: remove
    text: X
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.right: parent.right
    width: 20
    color: #FF5555
    font: verdana-11px-rounded

  Button
    id: name
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: fav.right
    anchors.right: remove.left
    margin-left: 3
    margin-right: 3
    font: verdana-11px-rounded
]]

local function currentOrder()
  return ORDERS[config.order] and config.order or 1
end

-- favoritos sempre primeiro; dentro de cada grupo vale a ordem escolhida
local function sort()
  local order = ORDERS[currentOrder()]
  local sorted = {}
  for _, name in ipairs(names) do sorted[#sorted + 1] = name end
  table.sort(sorted, function(a, b)
    if (favorites[a] == true) ~= (favorites[b] == true) then return favorites[a] == true end
    if order == "Vistos agora" and lastSeen[a] ~= lastSeen[b] then return (lastSeen[a] or 0) > (lastSeen[b] or 0) end
    if order == "Chegada" then return arrival[a] < arrival[b] end
    if order == "Z-A" then return a:lower() > b:lower() end
    return a:lower() < b:lower()
  end)
  local key = table.concat(sorted, "\n")
  if key == shown then return end   -- so move as linhas quando a ordem muda
  shown = key
  for i, name in ipairs(sorted) do window.list:moveChildToIndex(rows[name], i) end
end

local function update()
  sort()
  local chosen = target()
  window.target:setText("Alvo: " .. (chosen or "nenhum"))
  local lastName = storage.senseNames and storage.senseNames.lastName
  window.last:setText(lastName and ("Ultimo: " .. lastName .. " (" .. (storage.senseLastDirection or "?") .. ")")
    or "Ultimo: -")
  for name, row in pairs(rows) do
    row.name:setColor(name == chosen and accent or "#FFFFFF")
    row.fav:setColor(favorites[name] and "#FFD75E" or "#666666")
    row.remove:setColor(favorites[name] and "#666666" or "#FF5555")
  end
end

local function remove(name)
  if rows[name] then rows[name]:destroy() end
  rows[name] = nil
  shown = ""
  for i, saved in ipairs(names) do
    if saved == name then table.remove(names, i) break end
  end
end

local function add(name)
  local row = setupUI(ROW, window.list)
  rows[name] = row
  names[#names + 1] = name
  arrivals = arrivals + 1
  arrival[name] = arrivals
  row.name:setText(name)
  row.name.onClick = function()
    setTarget(name)
    sense(name)
    update()
  end
  row.fav.onClick = function()
    favorites[name] = not favorites[name] or nil
    update()
  end
  row.remove.onClick = function()
    if favorites[name] then return end   -- desmarque o "*" antes
    ignored[name] = true   -- nao volta ate "Limpar lista"
    remove(name)
  end
end

local function isAlly(creature)
  if creature:getEmblem() == 1 then return true end
  local shield = creature:getShield()
  if shield == 3 or shield == 4 then return true end
  local ok, friend = pcall(isFriend, creature)
  return ok and friend == true
end

local function scan()
  for _, creature in ipairs(getSpectators()) do
    if creature:isPlayer() and not creature:isLocalPlayer() then
      local name = creature:getName()
      if isAlly(creature) and not favorites[name] then
        if rows[name] then remove(name) end
      else
        if not rows[name] and not ignored[name] then add(name) end
        lastSeen[name] = now
      end
    end
  end
end

window.clear.onClick = function()
  for i = #names, 1, -1 do
    if not favorites[names[i]] then remove(names[i]) end
  end
  ignored = {}
  setTarget(nil)
  update()
end

for _, option in ipairs(ORDERS) do window.order:addOption("Ordem: " .. option) end
window.order:setCurrentOption("Ordem: " .. ORDERS[currentOrder()])
window.order.onOptionChange = function(widget, text)
  for i, option in ipairs(ORDERS) do
    if text == "Ordem: " .. option then config.order = i end
  end
  update()
end

do   -- favoritos ja aparecem ao carregar
  local saved = {}
  for name in pairs(favorites) do saved[#saved + 1] = name end
  table.sort(saved)
  for _, name in ipairs(saved) do add(name) end
end

local button = setupUI([[
BotSwitch
  height: 20
  margin-top: 2
  text: PAINEL DE SENSE
  text-align: center
  font: verdana-11px-rounded
  image-source:
  background-color: #00000066
  $on:
    color: ]] .. accent .. [[

  $!on:
    color: #FFFFFF
]])

local function show(visible)
  if config.visible and not visible then remember() end
  config.visible = visible
  button:setOn(visible)
  window:setVisible(visible)
  if visible then
    scan()
    update()
    window:raise()
  end
end

button.onClick = function() show(not config.visible) end
window.closeX.onClick = function() show(false) end
show(config.visible == true)

macro(500, function()
  if not config.visible then return end
  scan()
  update()
  remember()
end)

onTalk(function(name, level, mode, text)
  if not config.visible or name ~= player:getName() then return end
  local wanted = text:match("^[xX](.+)$")
  if not wanted then return end
  wanted = trim(wanted)
  if wanted == "" then return end
  if wanted == "0" then
    setTarget(nil)
  else
    setTarget(wanted)
    sense(wanted)
  end
  update()
end)
