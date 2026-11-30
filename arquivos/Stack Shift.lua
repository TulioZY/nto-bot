setDefaultTab("User")

--==[ UI: Título do Stack ]==--
local stackz = UI.Label()
stackz:setColor(corText)
stackz:setText("~~ Stack Shift ~~")

--==[ Configuração de variáveis ]==--
local maxStackRange = 7
local spells = { list = {} }

--==[ Direções possíveis para stack ]==--
local directionVectors = {
  n = function(p1, p2) return p2.y < p1.y end,
  s = function(p1, p2) return p2.y > p1.y end,
  w = function(p1, p2) return p2.x < p1.x end,
  e = function(p1, p2) return p2.x > p1.x end
}

--==[ Função: Buscar alvo mais distante na direção desejada ]==--
local function getStackTarget(direction)
  if not directionVectors[direction] then return nil end
  local playerPos = pos()
  local candidate, longestDistance = nil, 0

  for _, entity in pairs(getSpectators()) do
    if entity:isMonster() then
      local targetPos = entity:getPosition()
      if targetPos then
        local dist = getDistanceBetween(playerPos, targetPos)
        if dist <= maxStackRange and directionVectors[direction](playerPos, targetPos) then
          if dist > longestDistance then
            candidate = entity
            longestDistance = dist
          end
        end
      end
    end
  end

  return candidate
end

--==[ Função: Executar magia e ataque no alvo ]==--
local function executeStack(target)
  if not target or not target:getPosition() then return end

  -- cobre o tempo em que o mob do stack fica como alvo, mesmo soltando o Shift
  stopCombo = math.max(stopCombo or 0, now + 300)

  -- Atacar primeiro
  g_game.attack(target)

  -- Após 50ms, solta a magia
  schedule(50, function()
    for _, spell in ipairs(spells.list) do
      if spell:len() > 0 then
        say(spell)
      end
    end
  end)

  -- Após 150ms, remove o target
  schedule(150, function()
    g_game.attack(nil)
  end)
end


--==[ Macro principal: Ativa com Shift + WASD ]==--
local stackMacro = macro(200, "Stack Shift", function()
  -- combo parado enquanto o Shift estiver pressionado
  if modules.corelib.g_keyboard.isShiftPressed() then
    stopCombo = math.max(stopCombo or 0, now + 400)
  end

  if not modules.corelib.g_keyboard.areKeysPressed("Shift") then return end

  local keys = {
    w = "n",
    s = "s",
    a = "w",
    d = "e"
  }

  for key, dir in pairs(keys) do
    if isKeyPressed(key) then
      local target = getStackTarget(dir)
      executeStack(target)
      break
    end
  end
end)

-- ligado por padrao, como antes de ter o botao; depois vale o que o jogador deixar
if storage._macros["Stack Shift"] == nil then stackMacro.setOn() end

--==[ UI: Campo de edição de magias ]==--
addTextEdit("Stack Spell", storage.stackSpell, function(widget, text)
  storage.stackSpell = text
  spells.list = {}
  for spell in string.gmatch(text, "([^,]+)") do
    table.insert(spells.list, spell:trim())
  end
end):setTooltip("Digite as magias separadas por virgula. Exemplo:Flash Rasengan, Hiraishin ninodan")

--==[ Inicializar magias salvas ]==--
if storage.stackSpell then
  spells.list = {}
  for spell in string.gmatch(storage.stackSpell, "([^,]+)") do
    table.insert(spells.list, spell:trim())
  end
end