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
local jumpRetryMs = 350
local jumpObstacleWaitMs = 120
local jumpFloorPauseMs = 650
local jumpNextAttempt = 0
local jumpObstacle
local jumpObstacleSince = 0
local jumpTryDown = false
local jumpDirections = {
    W = {x = 0, y = -1, dir = 0}, D = {x = 1, y = 0, dir = 1},
    S = {x = 0, y = 1, dir = 2}, A = {x = -1, y = 0, dir = 3}
}
local function resetHeldJump()
    jumpObstacle = nil
    jumpTryDown = false
end
onPlayerPositionChange(function(newPos, oldPos)
    resetHeldJump()
    if newPos and oldPos and newPos.z ~= oldPos.z then
        jumpNextAttempt = now + jumpFloorPauseMs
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
        jumpTryDown = false
    end
    if now < jumpNextAttempt or now - jumpObstacleSince < jumpObstacleWaitMs then return end
    turn(selected.dir)
    if tile and tile:getGround() and not jumpTryDown then
        say('Jump up')
        jumpTryDown = true
    else
        say('Jump down')
        jumpTryDown = false
    end
    jumpNextAttempt = now + jumpRetryMs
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