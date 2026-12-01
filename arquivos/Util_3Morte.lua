-- Registro de morte: guarda os ultimos 30 s (dano por atacante, jogadores na tela, mensagens)
-- e, ao morrer, grava em storage/mortes.txt. So observa; nao reage a nada.
setDefaultTab("User")

local accent = corText or "#F072DC"
local WINDOW = 30000
local MAX_REPORTS = 20
local FILE = configDir .. "/storage/mortes.txt"
local MARK = "===== MORTE "

local hits, messages, players = {}, {}, {}
local lastDeath = -60000

local function prune(list)
  while list[1] and (now - list[1].at > WINDOW or #list > 200) do table.remove(list, 1) end
end

local function seen(name)
  players[name] = players[name] or { said = {}, attacked = 0, shots = 0 }
  return players[name]
end

local function isPlayerName(name)
  if players[name] then return true end
  local ok, creature = pcall(getCreatureByName, name)
  return ok and creature ~= nil and creature:isPlayer()
end

-- repeticao nao empilha: a mesma linha vira uma so, com contador, e vai para o fim
local function keep(list, text, mode)
  local count = 1
  for i = #list, 1, -1 do
    local old = list[i]
    if old.text == text and old.mode == mode then
      if now - old.at <= WINDOW then count = old.count + 1 end
      table.remove(list, i)
      break
    end
  end
  list[#list + 1] = { at = now, text = text, mode = mode, count = count }
end

local function times(entry)
  return entry.count > 1 and (" (x" .. entry.count .. ")") or ""
end

local function ago(at)
  return string.format("%.0f s antes", (now - at) / 1000)
end

local function report()
  prune(hits)
  prune(messages)
  local by, order = {}, {}
  for _, hit in ipairs(hits) do
    local total = by[hit.name]
    if not total then
      total = { name = hit.name, damage = 0, count = 0, player = hit.player }
      by[hit.name] = total
      order[#order + 1] = total
    end
    total.damage, total.count, total.at = total.damage + hit.damage, total.count + 1, hit.at
  end
  table.sort(order, function(a, b) return a.damage > b.damage end)

  local lines = {}
  local function add(text) lines[#lines + 1] = text end
  local function damageOf(wantPlayer)
    local any = false
    for _, total in ipairs(order) do
      if total.player == wantPlayer then
        any = true
        add(string.format("  %s: %d de dano em %d golpes, ultimo %s", total.name, total.damage, total.count, ago(total.at)))
      end
    end
    if not any then add("  nenhum") end
  end

  local last = hits[#hits]
  add("Ultimo golpe: " .. (last and (last.name .. " (" .. last.damage .. ")") or "sem mensagem de dano"))
  add("DANO DE JOGADORES:")
  damageOf(true)
  add("DANO DE MOBS / OUTROS:")
  damageOf(false)

  add("JOGADORES VISTOS:")
  local names = {}
  for name, info in pairs(players) do
    if info.at and now - info.at <= WINDOW then names[#names + 1] = name end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local info = players[name]
    local text = "  " .. name .. ", a " .. (info.distance or "?") .. " sqm"
    if info.attacked > 0 and now - info.attacked <= WINDOW then text = text .. ", ME ATACOU (quadrado) " .. ago(info.attacked) end
    if info.shots > 0 and now - info.shotAt <= WINDOW then text = text .. ", projeteis em mim: " .. info.shots end
    local said = {}
    for _, line in ipairs(info.said) do
      if now - line.at <= WINDOW then said[#said + 1] = line.text .. times(line) end
    end
    if #said > 0 then text = text .. ", falou: " .. table.concat(said, " / ") end
    add(text)
  end
  if #names == 0 then add("  nenhum") end

  add("MENSAGENS DO JOGO (mais recentes no fim):")
  for i = math.max(1, #messages - 24), #messages do
    local message = messages[i]
    if message then add("  [" .. message.mode .. "] " .. ago(message.at) .. ": " .. message.text .. times(message)) end
  end
  return table.concat(lines, "\n")
end

local function saved()
  if not g_resources.fileExists(FILE) then return "" end
  return g_resources.readFileContents(FILE) or ""
end

local function death()
  if now - lastDeath < 30000 then return end
  lastDeath = now
  local position = pos()
  local entry = MARK .. os.date("%d/%m/%Y %H:%M:%S") .. " =====\nPosicao: " .. position.x .. "," .. position.y .. ","
    .. position.z .. "\n" .. report() .. "\n\n"
  local old = saved()
  local found, from = 0, 1
  while true do   -- mantem so os mais recentes
    local start = old:find(MARK, from, true)
    if not start then break end
    found = found + 1
    if found >= MAX_REPORTS then old = old:sub(1, start - 1) break end
    from = start + 1
  end
  g_resources.writeFileContents(FILE, entry .. old)
  warn("[Registro de morte] salvo. Veja no botao REGISTRO DE MORTE.")
end

onTextMessage(function(mode, text)
  keep(messages, text, mode)
  prune(messages)
  local damage, attacker = text:match("You lose (%d+) hitpoints? due to an attack by (.-)%.?$")
  if damage then
    local mob = attacker:match("^[Aa]n? (.+)$")
    hits[#hits + 1] = { at = now, damage = tonumber(damage), name = mob or attacker,
      player = not mob and isPlayerName(attacker) }
    prune(hits)
  else
    damage = text:match("You lose (%d+) hitpoints?")
    if damage then hits[#hits + 1] = { at = now, damage = tonumber(damage), name = "sem autor", player = false } end
  end
  if text:find("You are dead") then death() end
end)

onTalk(function(name, level, mode, text)
  local info = players[name]
  if not info or not info.at or now - info.at > WINDOW then return end
  keep(info.said, text:sub(1, 60))
  while #info.said > 5 do table.remove(info.said, 1) end
end)

onMissle(function(missle)
  pcall(function()
    local from, to, mine = missle:getSource(), missle:getDestination(), pos()
    if to.x ~= mine.x or to.y ~= mine.y or to.z ~= mine.z then return end
    local tile = g_map.getTile(from)
    if not tile then return end
    for _, creature in ipairs(tile:getCreatures()) do
      if creature:isPlayer() and not creature:isLocalPlayer() then
        local info = seen(creature:getName())
        info.shots, info.shotAt, info.at = info.shots + 1, now, now
      end
    end
  end)
end)

onPlayerHealthChange(function(healthPercent)
  if healthPercent <= 0 then death() end
end)

macro(250, function()
  local mine = pos()
  for _, creature in ipairs(getSpectators()) do
    if creature:isPlayer() and not creature:isLocalPlayer() then
      local info = seen(creature:getName())
      info.at, info.distance = now, getDistanceBetween(mine, creature:getPosition())
      if creature:isTimedSquareVisible() then info.attacked = now end
    end
  end
end)

local button = UI.Button("REGISTRO DE MORTE", function()
  local deaths = saved()
  UI.MultilineEditorWindow("===== AGORA (ultimos 30 s) =====\n" .. report() .. "\n\n"
    .. (deaths ~= "" and deaths or "Nenhuma morte registrada ainda."),
    { title = "Registro de morte", width = 500 }, function() end)
end)
button:setColor(accent)
