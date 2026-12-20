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

-- Escada de PISAR (caminhavel mas fora do pathfinding): o "use" a distancia desvia dela e ainda puxa o personagem
-- de volta quando ela esta na area varrida. O BugMap nunca da use nesse tile e, com ela a ate 2 sqm na direcao
-- apertada, deixa a caminhada normal passar por cima.
local function stairCheck(tile)       -- definida uma vez (sem criar funcao a cada chamada)
    if not tile:isWalkable() or tile:isPathable() then return false end
    if type(Stairs) == "table" and type(Stairs.checkTile) == "function" and Stairs.checkTile(tile) then return true end
    local where = tile:getPosition()
    local color = where and g_map.getMinimapColor(where)
    return type(color) == "number" and color >= 210 and color <= 213
end

-- resultado guardado por posicao durante o mesmo instante (o mesmo tile e consultado varias vezes por tick)
local stairCache, stairCacheAt = {}, -1
local function isWalkStairAt(where)
    if now ~= stairCacheAt then stairCache, stairCacheAt = {}, now end
    local key = (where.x * 4096 + where.y) * 16 + where.z
    local cached = stairCache[key]
    if cached ~= nil then return cached end
    local tile = g_map.getTile(where)
    local found = false
    if tile then
        local ok, result = pcall(stairCheck, tile)
        found = ok and result == true
    end
    stairCache[key] = found
    return found
end

local function sign(n)
    if n > 0 then return 1 elseif n < 0 then return -1 end
    return 0
end

-- distancia (em sqm) ate a primeira escada de pisar na linha da direcao apertada, ate `limit`; nil se nao houver
local function walkStairDistance(config, pos, limit)
    local dx, dy = sign(config.x), sign(config.y)
    for i = 1, limit do
        if isWalkStairAt({x = pos.x + dx * i, y = pos.y + dy * i, z = pos.z}) then return i end
    end
    return nil
end

-- escada de pisar dentro de um "cone" a frente da direcao apertada (ate 8 sqm a frente, ate 2 sqm de lado):
-- o BugMap anda ate ela em vez de contornar. Devolve a mais proxima (frente + 2 x lado).
local function findStairInCone(config, pos)
    local dx, dy = sign(config.x), sign(config.y)
    local best, bestScore
    for f = 1, 8 do
        for l = -2, 2 do
            local ox, oy
            if dx ~= 0 and dy ~= 0 then
                ox, oy = (f + l) * dx, (f - l) * dy
            elseif dx ~= 0 then
                ox, oy = f * dx, l
            else
                ox, oy = l, f * dy
            end
            local where = {x = pos.x + ox, y = pos.y + oy, z = pos.z}
            local score = f + math.abs(l) * 2
            if (not bestScore or score < bestScore) and isWalkStairAt(where) then
                best, bestScore = {pos = where, front = f, side = l}, score
            end
        end
    end
    return best
end

local lastStairWalk, lastFloor, stairHoldUntil = 0, nil, 0
-- a procura no cone so e refeita ao mudar de posicao ou direcao, ou a cada 250 ms (a escada nao se move)
local coneKey, coneAt, coneResult = nil, -1000, nil
local function stairInCone(config, pos, keyName)
    local key = keyName .. pos.x .. "," .. pos.y .. "," .. pos.z
    if key ~= coneKey or now - coneAt >= 250 then
        coneKey, coneAt = key, now
        coneResult = findStairInCone(config, pos)
    end
    return coneResult
end

local function tryMove(targetPos)
    local tile = g_map.getTile(targetPos)
    if tile and isTileFree(tile) and not isWalkStairAt(targetPos) then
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
    if tile and isWalkStairAt(xyz) then return false end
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
            -- escada de pisar na linha: o BugMap nao passa dela (o caminho contornaria pelas laterais).
            --   ate 2 sqm: fica quieto e a caminhada normal pisa nela; mais longe: so vai ate 2 sqm antes dela.
            if lastFloor ~= pos.z then            -- trocou de andar: nao volta para a escada de chegada
                if lastFloor then stairHoldUntil = now + 1500 end
                lastFloor = pos.z
            end
            local near = now >= stairHoldUntil and stairInCone(config, pos, key)
            if near then
                if near.side == 0 and near.front <= 2 then break end       -- logo a frente: caminhada normal pisa nela
                if now - lastStairWalk > 250 or not player:isWalking() then
                    lastStairWalk = now
                    local okWalk, walking = pcall(autoWalk, near.pos, 12, {ignoreNonPathable = true, precision = 0})
                    if okWalk and walking then break end
                elseif player:isWalking() then
                    break
                end
            end
            local stairAt = walkStairDistance(config, pos, 8)
            if stairAt and (stairAt <= 2 or config.diagonal) then break end
            if stairAt and stairAt <= 7 then
                local steps = stairAt - 2
                moveCharacter({x = sign(config.x) * steps, y = sign(config.y) * steps}, pos)
                break
            end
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
