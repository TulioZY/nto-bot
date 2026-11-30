setDefaultTab("User")
UI.Label("~~ Counter Spell ~~"):setColor(corText)
local liga = macro(1000, "Counter Spell", function() end)
-- ligado por padrao, como antes de ter o botao; depois vale o que o jogador deixar
if storage._macros["Counter Spell"] == nil then liga.setOn() end

local spells = {
  { trigger = 'Kawarimi',    response = 'kotoamatsukami',       cooldown = 35000 },
  { trigger = 'Mode Bijuu', response = 'kotoamatsukami', cooldown = 35000 },
  -- Adicione quantas quiser seguindo esse formato
}

-- Tabela que guarda o último uso de cada trigger
local lastCasts = {}

-- Clock
g_clock = g_clock or {
  millis = function()
    return os.time() * 1000
  end
}

getTargetName = function()
  if (not g_game.isAttacking()) then return end
  local target = g_game.getAttackingCreature()
  if (not target or not target:isPlayer()) then return end
  return target:getName()
end

onTalk(function(name, level, mode, text, channelId, pos)
  if liga.isOff() then return end
  if name ~= getTargetName() then return end
  text = text:lower():trim()

  for _, config in ipairs(spells) do
    local toFilter = config.trigger:lower():trim()
    local toSay = config.response:lower():trim()
    local spellCooldown = config.cooldown or 0

    -- Inicializa controle de cooldown se necessário
    lastCasts[toFilter] = lastCasts[toFilter] or 0

    local currentTime = g_clock.millis()
    if text == toFilter and (currentTime - lastCasts[toFilter] >= spellCooldown) then
      say(toSay)
      lastCasts[toFilter] = currentTime
      break
    end
  end
end)
