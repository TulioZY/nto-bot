setDefaultTab("User")

local sunshinz = UI.Label()
sunshinz:setColor(corText)
sunshinz:setText("~~ Sunshins ~~")

local bugMap = {};
bugMap.isKeyPressed = modules.corelib.g_keyboard.isKeyPressed;

--[[ DASH KUNAI + SUNSHIN MOUSE vFinal ]]--
local kunaiID = 7382
local kunaiCooldown = false
local lastSunshinTime = 0
local cooldownTime = 1500
local minDist = 1

-- Registra o cooldown real via mensagem laranja "Sunshin"
onTalk(function(name, level, mode, text, channelId, pos)
    if name ~= player:getName() then return end
    text = text:lower()
    if text == text:find("Sunshin") then
        lastSunshinTime = now
        kunaiCooldown = true
        schedule(cooldownTime, function() kunaiCooldown = false end)
    end
end)

-- Distâncias máximas
local maxRange = {
    horizontal = 7,
    vertical = 5,
    diagonal = 5
}

-- Direções principais e diagonais (WASD + combinadas)
local directions = {
    W = {x = 0, y = -1, dir = 0},
    D = {x = 1, y = 0, dir = 1},
    S = {x = 0, y = 1, dir = 2},
    A = {x = -1, y = 0, dir = 3}
}

-- Detectar teclas combinadas para diagonais
local function getActiveDirection()
    local pressed = {}
    for key, dir in pairs(directions) do
        if g_keyboard.isKeyPressed(key) then
            table.insert(pressed, key)
        end
    end

    if #pressed == 2 then
        local k1, k2 = pressed[1], pressed[2]
        local dx = directions[k1].x + directions[k2].x
        local dy = directions[k1].y + directions[k2].y
        return {x = dx, y = dy, dir = directions[k1].dir or 0}
    elseif #pressed == 1 then
        return directions[pressed[1]]
    end
    return nil
end

-- Função para buscar o ponto mais distante possível dentro do limite permitido
local function getFarthestPos(origin, direction)
    for dist = maxRange.horizontal, minDist, -1 do
        local offsetX = direction.x * dist
        local offsetY = direction.y * dist

        if math.abs(offsetX) <= maxRange.horizontal and math.abs(offsetY) <= maxRange.vertical then
            local target = {x = origin.x + offsetX, y = origin.y + offsetY, z = origin.z}
            local tile = g_map.getTile(target)
            if tile and g_map.isSightClear(origin, target) then
                return tile
            end
        end
    end
    return nil
end

-- Macro principal de dash com teclas (WASD)
macro(100, "Sunshin Dash", function()
    if g_game.isAttacking() or modules.game_console:isChatEnabled() or kunaiCooldown then return end

    local dir = getActiveDirection()
    if dir then
        turn(dir.dir)
        local playerPos = pos()
        local tile = getFarthestPos(playerPos, dir)
        if tile then
            useWith(kunaiID, tile:getTopUseThing())
        end
    end
end)

-- Calcular posição máxima baseada no clique do mouse
local function getMaxMousePos(from, to)
    local dx, dy = to.x - from.x, to.y - from.y
    local angle = math.atan2(dy, dx)
    for dist = maxRange.horizontal, minDist, -1 do
        local offsetX = math.floor(math.cos(angle) * dist + 0.5)
        local offsetY = math.floor(math.sin(angle) * dist + 0.5)

        if math.abs(offsetX) <= maxRange.horizontal and math.abs(offsetY) <= maxRange.vertical then
            local newPos = {x = from.x + offsetX, y = from.y + offsetY, z = from.z}
            local tile = g_map.getTile(newPos)
            if tile and g_map.isSightClear(from, newPos) then
                return tile
            end
        end
    end
    return nil
end

-- Macro do mouse (clique direito ou botão do meio)
macro(50, "Sunshin Mouse", function()
    if kunaiCooldown then return end
    if g_mouse.isPressed(7) then
        local tile = getTileUnderCursor()
        local playerPos = pos()
        if tile then
            local mousePos = tile:getPosition()
            local dx = math.abs(mousePos.x - playerPos.x)
            local dy = math.abs(mousePos.y - playerPos.y)

            if dx <= maxRange.horizontal and dy <= maxRange.vertical then
                -- Dentro do alcance, usa exatamente onde clicou
                useWith(kunaiID, tile:getTopUseThing())
            else
                -- Fora do alcance, busca o ponto mais distante possível dentro do limite
                local farTile = getMaxMousePos(playerPos, mousePos)
                if farTile then
                    useWith(kunaiID, farTile:getTopUseThing())
                end
            end

        end
    end
end)


