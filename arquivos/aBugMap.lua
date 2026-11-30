zBugMap = setupUI([[  
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: BUG MAP
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

zBugMap.title:setOn(storage.bugMapAtivo or false)

zBugMap.title.onClick = function(widget)
  storage.bugMapAtivo = not widget:isOn()
  widget:setOn(storage.bugMapAtivo)
end

local function updateBugMapIconAppearance(widget)
  local isActive = storage.bugMapAtivo
  widget:setColor(isActive and "#00FF00" or "#FFFFFF")  -- vermelho quando ativo, branco quando inativo
  
  if isActive then
    widget.text:setColoredText({"BUG MAP", "green"})
  else
    widget.text:setColoredText({"BUG MAP", "red"})
  end
end

-- Criação do ícone bugMap com item visual
local bugMapIconWidget = addIcon("bugMapIcon", {
  item = 12839,
  moveable = true,
  switchable = false,
}, function(widget)
  storage.bugMapAtivo = not storage.bugMapAtivo
  updateBugMapIconAppearance(widget)

  -- Sincroniza o botão do painel UI com o estado do storage
  if zBugMap and zBugMap.title then
    zBugMap.title:setOn(storage.bugMapAtivo)
  end
end)

-- Inicializa o estado do botão UI com base no storage
zBugMap.title:setOn(storage.bugMapAtivo or false)

-- Inicializa a aparência do ícone bugMap
updateBugMapIconAppearance(bugMapIconWidget)

-- Mantém o botão UI sincronizado caso seja clicado diretamente
zBugMap.title.onClick = function(widget)
  storage.bugMapAtivo = not widget:isOn()
  widget:setOn(storage.bugMapAtivo)
  updateBugMapIconAppearance(bugMapIconWidget)
end



----------------------------------------------------
-- CÓDIGO DO MACRO BUG MAP
----------------------------------------------------

local DIRECTION_OFFSETS = {
  ['w'] = {x = 0, y = -5, diagonal = false},
  ['e'] = {x = 3, y = -3, diagonal = true},
  ['d'] = {x = 5, y = 0, diagonal = false},
  ['c'] = {x = 3, y = 3, diagonal = true},
  ['s'] = {x = 0, y = 5, diagonal = false},
  ['z'] = {x = -3, y = 3, diagonal = true},
  ['a'] = {x = -5, y = 0, diagonal = false},
  ['q'] = {x = -3, y = -3, diagonal = true}
}

local function isTileFree(tile)
  if not tile then return false end
  local topThing = tile:getTopUseThing()
  if topThing and topThing.isBlocking then
    return not topThing:isBlocking()
  end
  return true
end

local function tryMove(targetPos)
  local tile = g_map.getTile(targetPos)
  if tile and isTileFree(tile) then
    g_game.use(tile:getTopUseThing())
    return true
  end
  return false
end

local function checkPos(x, y)
  local xyz = g_game.getLocalPlayer():getPosition()
  xyz.x = xyz.x + x
  xyz.y = xyz.y + y
  local tile = g_map.getTile(xyz)
  return tile and g_game.use(tile:getTopUseThing(), 1, { ignoreNonPathable = true, precision = 1 }) or false
end

local function isPathBlocked(x, y, distance)
  for i = 1, distance do
    if not checkPos(x * i, y * i) then
      return true
    end
  end
  return false
end

local function dash(x, y)
  local dashDistance = 4
  local aheadDistance = 8

  if isPathBlocked(x, y, aheadDistance) then
    local directions = {
      { x = x, y = y + 1 },
      { x = x, y = y - 1 },
      { x = x + 1, y = y },
      { x = x - 1, y = y }
    }

    for _, dir in ipairs(directions) do
      if not isPathBlocked(dir.x, dir.y, aheadDistance) and isTileFree(g_map.getTile({x = dir.x, y = dir.y, z = g_game.getLocalPlayer():getPosition().z})) then
        if checkPos(dir.x * dashDistance, dir.y * dashDistance) then
          return
        end
      end
    end

    local diagonals = {
      { x = x + 1, y = y + 1 },
      { x = x - 1, y = y - 1 },
      { x = x + 1, y = y - 1 },
      { x = x - 1, y = y + 1 }
    }

    for _, dir in ipairs(diagonals) do
      if not isPathBlocked(dir.x, dir.y, aheadDistance) and isTileFree(g_map.getTile({x = dir.x, y = dir.y, z = g_game.getLocalPlayer():getPosition().z})) then
        if checkPos(dir.x * dashDistance, dir.y * dashDistance) then
          return
        end
      end
    end
  end

  if checkPos(x * dashDistance, y * dashDistance) then
    return
  end

  for i = 1, dashDistance do
    if checkPos(x * i, y * i) then
      return
    end
  end
end

local function moveCharacter(config, pos)
  local targetPos = {x = pos.x + config.x, y = pos.y + config.y, z = pos.z}
  if tryMove(targetPos) then return end

  local deviations = {
    {x = pos.x + config.x, y = pos.y + config.y + 1, z = pos.z},
    {x = pos.x + config.x, y = pos.y + config.y - 1, z = pos.z},
    {x = pos.x + config.x + 1, y = pos.y + config.y, z = pos.z},
    {x = pos.x + config.x - 1, y = pos.y + config.y, z = pos.z}
  }
  for _, devPos in ipairs(deviations) do
    if tryMove(devPos) then return end
  end

  local diagonalDeviations = {
    {x = pos.x + config.x + 1, y = pos.y + config.y + 1, z = pos.z},
    {x = pos.x + config.x - 1, y = pos.y + config.y - 1, z = pos.z},
    {x = pos.x + config.x + 1, y = pos.y + config.y - 1, z = pos.z},
    {x = pos.x + config.x - 1, y = pos.y + config.y + 1, z = pos.z}
  }
  for _, diagPos in ipairs(diagonalDeviations) do
    if tryMove(diagPos) then return end
  end
end

local function moveCharacterDiagonal(config, pos)
  local midPos = {x = pos.x + config.x / 2, y = pos.y + config.y / 2, z = pos.z}
  if tryMove(midPos) then
    local targetPos = {x = pos.x + config.x, y = pos.y + config.y, z = pos.z}
    if tryMove(targetPos) then return end
  end

  local deviationPos1 = {x = pos.x + config.x / 2 + 1, y = pos.y + config.y / 2 + 1, z = pos.z}
  if tryMove(deviationPos1) then return end

  local deviationPos2 = {x = pos.x + config.x / 2 - 1, y = pos.y + config.y / 2 - 1, z = pos.z}
  if tryMove(deviationPos2) then return end

  local fallbackPos1 = {x = pos.x + config.x - 1, y = pos.y + config.y + 1, z = pos.z}
  if tryMove(fallbackPos1) then return end

  local fallbackPos2 = {x = pos.x + config.x + 1, y = pos.y + config.y - 1, z = pos.z}
  if tryMove(fallbackPos2) then return end
end

-- Teclado no cliente atualizado: corelib nao e mais disponibilizado.
-- Tenta a API global e o helper global do bot quando existentes.
local function bugMapKeyPressed(key)
  if not key or key == "" then return false end
  if g_keyboard and type(g_keyboard.isKeyPressed) == "function" then
    return g_keyboard.isKeyPressed(key)
  end
  if type(isKeyPressed) == "function" then
    return isKeyPressed(key)
  end
  return false
end

local consoleModule = modules.game_console

macro(1, function()
  if not storage.bugMapAtivo then return end
  if consoleModule:isChatEnabled() then return end
  local pos = g_game.getLocalPlayer():getPosition()

  for key, config in pairs(DIRECTION_OFFSETS) do
    if bugMapKeyPressed(key) then
      if config.diagonal then
        moveCharacterDiagonal(config, pos)
      else
        moveCharacter(config, pos)
      end

      local currentTile = g_map.getTile(pos)
      if isTileFree(currentTile) then
        dash(config.x, config.y)
      end
      break
    end
  end
end)
