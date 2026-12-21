-- Arquivo mesclado em 2026-12-05 (organizacao): zAuto Escadas.lua, zz_JaakunaEscadas.lua. Cada parte roda isolada; os arquivos originais estao em history\20261205-organizar-kakashi.

-- ======================== zAuto Escadas.lua ========================
(function()
    -- Compatibilidade NTO Ultimate: nao depende de setupUI antigo para o icone.
    -- Reutiliza setupUI quando disponivel, como no bot original.
    local function createStairsWidget(layout)
        if type(setupUI) == "function" then
            return setupUI(layout)
        end

        if not g_ui or type(g_ui.loadUIFromString) ~= "function" then
            error("Auto Escadas: API de criacao de interface indisponivel")
        end

        local parentWidget = (G and G.botContext and G.botContext.panel) or panel
        if not parentWidget and modules and modules.game_bot then
            parentWidget = modules.game_bot.contentsPanel
        end
        if not parentWidget and type(g_ui.getRootWidget) == "function" then
            parentWidget = g_ui.getRootWidget()
        end
        if not parentWidget then
            error("Auto Escadas: painel para criar a interface indisponivel")
        end

        local widget = g_ui.loadUIFromString(layout, parentWidget)
        if not widget then
            error("Auto Escadas: falha ao criar o botao AUTO ESCADA")
        end
        widget.botWidget = true
        return widget
    end

    EscadaIcon = createStairsWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: AUTO ESCADA
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

    storage.escadaAtivo = storage.escadaAtivo or false
    EscadaIcon.title:setOn(storage.escadaAtivo)

    EscadaIcon.title.onClick = function(widget)
        storage.escadaAtivo = not storage.escadaAtivo
        widget:setOn(storage.escadaAtivo)
    end


    --Escadas
    Stairs = {}

    -- Pause only this controller after changing floor; manual walking stays available.
    local stairsFloorPauseMs = 800
    local stairsResumeAt = 0

    Stairs.checkTile = function(tile)
        if (not tile) then return; end

        local tilePos = tile:getPosition();

        if (not tilePos) then return; end

        -- if (not tile:isWalkable()) then return; end

        local tileItems = tile:getItems();

        for _, item in ipairs(tileItems) do
            if excludeIds[item:getId()] then return; end
        end

        for _, item in ipairs(tileItems) do
            if stairsIds[item:getId()] then return true; end
        end

        -- if stairsIds[topThing:getId()] then
        -- return true;
        -- end

        local cor = g_map.getMinimapColor(tilePos);
        if (cor >= 210 and cor <= 213 and not tile:isPathable() and tile:isWalkable()) then
            return true;
        end
    end

    Stairs.postostring = function(pos)
        return pos.x .. "," .. pos.y .. "," .. pos.z;
    end

    Stairs.getDistance = function(p1, p2)

        local distx = math.abs(p1.x - p2.x);
        local disty = math.abs(p1.y - p2.y);

        return math.sqrt(distx * distx + disty * disty);
    end

    Stairs.nextPosition = {
        {x = 0, y = -1},
        {x = 1, y = 0},
        {x = 0, y = 1},
        {x = -1, y = 0},
        {x = 1, y = -1},
        {x = 1, y = 1},
        {x = -1, y = 1},
        {x = -1, y = -1}
    }

    Stairs.getPosition = function(pos, dir)
        local nextPos = Stairs.nextPosition[dir + 1]

        pos.x = pos.x + nextPos.x
        pos.y = pos.y + nextPos.y

        return pos
    end

    Stairs.reverseDirection = {
        2,
        3,
        0,
        1,
        6,
        7,
        4,
        5
    }

    function Stairs.doReverse(dir)
        return Stairs.reverseDirection[dir + 1]
    end

    Stairs.markOnThing = function(thing, color)
        if thing then
            local useThing = thing:getItems()[#thing:getItems()]
            if not useThing then
                if color == "#00FF00" then
                    thing:setText("AQUI", "green")
                elseif color == "#FF0000" then
                    thing:setText("AQUI", "red")
                else
                    thing:setText("")
                end
            else
                useThing:setMarked(color)
            end
        end
    end

    Stairs.verifyTiles = function(pos)
        pos = pos or player:getPosition();
        local nearestTile;
        local tiles = g_map.getTiles(pos.z);
        for i = 1, #tiles do
            local tile = tiles[i];
            local tilePos = tile:getPosition();
            if (tilePos) then
                local distance = Stairs.getDistance(pos, tilePos);
                if (not nearestTile or nearestTile.distance > distance) then
                    if (Stairs.checkTile(tile)) then
                        if (getDistanceBetween(tilePos, pos) <= 1 or findPath(tilePos, pos)) then   -- <= 1: tambem vale a escada em que o personagem esta em cima
                            nearestTile = {
                                tile = tile,
                                tilePos = tilePos,
                                distance = distance
                            };
                        Stairs.markOnThing(Stairs.actualTile);
                        Stairs.actualTile, Stairs.actualPos = tile, tilePos;
                        end
                    end
                end
            end
        end
        Stairs.hasVerified = true
    end

    Stairs.goUse = function(pos)
        local playerPos = player:getPosition();
        -- em cima da propria escada (ex.: acabou de descer e ficou no mesmo sqm): usa o item daqui, sem caminho
        if pos.x == playerPos.x and pos.y == playerPos.y and pos.z == playerPos.z then
            local here = g_map.getTile(playerPos);
            local thing = here and here:getTopUseThing();
            if thing then use(thing); end
            return;
        end
        local path = findPath(pos, playerPos, 100);
        if (not path) then return; end
        local kunaiThing;
        for i = 1, #path do
            if i > 5 then break; end
            local direction = path[#path - (i - 1)];
            local nextDirection = Stairs.doReverse(direction);
            playerPos = Stairs.getPosition(playerPos, nextDirection);
            local tmpTile = g_map.getTile(playerPos);
            if (tmpTile and tmpTile:isWalkable(true) and tmpTile:isPathable() and tmpTile:canShoot()) then
                kunaiThing = tmpTile:getTopThing();
            end
        end
        local tile = g_map.getTile(playerPos);
        local topThing = tile and tile:getTopUseThing();
        if (topThing) then
            use(topThing);
        -- end
        end
    end

    local standing = now;

    onPlayerPositionChange(function(newPos, oldPos)
        if newPos and oldPos and newPos.z ~= oldPos.z then
            stairsResumeAt = now + stairsFloorPauseMs
            Stairs.actualTile = nil;
            Stairs.actualPos = nil;
            Stairs.hasVerified = nil;
        end
        Stairs.tryWalk = nil;
        Stairs.tryToStep = nil;
        schedule(50, function()
            Stairs.hasVerified = nil;
        end)
    end)

    -- A atualizacao removeu modules.corelib. Nao sobrescrever a funcao global
    -- isKeyPressed, que pode ser compartilhada com outros scripts do bot.
    local function stairsKeyDown(key)
        if type(key) ~= "string" or key == "" then return false end
        if type(isKeyPressed) == "function" then
            return not not isKeyPressed(key)
        end
        if g_keyboard and type(g_keyboard.isKeyPressed) == "function" then
            return not not g_keyboard.isKeyPressed(key)
        end
        return false
    end


    g_game.disableFeature(37);

    Stairs.doWalk = function()
        local here = player:getPosition();
        local onStair = here.x == Stairs.actualPos.x and here.y == Stairs.actualPos.y;
        if (not onStair and not Stairs.tryToStep and autoWalk(Stairs.actualPos, 1)) then
            Stairs.tryToStep = true;
        end
        Stairs.goUse(Stairs.actualPos);
        Stairs.isTrying = true;
    end

    -- A verificacao mobile antiga era usada apenas em um comentario.
    -- Nao e mais necessario acessar modules._G.g_app para este controle.
    stairoff = stairoff or false

    macro(1, function()
        if not storage.escadaAtivo then
            return
        end
        if now < stairsResumeAt then return end

        if (Stairs.actualPos) then
            Stairs.actualTile = g_map.getTile(Stairs.actualPos);
        end
        -- escada escolhida ha mais de 2,5 s sem trocar de andar: esquece e escolhe de novo (nao fica preso a uma escada ruim)
        if stairoff and Stairs.actualPos then
            Stairs.chosenAt = Stairs.chosenAt or now
            if now - Stairs.chosenAt > 2500 then
                Stairs.actualTile, Stairs.actualPos, Stairs.hasVerified, Stairs.chosenAt = nil, nil, nil, nil
            end
        else
            Stairs.chosenAt = nil
        end
        if stairoff then
            -- if (not isMobile and not modules.game_walking.wsadWalking) then
            -- modules.game_textmessage.displayFailureMessage('Desative o chat para usar o auto-stairs.');
            if (Stairs.actualTile and Stairs.actualPos.z == pos().z) then
                Stairs.markOnThing(Stairs.actualTile, "#00FF00");
                Stairs.doWalk();
            elseif (not Stairs.hasVerified) or now - (Stairs.verifiedAt or 0) > 500 then
                -- sem escada: procura de novo a cada 0,5 s enquanto a tecla estiver apertada (antes travava ate dar um passo)
                Stairs.verifiedAt = now;
                Stairs.verifyTiles(pos());
            elseif now - (Stairs.warnedAt or 0) > 2000 then
                Stairs.warnedAt = now;
                modules.game_textmessage.displayFailureMessage('Sem escadas por perto.');
            end
        else
            if (Stairs.isTrying) then
                Stairs.isTrying = nil;
                player:lockWalk(100);
                for i = 1, 10 do
                    -- player:stopAutoWalk();
                    g_game.stop();
                end
            end
            Stairs.markOnThing(Stairs.actualTile);
            Stairs.hasVerified = nil;
            Stairs.actualTile = nil;
            Stairs.actualPos = nil;
        end
    end)

    local key = setDefaultTab("User")

    UI.Label()

    macro(30, function()

            -- So sobe/desce escada com a tecla configurada SENDO PRESSIONADA.
            -- Sem tecla configurada, nao faz nada (antes ficava subindo e descendo sozinho).
            -- Nunca enviar nil/espacos ao sistema de teclado.
            local hotkey = type(storage.turn) == "string" and storage.turn or ""
            if hotkey:match("^%s*$") then
                stairoff = false
            else
                -- toque curto nao se perde: a tecla vale por mais 250 ms depois de solta
                if stairsKeyDown(hotkey) then stairKeyUntil = now + 250 end
                stairoff = now < (stairKeyUntil or 0)
            end



    end)


    -- Tecla do Auto Escadas: mesmo estilo do "Capturar tecla" das Manual Keys. Clique em "Capturar tecla" e aperte a tecla
    -- (ou combinacao, ex.: Shift+W). Esc cancela; Delete/Backspace apagam a tecla. Fica em storage.turn.
    local turnPanel = setupUI([[
Panel
  height: 54
  margin-top: 4

  Label
    id: title
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    font: verdana-11px-rounded
    color: #9A9A9A
    text: Tecla de subir/descer (segure)

  Panel
    id: row
    anchors.top: title.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-top: 6
    width: 274
    height: 20

    TextEdit
      id: keyText
      anchors.top: parent.top
      anchors.left: parent.left
      width: 110
      editable: false
      text-align: center

    Button
      id: capture
      anchors.top: parent.top
      anchors.left: prev.right
      margin-left: 4
      width: 160
      height: 20
      font: verdana-11px-rounded
      text: Capturar tecla
      color: #FFCA70
]], key)

    local capturingTurn = false
    local function showTurn()
        local text = type(storage.turn) == "string" and storage.turn:gsub("%s", "") or ""
        turnPanel.row.keyText:setText(text)
        turnPanel.row.capture:setText(capturingTurn and "Aperte a tecla... (Esc cancela)" or "Capturar tecla")
        turnPanel.row.capture:setColor(capturingTurn and corText or "#FFCA70")
    end
    local function setTurn(text)
        storage.turn = text
        capturingTurn = false
        showTurn()
    end

    -- um unico onKeyPress; so age enquanto estiver capturando
    onKeyPress(function(keys)
        if not capturingTurn then return end
        local name = tostring(keys or "")
        if name == "Escape" then
            capturingTurn = false
            return showTurn()
        end
        if name == "Delete" or name == "Backspace" then return setTurn("") end
        if name == "" or name == "Ctrl" or name == "Shift" or name == "Alt" then return end   -- espera a tecla de verdade
        setTurn(name)
    end)
    turnPanel.row.capture.onClick = function()
        capturingTurn = not capturingTurn
        showTurn()
    end
    turnPanel.row.capture:setTooltip("Clique e aperte a tecla (ou combinacao, ex.: Shift+W) que sobe/desce escada enquanto estiver segurada. Esc cancela; Delete apaga a tecla.")
    showTurn()
    if ConfigsParts then ConfigsParts.add("loco", 10, turnPanel) end   -- painel CONFIGS > Movimento
    -- stairoff e compartilhado pelas macros declaradas acima (inicializado antes).
    excludeIds = excludeIds or {
        12099,
        17393
    };

    stairsIds = stairsIds or {
        1666,
        6207,
        1948,
        435,
        7771,
        5542,
        8657,
        6264,
        1646,
        1648,
        1678,
        5291,
        1680,
        6905,
        6262,
        1664,
        13296,
        1067,
        13861,
        11931,
        1949,
        6896,
        6205,
        13926,
        1947,
        12097,
        615,
        1678, -- DOOR
        8367, -- DOOR
    };

    updateIds = function()
        excludeIds = {};
        stairsIds = {};


        for _, value in ipairs(storage.stairsIds) do
            stairsIds[value.id] = true;
        end

        for _, value in ipairs(storage.excludeIds) do
            excludeIds[value.id] = true;
        end

        -- info(json.encode(storage.stairsIds));
    end

    if (not stairsIdContainer) then
        local stairsLabel = UI.Label('Escadas & Portas')
        if ConfigsParts then ConfigsParts.add("loco", 20, stairsLabel) end

        local stairsCallback = function(widget, items)
            storage.stairsIds = items;
            updateIds();
        end

        stairsIdContainer = UI.Container(stairsCallback, true);


        storage.stairsIds = storage.stairsIds or stairsIds;
        stairsIdContainer:setItems(storage.stairsIds);
        stairsIdContainer:setHeight(35);
        -- centralizado no painel CONFIGS: 10 casas de 34 px (350) dentro da largura util de 392
        stairsIdContainer:setMarginLeft(21)
        stairsIdContainer:setMarginRight(21)
        if ConfigsParts then ConfigsParts.add("loco", 21, stairsIdContainer) end

    end

    if (not excludeIdsContainer) then
        local excludeLabel = UI.Label('Ids excluidos');
        if ConfigsParts then ConfigsParts.add("loco", 30, excludeLabel) end

        local excludeCallback = function(widget, items)
            storage.excludeIds = items;
            updateIds();
        end

        excludeIdsContainer = UI.Container(excludeCallback, true);


        storage.excludeIds = storage.excludeIds or excludeIds;
        excludeIdsContainer:setItems(storage.excludeIds);
        excludeIdsContainer:setHeight(35);
        -- centralizado no painel CONFIGS: 10 casas de 34 px (350) dentro da largura util de 392
        excludeIdsContainer:setMarginLeft(21)
        excludeIdsContainer:setMarginRight(21)
        if ConfigsParts then ConfigsParts.add("loco", 31, excludeIdsContainer) end

    end

    updateIds();
end)()

-- ======================== zz_JaakunaEscadas.lua ========================
;(function()
    if ModoBot and ModoBot.pvp then return end   -- rotas Jaakuna: so no modo Farm
    -- Rotas TASK e FARM do Jaakuna Tako: a hunt e so no andar 6. Se o personagem subir uma escada sem querer (andar 5
    -- ou 4 dentro da cave, onde ficam os Tsuyoi Kyojin), desce na hora: pausa CaveBot e TargetBot,
    -- larga o alvo e anda ate a escada de descida. Nao desliga nada: depois de descer tudo volta sozinho.
    -- So age com o CaveBot ligado em uma dessas duas configs.

    local ROUTES = { TASKJaakunaTako = true, FARMJaakunaTako = true }
    local HUNT_FLOOR = 6
    local AREA = { minX = 1400, maxX = 1520, minY = 1775, maxY = 1865 }

    -- escadas de descida (mesmas da rota dos Kyojins)
    local DOWN = {
        [5] = { { x = 1474, y = 1812, z = 5 }, { x = 1441, y = 1824, z = 5 }, { x = 1438, y = 1804, z = 5 } },
        [4] = { { x = 1497, y = 1817, z = 4 }, { x = 1431, y = 1803, z = 4 } },
    }

    local ALARM_AFTER = 10000    -- preso la em cima por esse tempo: toca o alarme
    local ALARM_EVERY = 5000
    local REPEAT_WINDOW = 60000  -- subiu de novo dentro disso: pula para o proximo waypoint

    local upSince, nextAlarm, lastRescue = nil, 0, nil

    local function gap(a, b)
        return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
    end

    local function inCave(pos)
        return pos.x >= AREA.minX and pos.x <= AREA.maxX and pos.y >= AREA.minY and pos.y <= AREA.maxY
    end

    -- anda um passo em direcao a escada mais proxima que tiver caminho
    local function walkDown(pos)
        local stairs = {}
        for _, stair in ipairs(DOWN[pos.z]) do stairs[#stairs + 1] = stair end
        table.sort(stairs, function(a, b) return gap(pos, a) < gap(pos, b) end)

        -- em cima do ponto da escada sem ter descido: sai e entra de novo
        if gap(pos, stairs[1]) == 0 then
            g_game.walk(math.random(0, 3), false)
            return
        end
        -- primeiro desviando das criaturas; se estiver cercado, tenta mesmo assim
        for _, avoid in ipairs({ false, true }) do
            for _, stair in ipairs(stairs) do
                if gap(pos, stair) <= 40 and CaveBot.walkTo(stair, 40,
                    { ignoreNonPathable = true, precision = 0, ignoreCreatures = avoid, allowUnseen = true }) then
                    return
                end
            end
        end
    end

    -- sem nome: roda sempre, sem botao na interface
    macro(100, function()
        if not CaveBot.isOn() or not ROUTES[CaveBot.getCurrentProfile() or ""] then
            upSince = nil
            return
        end
        local pos = player:getPosition()

        if not (inCave(pos) and DOWN[pos.z]) then
            if upSince then
                upSince = nil
                -- subiu duas vezes seguidas: o waypoint atual deve passar pela escada, entao segue adiante
                if pos.z == HUNT_FLOOR and lastRescue and now - lastRescue < REPEAT_WINDOW then
                    local list = CaveBot.actionList
                    local index = list:getChildIndex(list:getFocusedChild())
                    local following = list:getChildByIndex(index + 1)
                    if following and following.action == "goto" then list:focusChild(following) end
                end
                lastRescue = now
            end
            return
        end

        if not upSince then
            upSince = now
            nextAlarm = now + ALARM_AFTER
            warn("[Jaakuna] subiu para o andar " .. pos.z .. ", descendo.")
        end
        -- pausa renovada a cada volta; some 1 s depois de descer
        CaveBot.delay(1000)
        if TargetBot then TargetBot.delay(1000) end
        if g_game.isAttacking() or g_game.isFollowing() then
            g_game.cancelAttackAndFollow()
        end

        if now >= nextAlarm then
            nextAlarm = now + ALARM_EVERY
            warn("[Jaakuna] ainda no andar " .. pos.z .. "! Desca manualmente.")
            pcall(playSound, "/sounds/alarm.ogg")
        end

        if not player:isWalking() then
            walkDown(pos)
        end
    end)
end)()
