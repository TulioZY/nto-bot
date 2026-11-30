setDefaultTab("User")

local sensexyz = UI.Label()
sensexyz:setColor(corText)
sensexyz:setText("~~ Senses ~~")


local senseMaintain = {
  senseRegex = "([a-z A-Z]*) is ([a-z -A-Z]*)to the ([a-z -A-Z]*)."
};

storage.senseNames = storage.senseNames or {}

local function findSenseWidget(id)
  if not g_ui or type(g_ui.getRootWidget) ~= "function" then return nil end
  local ok, widget = pcall(function()
    local root = g_ui.getRootWidget()
    return root and root:recursiveGetChildById(id) or nil
  end)
  return ok and widget or nil
end

-- Mantem o nome global que o script anterior disponibilizava.
gameMapPanel = findSenseWidget("gameMapPanel")

-- Direction configurations
local senseDirections = {
  north = {x = 0, y = -6},
  south = {x = 0, y = 6},
  west = {x = -6, y = 0},
  east = {x = 6, y = 0},
  ["north-west"] = {x = -6, y = -6},
  ["north-east"] = {x = 6, y = -6},
  ["south-west"] = {x = -6, y = 6},
  ["south-east"] = {x = 6, y = 6}
}

-- As teclas manuais sao capturadas por eventos, sem depender de polling do teclado.

local function isSenseNearby(creature)
  local creaturePos = creature:getPosition();
  local playerPos = player:getPosition();
  return creaturePos and creaturePos.z == playerPos.z and getDistanceBetween(playerPos, creaturePos) <= 5;
end

senseMaintain.searchWithinVariables = function()
  for key, func in pairs(g_game) do
    key = key:lower();
    if (key:match("getatt") and type(func) == 'function') then
      local result = func();
      if (result) then
        if (result:isPlayer() or result:isMonster()) then
          return result;
        end
      end
    end
  end
end

-- Battle panel and target handling
battlePanel = findSenseWidget("battlePanel")
local ATTACKING_COLORS = {'#FF8888', '#FF0000'}

senseMaintain.getAttackingCreature = function()
  battlePanel = battlePanel or findSenseWidget("battlePanel")
  local playerPos = pos()
  if battlePanel then
    for _, child in ipairs(battlePanel:getChildren()) do
      local creature = child.creature
      if creature then
        local creaturePos = creature:getPosition()
        if creaturePos and creaturePos.z == playerPos.z and table.find(ATTACKING_COLORS, child.color) then
          return creature
        end
      end
    end
  end
  -- Se o novo cliente nao expuser battlePanel, use o alvo nativo.
  if g_game and type(g_game.getAttackingCreature) == "function" then
    local target = g_game.getAttackingCreature()
    if target then return target end
  end
  return senseMaintain.searchWithinVariables()
end

if (not getPlayerByName(player:getName())) then
  getPlayerByName = function(name)
    if (type(name) ~= 'string') then return; end
    name = name:trim():lower();
    for _, tile in ipairs(g_map.getTiles(posz())) do
      for _, creature in ipairs(tile:getCreatures()) do
        if (creature:isPlayer()) then
          if (creature:getName():lower() == name) then
            return creature;
          end
        end
      end
    end
  end
end

-- Maintains the target name from the currently attacked player.
xsense = macro(100, function()
  if stopCombo and stopCombo >= now then return end   -- so no instante de soltar a fuga
  local target = senseMaintain.getAttackingCreature()
  if target and target:isPlayer() then
    storage.senseNames.targetName = target:getName()
  end
end)

-- Manual Sense: key events are more reliable in the updated client than
-- g_keyboard.isKeyPressed polling (which no longer reports T/V here).
local lastSenseKeyAt = 0
local function handleManualSenseKey(keys)
  if stopCombo and stopCombo >= now then return end   -- so no instante de soltar a fuga
  if type(keys) ~= 'string' then return end
  local key = keys:upper():gsub('%s+', '')
  if key ~= 'T' and key ~= 'V' then return end
  -- Manual T/V is independent of the automatic Sense macro switch.

  local console = modules and modules.game_console
  if console and type(console.isChatEnabled) == 'function' then
    local ok, chatEnabled = pcall(function() return console:isChatEnabled() end)
    if ok and chatEnabled then return end
  end

  local names = storage.senseNames or {}
  if key == 'T' then
    local current = senseMaintain.getAttackingCreature()
    if current and current:isPlayer() then
      names.targetName = current:getName()
      storage.senseNames = names
    end
  end
  local name = key == 'T' and names.targetName or names.lastName
  if type(name) ~= 'string' or not name:find('%S') then return end
  local creature = getPlayerByName(name)
  if creature and isSenseNearby(creature) then return end

  -- onKeyDown and onKeyPress may both fire for one physical press.
  if now - lastSenseKeyAt < 350 then return end
  lastSenseKeyAt = now
  say('sense "' .. name)
end

onKeyDown(handleManualSenseKey)
onKeyPress(handleManualSenseKey)

-- O desenho do efeito (do jogo ou seta) fica no zz_SenseEfeito.lua
local senseEffectMacro

-- Text message handling
onTextMessage(function(mode, text)
  if (mode ~= 20) then return; end
  local matches = regexMatch(text, senseMaintain.senseRegex)
  local data = matches and matches[1]
  if not data or #data < 4 or type(data[4]) ~= "string" then return end

  local direction = data[4]:trim():lower()
  if not senseDirections[direction] then return end
  storage.senseLastDirection = direction
  local senseName = data[2]
  if not senseName then return end
  if not table.find(storage.senseNames, senseName, true) then
    storage.senseNames.lastName = senseName:trim()
  end
  senseMaintain.lastName = senseName;
  if SenseFx then SenseFx.reply(senseName, direction) end
end)

-- ligado e desligado somente por este botao
senseEffectMacro = macro(100, "Efeito Sense", function()
  if SenseFx then SenseFx.tick() end
end)

local trackedPlayer = nil
local lastSenseTime = 0

macro(100, "Auto Sense Target", function()
    if stopCombo and stopCombo >= now then return end   -- so no instante de soltar a fuga
    -- Update target when attacking a player
    if g_game.isAttacking() then
        local target = g_game.getAttackingCreature()
        if target and target:isPlayer() then
            trackedPlayer = target:getName()
        end
    end

    -- Perform sense if target exists and isn't visible
    if trackedPlayer then
        local target = getPlayerByName(trackedPlayer)
        
        -- Check if we should sense (every 3 seconds and when target isn't visible)
        if not target or 
           target:getPosition().z ~= pos().z or 
           getDistanceBetween(pos(), target:getPosition()) > 8 then
            
            if now - lastSenseTime >= 3000 then  -- Anti-flood delay
                say('sense "' .. trackedPlayer)
                lastSenseTime = now
            end
        end
    end
end)

-- UI Controls
local senseResetButton = UI.Button("Reset Sense", function()
    -- Limpa os nomes armazenados
    storage.senseNames = {}
    senseMaintain.lastName = nil
    senseMaintain.lastKnownPosition = nil
    if SenseFx then SenseFx.reset() end
    
    -- Limpa o alvo do Auto Sense Target
    trackedPlayer = nil  -- <--- Adicione esta linha
end)

addIcon("xsense", {item = 3343, text = "Sense"}, xsense)

addSeparator()