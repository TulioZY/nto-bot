setDefaultTab("User")

-- Stack Shift: segurando Shift + W/A/S/D o personagem mira o monstro MAIS LONGE naquela direcao, solta as magias
-- configuradas (separadas por virgula) e devolve o alvo que ele tinha antes (o player que estava mirando).
-- O monstro do stack nunca fica como alvo guardado: o Hold-Target so guarda players, o combo fica parado durante o stack
-- (stopCombo) e o Follow Attack ignora a troca de alvo (stackBusyUntil).
--
-- Otimizacao: so mira e solta se alguma magia estiver realmente pronta (recarga conhecida pelo cliente + intervalo minimo
-- por magia) e ha um intervalo minimo entre dois stacks; antes eram ataque + cancelar + falas a cada 200 ms.

--==[ UI ]==--
local stackz = UI.Label()
stackz:setColor(corText)
stackz:setText("~~ Stack Shift ~~")

--==[ Ajustes (ms) ]==--
local MAX_RANGE     = 7     -- alcance maximo do alvo, em sqm
local CAST_DELAY    = 50    -- da mira ate a 1a magia
local SPELL_GAP     = 25    -- entre duas magias (quando ha mais de uma)
local RESTORE_AFTER = 100   -- da ultima magia ate devolver o alvo
local MIN_GAP       = 450   -- minimo entre o inicio de dois stacks
local SPELL_MIN     = 600   -- minimo entre duas falas da mesma magia (a recarga real vem do cliente, via canCast)

local spells = {}           -- magias, na ordem configurada
local lastSpell = {}        -- [magia] = quando foi falada pela ultima vez
local nextAllowed = 0
stackBusyUntil = 0          -- global: Follow Attack etc. ignoram a troca de alvo ate esse instante

--==[ Direcoes ]==--
local DIRECTIONS = {
  n = function(me, other) return other.y < me.y end,
  s = function(me, other) return other.y > me.y end,
  w = function(me, other) return other.x < me.x end,
  e = function(me, other) return other.x > me.x end,
}
local LATERAL = {   -- afastamento da linha reta (desempate: o mais alinhado ganha)
  n = function(me, other) return math.abs(other.x - me.x) end,
  s = function(me, other) return math.abs(other.x - me.x) end,
  w = function(me, other) return math.abs(other.y - me.y) end,
  e = function(me, other) return math.abs(other.y - me.y) end,
}
local KEYS = { w = "n", s = "s", a = "w", d = "e" }

-- alvo valido: monstro vivo (nao conta player nem npc); summons contam
local function validMob(creature)
  if not creature:isMonster() then return false end
  local hp = creature:getHealthPercent()
  return not (hp and hp <= 0)
end

local function getStackTarget(direction)
  local inDirection, lateral = DIRECTIONS[direction], LATERAL[direction]
  if not inDirection then return nil end
  local me = pos()
  local best, bestDistance, bestLateral = nil, 0, 0
  for _, creature in pairs(getSpectators()) do
    if validMob(creature) then
      local where = creature:getPosition()
      if where and where.z == me.z and inDirection(me, where) then
        local distance = getDistanceBetween(me, where)
        if distance <= MAX_RANGE then
          local side = lateral(me, where)
          if distance > bestDistance or (distance == bestDistance and side < bestLateral) then
            best, bestDistance, bestLateral = creature, distance, side
          end
        end
      end
    end
  end
  return best
end

-- magias prontas agora: respeita o intervalo minimo e a recarga que o cliente ja conhece (canCast)
local function readySpells()
  local ready = {}
  for _, spell in ipairs(spells) do
    local fine = lastSpell[spell] == nil or now - lastSpell[spell] >= SPELL_MIN
    if fine and type(canCast) == "function" then
      local ok, can = pcall(canCast, spell, true)
      if ok and can == false then fine = false end
    end
    if fine then ready[#ready + 1] = spell end
  end
  return ready
end

-- devolve o alvo de antes (o player); sem alvo anterior, so solta o monstro do stack
local function restoreTarget(previous)
  local back = previous and getCreatureById(previous:getId())
  if back and (back:getHealthPercent() or 1) > 0 then
    local current = g_game.getAttackingCreature()
    if not current or current:getId() ~= back:getId() then g_game.attack(back) end
  else
    g_game.cancelAttack()
  end
end

local function executeStack(target, list)
  local previous = g_game.getAttackingCreature()
  local sameTarget = previous and previous:getId() == target:getId()
  local total = CAST_DELAY + SPELL_GAP * (#list - 1) + RESTORE_AFTER
  stackBusyUntil = now + total + 60
  stopCombo = math.max(stopCombo or 0, stackBusyUntil)      -- o combo nao solta jutsu no monstro do stack
  nextAllowed = now + math.max(MIN_GAP, total + 100)

  if not sameTarget then g_game.attack(target) end
  for index, spell in ipairs(list) do
    schedule(CAST_DELAY + SPELL_GAP * (index - 1), function()
      lastSpell[spell] = now
      say(spell)
    end)
  end
  if not sameTarget then schedule(total, function() restoreTarget(previous) end) end
end

--==[ Macro: Shift + W/A/S/D ]==--
local stackMacro = macro(50, "Stack Shift", function()
  if not modules.corelib.g_keyboard.isShiftPressed() then return end
  stopCombo = math.max(stopCombo or 0, now + 400)         -- combo parado enquanto o Shift estiver pressionado
  if now < nextAllowed or #spells == 0 then return end
  for key, direction in pairs(KEYS) do
    if isKeyPressed(key) then
      if isInPz() then return end
      local list = readySpells()
      if #list == 0 then return end
      local target = getStackTarget(direction)
      if target then executeStack(target, list) end
      return
    end
  end
end)

-- ligado por padrao, como antes de ter o botao; depois vale o que o jogador deixar
if storage._macros["Stack Shift"] == nil then stackMacro.setOn() end

--==[ UI: campo de magias ]==--
local function parseSpells(text)
  spells = {}
  for piece in string.gmatch(tostring(text or ""), "([^,]+)") do
    local spell = piece:trim()
    if spell:len() > 0 then spells[#spells + 1] = spell end
  end
end

addTextEdit("Stack Spell", storage.stackSpell, function(widget, text)
  storage.stackSpell = text
  parseSpells(text)
end):setTooltip("Digite as magias separadas por virgula. Exemplo:Flash Rasengan, Hiraishin ninodan")

--==[ Inicializar magias salvas ]==--
parseSpells(storage.stackSpell)
