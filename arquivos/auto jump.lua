-- Compatibilidade com a atualizacao do cliente (sem modules.corelib ou setupUI obrigatorio).
-- Preserva os widgets do bot quando setupUI ainda esta disponivel.
local function createJumpWidget(layout)
    if type(setupUI) == "function" then
        return setupUI(layout)
    end

    if not g_ui or type(g_ui.loadUIFromString) ~= "function" then
        error("Auto Jump: API de criacao de widgets indisponivel no cliente atualizado")
    end

    -- Mesmo painel de bot utilizado normalmente por setupUI; tenta alternatives locais.
    local parentWidget = panel
    if not parentWidget and modules and modules.game_bot then
        parentWidget = modules.game_bot.contentsPanel
    end
    if not parentWidget and type(g_ui.getRootWidget) == "function" then
        parentWidget = g_ui.getRootWidget()
    end
    if not parentWidget then
        error("Auto Jump: nenhum painel disponivel para criar a interface")
    end

    local widget = g_ui.loadUIFromString(layout, parentWidget)
    if not widget then
        error("Auto Jump: falha ao criar widget na nova interface")
    end
    widget.botWidget = true
    return widget
end

JumpIcon = createJumpWidget([[  
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: AUTO JUMP
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

storage.autoJumpEnabled = storage.autoJumpEnabled or false
JumpIcon.title:setOn(storage.autoJumpEnabled)

JumpIcon.title.onClick = function(widget)
    storage.autoJumpEnabled = not storage.autoJumpEnabled
    widget:setOn(storage.autoJumpEnabled)
end

-- Macro de Salto
Jump = {}

Jump.tecla = "f" -- Tecla para ativar o Auto Jump
Jump.saveUp = "PageUp" -- Tecla para salvar "Jump Up"
Jump.saveDown = "PageDown" -- Tecla para salvar "Jump Down"
Jump.remove = "Delete" -- Tecla para remover um salto salvo

local standing = now

-- O namespace modules.corelib foi removido na nova versao.
-- Conserva o nome global isKeyPressed, como no script original.
if not g_keyboard or type(g_keyboard.isKeyPressed) ~= "function" then
    error("Auto Jump: g_keyboard.isKeyPressed nao esta disponivel neste cliente")
end
isKeyPressed = g_keyboard.isKeyPressed

g_game.disableFeature(37) -- Desabilita algum recurso específico do jogo (ajuste conforme necessário)

-- Função para verificar se as teclas de salvar (PageUp ou PageDown) foram pressionadas
Jump.upOrdown = function()
  if isKeyPressed(Jump.saveUp) then
      return 1 -- Indica "Jump Up"
  elseif isKeyPressed(Jump.saveDown) then
      return 2 -- Indica "Jump Down"
  end
  return false
end

-- Função para remover um salto salvo
Jump.removeIt = function(position)
    if not position then
        return
    end
    position = Jump.postostring(position)
    if storage.jumps[position] then
        storage.jumps[position] = nil
        player:setText("Removed:\n" .. position)
        schedule(
            1000,
            function()
                player:clearText()
            end
        )
        if position == Jump.postostring(Jump.Pos) then
            local tile = g_map.getTile(Jump.Pos)
            if tile then
                tile:setText("")
            end
            Jump.lastPos = nil
            return true
        end
        Jump.lastPos = nil
    end
end

-- Função para calcular a distância entre duas posições
Jump.preciseDistance = function(pos1, pos2)
  return math.abs(pos1.x - pos2.x) + math.abs(pos1.y - pos2.y)
end

-- Função para converter uma posição em uma string (x,y,z)
Jump.postostring = function(pos)
  return pos.x .. "," .. pos.y .. "," .. pos.z
end

-- Inicializa a tabela de saltos salvos
if type(storage.jumps) ~= "table" then
  storage.jumps = {}
elseif #storage.jumps > 0 then
  for index, value in ipairs(storage.jumps) do
      storage.jumps[index] = nil
      storage.jumps[Jump.postostring(value)] = {
          direction = value.direction,
          jumpTo = value.jumpTo
      }
  end
end

-- Função para obter a direção atual do jogador
function Jump.actualDirection()
  local dir = player:getDirection()
  if dir > 3 then
      if dir < 6 then
          return 1
      else
          return 3
      end
  else
      return dir
  end
end

-- Função para encontrar o salto mais próximo
Jump.findJump = function()
  local pos, nearest = pos(), {pos = {x = 0, y = 0, z = 0}, jumpTo = "Jump Up", direction = 0}
  for _, tile in pairs(g_map.getTiles(pos.z)) do
      local tilePos = tile:getPosition()
      if tilePos then
          local hasInfo = storage.jumps[Jump.postostring(tilePos)]
          if hasInfo then
              local distance = Jump.preciseDistance(pos, tilePos)
              if not nearest.distance or nearest.distance > distance then
                  if findPath(pos, tilePos) then
                      nearest = table.copy(hasInfo)
                      nearest.distance = distance
                      nearest.pos = tilePos
                  end
              end
          end
      end
  end
  return nearest
end

-- Função para remover o texto de um tile
Jump.removeText = function()
  local tile = g_map.getTile(Jump.Pos)
  if tile then
      tile:setText("")
  end
end

Jump.oldPos = nil

-- Evento de mudança de posição do jogador
onPlayerPositionChange(function(newPos, oldPos)
    Jump.oldPos = oldPos
end)

-- Evento de fala do jogador (para salvar saltos automaticamente)
onTalk(function(name, _, _, text)
    if name == player:getName() and storage.ativarSalto then
        local lowerText = text:lower()
        if lowerText:find('jump up') or lowerText:find('jump down') then
            local oldPos = Jump.postostring(Jump.oldPos)
            if not storage.jumps[oldPos] then
                storage.jumps[oldPos] = {
                    direction = Jump.actualDirection(),
                    jumpTo = text:trim()			
                }
                player:setText('Saved:\n' .. oldPos .. "\n" .. text:trim())
                schedule(1000, function()
                    player:clearText()
                end)
            end
        end
    end
end)

Jump.Pos = {x = 0, y = 0, z = 0}

-- Evento de mudança de posição do jogador (para resetar o estado de caminhada)
onPlayerPositionChange(
  function(newPos, oldPos)
      Jump.waitToWalk = nil
  end
)

-- Tabela de direções para movimento
Jump.nextPosition = {
    {x = 0, y = -1},
    {x = 1, y = 0},
    {x = 0, y = 1},
    {x = -1, y = 0},
    {x = 1, y = -1},
    {x = 1, y = 1},
    {x = -1, y = 1},
    {x = -1, y = -1}
}

-- Função para obter a próxima posição com base na direção
Jump.getPosition = function(pos, dir)
    local nextPos = Jump.nextPosition[dir + 1]
    pos.x = pos.x + nextPos.x
    pos.y = pos.y + nextPos.y
    return pos
end

-- Função para reverter uma tabela
function table.reverse(t)
    local newTable = {}
    local j = 0
    for i = #t, 1, -1 do
        j = j + 1
        newTable[j] = t[i]
    end
    return newTable
end

-- Tabela de direções reversas
Jump.reverseDirection = {
    2,
    3,
    0,
    1,
    6,
    7,
    4,
    5
}

-- Função para obter a direção reversa
function Jump.doReverse(dir)
    return Jump.reverseDirection[dir + 1]
end

-- Função para usar um item na posição especificada
Jump.goUse = function(pos)
    local playerPos = player:getPosition()
    local path = findPath(pos, playerPos)
    if not path then
        return
    end
    path = table.reverse(path)
    for i, v in ipairs(path) do
        if i > 5 then
            break
        end
        playerPos = Jump.getPosition(playerPos, Jump.doReverse(v))
    end
    local tile = g_map.getTile(playerPos)
    local topThing = tile and tile:getTopUseThing()
    if topThing then
        if KunaiDash and storage.kunaiId and storage.useKunai then
            useWith(storage.kunaiId, topThing)
        end
        use(topThing)
    end
end

-- Macro para salvar a posição do salto (Save Jump)
Jump.saveMark = macro(1, function()
    if not storage.ativarSalto then
        return -- Não faz nada se a checkbox estiver desativada
    end

    -- Verifica se a tecla Delete foi pressionada
    if isKeyPressed(Jump.remove) then
        local tile = getTileUnderCursor()
        if tile then
            local tilePos = tile:getPosition()
            Jump.removeIt(tilePos)
        end
        return
    end

    local checarSave = Jump.upOrdown()
    if checarSave then
        local pos = pos()
        local textPos = Jump.postostring(pos)
        local save = checarSave == 1 and "Jump up" or "Jump down"
        player:setText("Saved:\n" .. textPos .. "\n" .. save)
        schedule(1000, function()
            player:clearText()
        end)
        storage.jumps[textPos] = {
            jumpTo = save,
            direction = Jump.actualDirection()
        }
    end
end)

-- Held-key jump controller: no queued key after release and no repeated cast every tick.
-- Cooldown base de 1 s entre qualquer "Jump up"/"Jump down". A escolha up/down e feita antes de falar:
--   1) o que ja funcionou neste mesmo ponto/direcao (memoria em storage.jumpLearn);
--   2) o andar de cima (z-1) ou de baixo (z+1) que tem chao andavel mais perto do tile a frente;
--   3) empate/sem dados: parede com chao -> up, vazio -> down. Se falhar, tenta o outro (sem repetir o que falhou).
local jumpCooldownMs = 1000
local jumpObstacleWaitMs = 120
local jumpFloorPauseMs = 1100   -- depois de trocar de andar o proximo salto tambem toma exhaust: espera mais
local jumpFails = {}           -- falhas seguidas por tipo neste obstaculo
local jumpStrong = false       -- a escolha veio de evidencia forte (memoria/andar): tenta de novo antes de trocar
local jumpNextAttempt = 0
local jumpObstacle
local jumpObstacleSince = 0
local jumpTried = {}
local jumpAttempt            -- {key=, kind=, at=} do ultimo salto falado
local jumpDirections = {
    W = {x = 0, y = -1, dir = 0}, D = {x = 1, y = 0, dir = 1},
    S = {x = 0, y = 1, dir = 2}, A = {x = -1, y = 0, dir = 3}
}
if type(storage.jumpLearn) ~= "table" then storage.jumpLearn = {} end
local JUMP_LEARN_MAX = 400
local JUMP_DIAG = configDir .. "/storage/jump_diag.txt"
local jumpDiagLines = {}
local function jumpDiag(text)
    jumpDiagLines[#jumpDiagLines + 1] = os.date("%H:%M:%S") .. " " .. text
    while #jumpDiagLines > 120 do table.remove(jumpDiagLines, 1) end
    pcall(g_resources.writeFileContents, JUMP_DIAG, table.concat(jumpDiagLines, "\r\n"))
end
local function resetHeldJump()
    jumpObstacle = nil
    jumpTried = {}
    jumpFails = {}
end
local function learnJump(key, kind)
    local learn = storage.jumpLearn
    if learn[key] == kind then return end
    local count = 0
    for _ in pairs(learn) do count = count + 1 end
    if count >= JUMP_LEARN_MAX then storage.jumpLearn = {}; learn = storage.jumpLearn end
    learn[key] = kind
end
onPlayerPositionChange(function(newPos, oldPos)
    if newPos and oldPos and newPos.z ~= oldPos.z then
        -- mudou de andar: o salto funcionou (aprende o que foi, pelo andar real)
        if jumpAttempt and now - jumpAttempt.at < 1500 and jumpAttempt.key:find(Jump.postostring(oldPos) .. ':', 1, true) == 1 then
            local kind = newPos.z < oldPos.z and "up" or "down"
            learnJump(jumpAttempt.key, kind)
            jumpDiag("ok " .. jumpAttempt.key .. " " .. kind .. (kind ~= jumpAttempt.kind and " (falei " .. jumpAttempt.kind .. ")" or ""))
        end
        jumpAttempt = nil
        jumpNextAttempt = math.max(jumpNextAttempt, now + jumpFloorPauseMs)   -- nunca abaixo do cooldown base
    end
    resetHeldJump()
end)
-- Chao andavel no andar fz DENTRO DO CONE A FRENTE (f = 0 e o tile a frente, ate 2 sqm alem; l = lado, -1..1).
-- Nunca olha para tras: o andar de baixo/cima exatamente sob o proprio personagem nao conta como destino.
-- Devolve a pontuacao do melhor tile (f + |l|; menor = melhor) ou nil.
local function forwardWalkable(current, selected, fz)
    if fz < 0 or fz > 15 then return nil end
    local best
    for f = 0, 2 do
        for l = -1, 1 do
            local x, y
            if selected.x ~= 0 then x, y = current.x + selected.x * (f + 1), current.y + l
            else x, y = current.x + l, current.y + selected.y * (f + 1) end
            local tile = g_map.getTile({x = x, y = y, z = fz})
            if tile and tile:getGround() and tile:isWalkable() then
                local score = f + math.abs(l)
                if not best or score < best then best = score end
            end
        end
    end
    return best
end
local function chooseJump(current, selected, tile, key)
    local learned = storage.jumpLearn[key]
    if learned and not jumpTried[learned] then jumpStrong = true return learned, "memoria" end
    local up = not jumpTried.up and forwardWalkable(current, selected, current.z - 1) or nil
    local down = not jumpTried.down and forwardWalkable(current, selected, current.z + 1) or nil
    -- parede a frente (tile com chao que nao da para pisar) -> o salto certo e subir; vazio/sem tile -> descer
    local wall = tile and tile:getGround() and true or false
    local bias = wall and "up" or "down"
    -- Pelos testes: parede a frente -> sempre "up"; vazio -> sempre "down". O andar so decide quando
    -- nao ha dado nenhum do tipo preferido e ha do outro.
    local kind, why = bias, wall and "parede: sobe" or "vazio: desce"
    local mine, other = down, up            -- (nao usar "a and x or y": x pode ser nil)
    if bias == "up" then mine, other = up, down end
    if jumpTried[bias] then
        kind, why = (bias == "up") and "down" or "up", "o preferido falhou"
    elseif mine == nil and other ~= nil then
        kind, why = (bias == "up") and "down" or "up", "so ha chao do outro lado"
    end
    jumpStrong = (mine ~= nil or other ~= nil)
    jumpDiag(string.format("%s tenta %s (%s) parede=%s cima=%s baixo=%s", key, kind, why, tostring(wall), tostring(up), tostring(down)))
    return kind, why
end
onTextMessage(function(mode, text)
    if jumpAttempt and now - jumpAttempt.at < 1500 and not tostring(text):find("There is no way", 1, true) then
        jumpDiag("msg(" .. tostring(mode) .. "): " .. tostring(text))
        local low = tostring(text):lower()
        if low:find("usar jump nesta", 1, true) then
            -- o jogo diz que este tipo de salto nao serve aqui: troca na hora (nao e exhaust)
            jumpTried[jumpAttempt.kind] = true
            jumpAttempt.wrong = true
        elseif low:find("falhou muitas", 1, true) then
            local secs = tonumber(low:match("(%d+)%s*segundo")) or 3
            jumpNextAttempt = math.max(jumpNextAttempt, now + secs * 1000 + 200)
        end
    end
end)
local function updateHeldJump()
    if not modules.game_walking.wsadWalking or modules.game_console:isChatEnabled() then
        resetHeldJump()
        return
    end
    local selected
    for key, direction in pairs(jumpDirections) do
        if isKeyPressed(key) then
            if selected then resetHeldJump(); return end -- ambiguous diagonal/opposite keys
            selected = direction
        end
    end
    if not selected then resetHeldJump(); return end
    local current = pos()
    local ahead = {x = current.x + selected.x, y = current.y + selected.y, z = current.z}
    local tile = g_map.getTile(ahead)
    if tile and (tile:isWalkable() or tile:hasCreature()) then
        resetHeldJump()
        return
    end
    local obstacle = Jump.postostring(current) .. ':' .. selected.dir
    if jumpObstacle ~= obstacle then
        jumpObstacle = obstacle
        jumpObstacleSince = now
        jumpTried = {}
    end
    if now < jumpNextAttempt or now - jumpObstacleSince < jumpObstacleWaitMs then return end
    local kind = chooseJump(current, selected, tile, obstacle)
    turn(selected.dir)
    say(kind == "up" and 'Jump up' or 'Jump down')
    -- falha SEM mensagem de 'nao consegue usar jump' pode ser so exhaust: repete o mesmo tipo (ate 2x) antes de trocar
    jumpFails[kind] = (jumpFails[kind] or 0) + 1
    if not jumpStrong or jumpFails[kind] >= 2 then jumpTried[kind] = true end
    if jumpTried.up and jumpTried.down then jumpTried = {}; jumpFails = {} end   -- as duas falharam: recomeca
    jumpAttempt = {key = obstacle, kind = kind, at = now}
    jumpNextAttempt = now + jumpCooldownMs
end

-- Macro para Auto Jump (F e WASD)
Jump.autoJump = macro(10, function()
    -- Verifica se o Auto Jump está ativado no storage
    if not storage.autoJumpEnabled then
        resetHeldJump()
        return -- Não faz nada se o Auto Jump estiver desativado
    end

    -- Auto Jump com a tecla F
    if isKeyPressed(Jump.tecla) then
        if storage.jumps then
            Jump.actual = Jump.findJump()
            Jump.Pos = Jump.actual.pos
            Jump.tile = g_map.getTile(Jump.Pos)
            if Jump.tile then
                local distance = getDistanceBetween(Jump.Pos, pos())
                Jump.tile:setText(Jump.actual.jumpTo, "green")
                if distance >= 1 then
                    if not Jump.waitToWalk and autoWalk(Jump.Pos, 1) then
                        Jump.waitToWalk = true
                    end
                    Jump.goUse(Jump.Pos)
                else
                    g_game.turn(Jump.actual.direction)
                    say('Jump "' .. Jump.actual.jumpTo:split(" ")[2])
                    say(Jump.actual.jumpTo)
                end
            end
        end
    end

    -- F keeps its existing saved-jump behavior and takes priority over held WASD.
    if isKeyPressed(Jump.tecla) then resetHeldJump(); return end
    updateHeldJump()
end)

-- Configuração da UI para ativar/desativar o Save Jump
local saveJumpButton = createJumpWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: SAVE JUMP
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

storage.ativarSalto = storage.ativarSalto == true
saveJumpButton.title:setOn(storage.ativarSalto)
Jump.saveMark.setOn(storage.ativarSalto)
saveJumpButton.title.onClick = function(widget)
    storage.ativarSalto = not storage.ativarSalto
    widget:setOn(storage.ativarSalto)
    Jump.saveMark.setOn(storage.ativarSalto)
end