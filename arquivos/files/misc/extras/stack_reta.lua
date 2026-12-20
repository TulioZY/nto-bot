setDefaultTab("User")
---------------------------------------------------------------------------------
--- Stack + Reta (versão com prioridade para Kairyudan)
---------------------------------------------------------------------------------

UI.Separator()
UI.Label("~~ Stack + Reta ~~"):setColor(corText)
local ligaReta = macro(1000, "Stack + Reta", function() end)
-- ligado por padrao, como antes de ter o botao; depois vale o que o jogador deixar
if storage._macros["Stack + Reta"] == nil then ligaReta.setOn() end

-- Config inicial (formato: Stack, Reta1[:CD], Reta2[:CD], Tecla)
storage.retonaConfig = storage.retonaConfig or "shunshin no shisui, katon kairyudan no jutsu:2, katon dragon furie no jutsu:3, G"

addTextEdit("retonaConfig", storage.retonaConfig, function(widget, text)
  storage.retonaConfig = text
  parseRetonaConfig()
  reloadHotkey()
end):setTooltip("Stack, Reta 1, Reta 2, Key")

---------------------------------------------------------------------------------
-- Funções auxiliares
---------------------------------------------------------------------------------

local function trim(s) return s:match("^%s*(.-)%s*$") end

-- Cache da função de getAttackingCreature (evita loop pesado)
local getAttFunc
function actualTarget()
  if not getAttFunc then
    for key, func in pairs(g_game) do
      if key:lower():find('getatt') then
        getAttFunc = func
        break
      end
    end
  end
  if getAttFunc then
    local ok, result = pcall(function() return getAttFunc():getId() end)
    if ok and result then
      return getCreatureById(result)
    end
  end
end

function forceSay(t)
  if type(t) ~= "table" then return say(t) end
  return say(t.toSay or t.text)
end

function accurateDistance(p1, p2)
  if type(p1) == "userdata" then p1 = p1:getPosition() end
  if type(p2) ~= "table" then p2 = pos() end
  return math.abs(p1.x - p2.x) + math.abs(p1.y - p2.y)
end

-- Direção atual ajustada
function getActualDirection()
  local dir = player:getDirection()
  if dir > 3 then return dir < 6 and 1 or 3 else return dir end
end

-- Determina direção para olhar pro target
function faceTarget(pos, targetPos)
  if pos.x > targetPos.x then return 3
  elseif pos.x < targetPos.x then return 1
  elseif pos.y > targetPos.y then return 2
  elseif pos.y < targetPos.y then return 0 end
end

---------------------------------------------------------------------------------
-- Parsing da configuração
---------------------------------------------------------------------------------

function parseRetonaConfig()
  local input = storage.retonaConfig or ""
  local parts = {}
  for part in string.gmatch(input, "([^,]+)") do
    local cleaned = trim(part)
    if cleaned ~= "" then
      table.insert(parts, cleaned)
    end
  end

  -- Primeira parte = stack
  storage.stackSpell = parts[1] or "shunshin no shisui"
  -- Última parte = tecla
  storage.retaKey = (parts[#parts] or "G"):upper()

  -- Meio = magias de reta
  storage.retaSpells = {}
  for i = 2, #parts - 1 do
    local spellPart = parts[i]
    local spellName, spellCooldown = spellPart:match("([^:]+):?(%d*)")
    spellName = trim(spellName)
    local cooldownSeconds = tonumber(spellCooldown) or 2
    table.insert(storage.retaSpells, {
      name = spellName,
      cooldown = cooldownSeconds * 100, -- ms
      nextCast = 0
    })
  end

  -- fallback se não houver reta configurada
  if #storage.retaSpells == 0 then
    storage.retaSpells = {
      {name = "katon kairyudan no jutsu", cooldown = 2000, nextCast = 0}
    }
  end
end

parseRetonaConfig()

---------------------------------------------------------------------------------
-- Lógica principal
---------------------------------------------------------------------------------

local magiaStack = storage.stackSpell
local maxDistance = 7
local lastUsedRetaIndex = 0

local directions = {
  {x = 0, y = -1}, {x = 1, y = 0}, {x = 0, y = 1}, {x = -1, y = 0}
}

function useReta()
  local target = actualTarget()
  if not target then return false end

  local targetPos = target:getPosition()
  local pos = pos()
  local distance = getDistanceBetween(pos, targetPos)

  -- Checa alinhamento para reta
  if distance > 0 and distance <= 4 then
    if math.min(math.abs(pos.x - targetPos.x), math.abs(pos.y - targetPos.y)) == 0 then
      local dir = faceTarget(pos, targetPos)
      if dir and getActualDirection() ~= dir then
        turn(dir)
        return false
      end
      return true
    end
  end

  -- Se estiver perto demais ou longe demais
  if not magiaStack or magiaStack:len() == 0 or (distance > maxDistance or distance <= 1) then
    if distance <= 1 and (not (targetPos.x == pos.x or targetPos.y == pos.y) or table.equals(targetPos, pos)) then
      local closestPos = {x = 0, y = 0, z = 0}
      for _, dir in ipairs(directions) do
        local walkPos = {x = targetPos.x + dir.x, y = targetPos.y + dir.y, z = pos.z}
        if accurateDistance(walkPos, closestPos) > accurateDistance(walkPos, pos) then
          local walkTile = g_map.getTile(walkPos)
          if walkTile and walkTile:isWalkable() and walkTile:isPathable() then
            closestPos = walkPos
          end
        end
      end
      if closestPos.x ~= 0 then
        autoWalk(closestPos)
        return delay(300)
      end
    else
      local tile = g_map.getTile(targetPos)
      if tile then return g_game.use(tile:getTopUseThing()) end
    end
  else
    say(magiaStack)
  end
  return false
end

---------------------------------------------------------------------------------
-- Hotkey dinâmica
---------------------------------------------------------------------------------

function reloadHotkey()
  if globalHotkey then
    globalHotkey:unbind()
    globalHotkey = nil
  end

  if not storage.retaKey or storage.retaKey:len() == 0 then
    storage.retaKey = "G"
  end

  globalHotkey = hotkey(storage.retaKey, function()
    if ligaReta.isOff() then return end
    stopCombo = true
    stopCombo = now + 500

    if useReta() then
      -- 1) Sempre checa prioridade absoluta da kairyudan
      for _, spell in ipairs(storage.retaSpells) do
        if spell.name:lower() == "katon kairyudan no jutsu" and now >= spell.nextCast then
          forceSay(spell.name)
          spell.nextCast = now + spell.cooldown
          lastUsedRetaIndex = 1
          return
        end
      end

      -- 2) Se não puder usar kairyudan, roda a lista normal em ciclo
      for i = 1, #storage.retaSpells do
        local index = (lastUsedRetaIndex + i - 1) % #storage.retaSpells + 1
        local spell = storage.retaSpells[index]

        if now >= spell.nextCast then
          forceSay(spell.name)
          spell.nextCast = now + spell.cooldown
          lastUsedRetaIndex = index
          return
        end
      end
    end
  end)

  storage.retaKey = storage.retaKey:upper()
end

reloadHotkey()
