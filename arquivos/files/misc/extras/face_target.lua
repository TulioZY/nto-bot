setDefaultTab("User")

local virar = UI.Label()
virar:setColor(corText)
virar:setText("~~ Vira Target ~~")

local function positions()
  if not g_game.isAttacking() then return end
  local target = g_game.getAttackingCreature()
  if not target or not player then return end
  local p, t = player:getPosition(), target:getPosition()
  if not p or not t or p.z ~= t.z then return end
  return p, t, target
end

local function face(dx, dy)
  if dx == 0 and dy == 0 then return end
  local dir
  if math.abs(dy) >= math.abs(dx) then
    dir = dy > 0 and 2 or 0
  else
    dir = dx > 0 and 1 or 3
  end
  if player:getDirection() ~= dir then turn(dir) end
end

macro(1, "Face Target V1", function()
  local p, t = positions()
  if not p then return end
  local dx, dy = t.x - p.x, t.y - p.y
  local ax, ay = math.abs(dx), math.abs(dy)
  if (ay >= 2 and ax >= 2) or ax > 7 or ay > 7 then return end
  face(dx, dy)
end)

-- V2: um passo por vez. O retorno da chamada nao comprova deslocamento.
local offsets = {
  [0] = {0,-1}, [1] = {1,0}, [2] = {0,1}, [3] = {-1,0},
  [4] = {1,-1}, [5] = {1,1}, [6] = {-1,1}, [7] = {-1,-1}
}
local cardinal = {2, 0, 1, 3}
local diagonal = {5, 6, 4, 7}
local retryMs = 450
local pending, nextStepAt = nil, 0

-- Mantem o diagnostico do arquivo original, mesmo se a gravacao for opcional.
local lines, lastLog = {}, -3000
local function diag(message)
  if now - lastLog < 2000 then return end
  lastLog = now
  pcall(function()
    lines[#lines + 1] = os.date("%H:%M:%S") .. " " .. message
    if #lines > 60 then table.remove(lines, 1) end
    g_resources.writeFileContents(configDir .. "/storage/face_diag.txt", table.concat(lines, "\r\n"))
  end)
end

local function chooseStep(p, directions, previous)
  -- Se o primeiro lado falhou, tente o proximo lado livre da mesma lista.
  local start = 1
  for i, dir in ipairs(directions) do
    if dir == previous then start = i + 1 break end
  end
  for i = 0, #directions - 1 do
    local dir = directions[(start - 1 + i) % #directions + 1]
    local d = offsets[dir]
    local tile = g_map.getTile({x=p.x + d[1], y=p.y + d[2], z=p.z})
    if tile and tile:isWalkable() and not tile:hasCreature() then
      return dir
    end
  end
end

macro(100, "Face Target V2", function()
  local p, t, target = positions()
  if not p then pending = nil return end
  local dx, dy = t.x - p.x, t.y - p.y
  local stacked = dx == 0 and dy == 0
  local corner = math.abs(dx) == 1 and math.abs(dy) == 1

  -- Recalcula a partir da posicao real, inclusive se o alvo tiver mudado.
  if pending and (p.x ~= pending.x or p.y ~= pending.y or p.z ~= pending.z
      or dx ~= pending.dx or dy ~= pending.dy or target ~= pending.target) then
    pending = nil
  end
  if not stacked and not corner then
    if math.abs(dx) == 1 or math.abs(dy) == 1 then face(dx, dy) end
    return
  end
  if now < nextStepAt then return end
  if type(player.isWalking) == "function" and player:isWalking() then return end

  local previous = pending and pending.dir
  local dir
  if stacked then
    dir = chooseStep(p, cardinal, previous) or chooseStep(p, diagonal, previous)
  else
    -- Cada uma das duas opcoes deixa o alvo num eixo, a um SQM.
    local horizontal = dx > 0 and 1 or 3
    local vertical = dy > 0 and 2 or 0
    local sides = dy > 0 and {horizontal, vertical} or {vertical, horizontal}
    dir = chooseStep(p, sides, previous)
  end
  if dir == nil then
    pending = nil
    diag(stacked and "Mesmo SQM: sem lado livre" or "Diagonal: sem lado livre")
    if corner then face(dx, dy) end
    return
  end

  local kind = target:isPlayer() and "PLAYER" or "monstro"
  local context = kind .. (stacked and " mesmo SQM" or " diagonal")
  pending = {x=p.x, y=p.y, z=p.z, dx=dx, dy=dy, target=target, dir=dir}
  nextStepAt = now + retryMs
  if type(g_game.walk) ~= "function" then
    diag(context .. ": g_game.walk indisponivel")
    if corner then face(dx, dy) end
    return
  end
  local ok, result = pcall(g_game.walk, dir, false)
  if not ok or result == false then
    diag(context .. ": passo recusado dir=" .. dir .. " retorno=" .. tostring(result))
    if corner then face(dx, dy) end
  elseif previous ~= nil then
    diag(context .. ": sem deslocamento dir=" .. previous .. " nova tentativa dir=" .. dir)
  end
end)
