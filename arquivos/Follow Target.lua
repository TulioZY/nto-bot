-- Follow Target / Follow Player - Guren ZY
-- Based on Victor Neox's original Follow Attack implementation (victorneox).
-- FINAL / v23 estavel: aproximacao de escadas de pisar otimizada.
-- Preserva Jump, Levitate/exhaust, Follow por Use e prioridade manual.
-- Versao definitiva (base v23): sem diagnosticos, sem gravacao em TXT.
-- Mantem a movimentacao normal e a pausa manual de 500 ms.
local FollowSafety = {}
local LAST_SEEN_APPROACH_LIMIT = 12 -- busca curta; nao vaguear pelo mapa
local RECOVERY_SEARCH_MS = 3300
local TRANSITION_RETRY_MS = 180
local MAX_STAIR_ATTEMPTS = 6
local FOLLOW_JUMP_RETRY_MS = 500
local FOLLOW_JUMP_MAX_WINDOW_MS = 3800
local FOLLOW_JUMP_MAX_SENDS = 6
local FLOOR_REENTRY_GUARD_MS = 800

-- Chamadas de diagnostico neutralizadas para preservar integralmente
-- a ordem de execucao e as condicoes das rotinas testadas na v23.
-- Sem arquivos, callbacks de log ou mensagens no cliente.
local function followLogPos(p)
    if not p then return '-' end
    return tostring(p.x or '?')..','..tostring(p.y or '?')..','..tostring(p.z or '?')
end
local function followLogAdd(...) end
local function followLogSnapshot(...) end
local function followLogTile(...) end
local function followDebug(...) end

-- Reconhece escadas normais e itens configurados no Auto Escadas.
-- Nao depende apenas da cor 210 nem de tile:isPathable().
local knownStairIds = {
    [1666]=true,[6207]=true,[435]=true,[7771]=true,
    [5542]=true,[8657]=true,[6264]=true,[1646]=true,[1648]=true,
    [1678]=true,[5291]=true,[1680]=true,[6905]=true,[6262]=true,
    [1664]=true,[13296]=true,[13861]=true,
    [11931]=true,[1949]=true,[6896]=true,[6205]=true,
    [13926]=true,[1947]=true,[12097]=true,[615]=true,
    [13369]=true, -- Escada confirmada no cliente atualizado
}
local function stairTileAt(p)
    if not p or not g_map then return nil end
    local tile = g_map.getTile(p)
    if not tile then return nil end
    -- Use the same detector as Auto Escadas whenever that script is loaded.
    if type(Stairs)=='table' and type(Stairs.checkTile)=='function' then
        local ok, matched=pcall(Stairs.checkTile,tile)
        if ok and matched then return tile end
    end
    local color = g_map.getMinimapColor(p)
    if type(color)=='number' and color>=210 and color<=213 then return tile end
    if type(tile.getItems) ~= 'function' then return nil end
    for _,item in ipairs(tile:getItems() or {}) do
        local id = item:getId()
        -- Itens do Follow customizado sao tratados pelo seu proprio handler.
        if id~=1948 and id~=1067 and id~=595 and id~=1080 and id~=386 and id~=8367
           and (knownStairIds[id] or (type(stairsIds)=='table' and stairsIds[id]==true)) then
            return tile
        end
        if id~=1948 and id~=1067 and id~=595 and id~=1080 and id~=386 and id~=8367
           and storage and type(storage.stairsIds)=='table' then
            for _, entry in ipairs(storage.stairsIds) do
                if (type(entry)=='table' and entry.id==id) or entry==id then return tile end
            end
        end
    end
    return nil
end
-- Use the actual staircase item when present. getTopUseThing() may be the ground
-- and not the staircase item, especially on the updated client.
local function stairItemAt(position)
    local tile=stairTileAt(position)
    if not tile or type(tile.getItems)~='function' then return nil end
    for _, item in ipairs(tile:getItems() or {}) do
        local id=item:getId()
        if knownStairIds[id] or (type(stairsIds)=='table' and stairsIds[id]==true) then
            return item
        end
        if storage and type(storage.stairsIds)=='table' then
            for _,e in ipairs(storage.stairsIds) do
                if e==id or (type(e)=='table' and e.id==id) then return item end
            end
        end
    end
    return nil
end

-- O tile de pisar pode ficar sem itens visiveis quando o alvo muda de piso.
-- Guarde a classificacao quando o mapa ainda expõe o item.
-- Uma entrada de escada de pisar e frequentemente caminhavel, mas
-- nao entra no pathfinding comum. Esse sinal nao depende do ID da sprite.
local function walkStairGeometry(position)
    if not position or not g_map or type(g_map.getTile)~='function' then return false end
    local tile=g_map.getTile(position)
    if not tile or type(tile.isWalkable)~='function' or
       type(tile.isPathable)~='function' then return false end
    local okW,walk=pcall(function() return tile:isWalkable() end)
    local okP,path=pcall(function() return tile:isPathable() end)
    return okW and walk==true and okP and path==false
end

-- A geometria deve ser associada a um tile de escada detectado; nao
-- transformar todo tile com pathable=false em uma escada no Follow normal.
local function isWalkOnlyStair(position)
    return position and stairTileAt(position)~=nil and walkStairGeometry(position) or false
end

local function isWalkEntryStair(p)
    return isWalkOnlyStair(p)
end

local function findStairNear(p, forward)
    if not p then return nil end
    if stairTileAt(p) then return {x=p.x,y=p.y,z=p.z} end
    -- A preferencia e a casa em frente ao ultimo sentido do alvo.
    if forward then
        local q={x=p.x+forward[1],y=p.y+forward[2],z=p.z}
        if stairTileAt(q) then return q end
    end
    -- Escadas adjacentes sao evidencias fracas quando o alvo apenas sumiu.
    -- So servem em transicoes de piso CONFIRMADAS, nao em invisibilidade.
    for dx=-1,1 do
        for dy=-1,1 do
            if dx~=0 or dy~=0 then
                local q={x=p.x+dx,y=p.y+dy,z=p.z}
                if stairTileAt(q) then return q end
            end
        end
    end
    return nil
end
local function rememberStair(f, targetPos)
    if not targetPos or targetPos.z~=posz() then return end
    local facing={ [0]={0,-1},[1]={1,0},[2]={0,1},[3]={-1,0} }
    local d=facing[f.lastTargetDir]
    local candidate
    if stairTileAt(targetPos) then
        candidate={x=targetPos.x,y=targetPos.y,z=targetPos.z}
    elseif d then
        local ahead={x=targetPos.x+d[1],y=targetPos.y+d[2],z=targetPos.z}
        if stairTileAt(ahead) then candidate=ahead end
    end
    if candidate then
        f.stairHint={position=candidate,seenAt=now,walkOnly=isWalkEntryStair(candidate)}
    elseif f.stairHint and now-(f.stairHint.seenAt or 0)>1000 then
        f.stairHint=nil
    end
end

-- Candidate staircase near the target's last observed position.
-- Prefer a tile actually occupied by the target, then its observed movement
-- vector, then a cached hint. Do not pick an arbitrary nearby staircase when
-- disappearance might be invisibility.
local function likelyStair(f, last, confirmedFloor)
    if not last then return nil end
    if stairTileAt(last) then return {x=last.x,y=last.y,z=last.z} end
    local previous=f.previousTargetPos
    local dx,dy=0,0
    if previous and previous.z==last.z then
        dx=last.x-previous.x; dy=last.y-previous.y
        dx=dx>0 and 1 or (dx<0 and -1 or 0)
        dy=dy>0 and 1 or (dy<0 and -1 or 0)
    end
    if dx==0 and dy==0 then
        local dirs={[0]={0,-1},[1]={1,0},[2]={0,1},[3]={-1,0}}
        local d=dirs[f.lastTargetDir]
        if d then dx,dy=d[1],d[2] end
    end
    if dx~=0 or dy~=0 then
        local ahead={x=last.x+dx,y=last.y+dy,z=last.z}
        if stairTileAt(ahead) then return ahead end
    end
    if f.stairHint and now-(f.stairHint.seenAt or 0)<=1700 then
        local h=f.stairHint.position
        if h and h.z==last.z and getDistanceBetween(h,last)<=1 then
            return {x=h.x,y=h.y,z=h.z}
        end
    end
    -- O alvo realmente mudou de piso, mas uma sprite nova pode nao estar
    -- registrada nas listas e nem usar a cor 210. Buscar SOMENTE entre o
    -- ultimo tile observado e a continuacao cardinal do movimento visto.
    -- Exigir a mesma assinatura fisica (walkable e nao-pathable) evita
    -- transformar um desaparecimento por invisibilidade em escada.
    if confirmedFloor then
        local known=findStairNear(last,nil)
        if known then return known end
        local candidates={}
        if dx~=0 or dy~=0 then
            candidates[#candidates+1]={x=last.x+dx,y=last.y+dy,z=last.z}
        end
        candidates[#candidates+1]={x=last.x,y=last.y,z=last.z}
        for _,candidate in ipairs(candidates) do
            if walkStairGeometry(candidate) then
                if f==FollowAttack then followLogAdd('ESCADA_GEOMETRIA_SEM_ID',
                    'tile='..followLogPos(candidate),nil,true) end
                return candidate
            end
        end
    end
    return nil
end

-- Stronger evidence than mere disappearance: target moved recently toward a
-- blocked tile, on the same floor, with no recognized staircase there.
local function plausibleJumpObstacle(f,p)
    if not p or not f.lastTargetMovedAt or now-f.lastTargetMovedAt>1600 then return false end
    if getDistanceBetween(pos(),p)>LAST_SEEN_APPROACH_LIMIT then return false end
    local directions={ [0]={0,-1},[1]={1,0},[2]={0,1},[3]={-1,0} }
    local d=directions[f.lastTargetDir]
    if not d then return false end
    local ahead={x=p.x+d[1],y=p.y+d[2],z=p.z}
    if stairTileAt(ahead) then return false end
    local tile=g_map.getTile(ahead)
    if not tile or type(tile.isWalkable)~='function' then return false end
    local ok,walkable=pcall(function()return tile:isWalkable()end)
    if not ok or walkable~=false then return false end
    -- Do not infer jump merely because an enemy vanished beside a wall.
    -- Require observed movement in the facing direction immediately beforehand.
    local from=f.previousTargetPos
    if not from or from.z~=p.z then return false end
    return (p.x-from.x)*d[1]+(p.y-from.y)*d[2]>0
end

-- Descidas podem ocorrer por bordas sem um tile solido a frente. A
-- heuristica anterior so reconhecia parede (Jump Up), deixando Jump Down
-- sem oportunidade de execucao. Inferir descida SOMENTE se houve passo
-- cardinal real e recente imediatamente antes do desaparecimento.
local function likelyJumpDownAtDisappearance(f,last)
    if not f or not last or not f.lostAt or not f.lastVisibleAt then return false end
    -- Nao usar so o desaparecimento: exigir perda recente e borda verificavel.
    if f.lostAt-f.lastVisibleAt>1100 then return false end
    if getDistanceBetween(pos(),last)>6 then return false end
    local headings={}
    local observedStep=false
    local prev=f.previousTargetPos
    if prev and prev.z==last.z and f.lastTargetMovedAt
       and f.lostAt-f.lastTargetMovedAt<=1500 then
        local dx,dy=last.x-prev.x,last.y-prev.y
        if math.abs(dx)+math.abs(dy)==1 then
            observedStep=true
            headings[#headings+1]={dx,dy}
        end
    end
    -- Quando o alvo usa Jump parado, pode nao haver evento de caminhada.
    -- Uma direcao conhecida so conta se a borda tiver geometria verificavel.
    local dirs={[0]={0,-1},[1]={1,0},[2]={0,1},[3]={-1,0}}
    local face=dirs[f.lastTargetDir]
    if face and (not observedStep or headings[1][1]~=face[1] or headings[1][2]~=face[2]) then
        headings[#headings+1]=face
    end
    for _,d in ipairs(headings) do
        local ahead={x=last.x+d[1],y=last.y+d[2],z=last.z}
        if not stairTileAt(ahead) then
            local tile=g_map and g_map.getTile(ahead)
            if tile then
                if type(tile.getGround)=='function' then
                    local ok,ground=pcall(function() return tile:getGround() end)
                    if ok and ground==nil then return true end
                end
            elseif observedStep and f.lostAt-(f.lastTargetMovedAt or 0)<=650
                   and f.lostAt-f.lastVisibleAt<=500 then
                -- Tile ausente sozinho pode ser area fora do mapa. So considerar
                -- borda sem tile quando houve movimento cardinal muito recente.
                return true
            end
        end
    end
    return false
end

-- Um alvo pode pisar na escada no PRIMEIRO tile apos a ultima posicao
-- visivel. O item e o ID da escada podem nao estar expostos nessa hora.
-- Fazer no maximo uma tentativa fisica curta, sem Use nem salto cego,
-- requerendo movimento observado em direcao cardinal e tile caminhavel.
local function inferWalkStairAhead(f,last)
    if not f or not last or not f.lostAt or not f.previousTargetPos
       or not f.lastTargetMovedAt or not f.lastVisibleAt then return nil end
    if f.lostAt-f.lastTargetMovedAt>1100 or
       f.lostAt-f.lastVisibleAt>750 then return nil end
    local prev=f.previousTargetPos
    if prev.z~=last.z then return nil end
    local dx,dy=last.x-prev.x,last.y-prev.y
    if math.abs(dx)+math.abs(dy)~=1 then return nil end
    local candidate={x=last.x+dx,y=last.y+dy,z=last.z}
    if not g_map then return nil end
    local tile=g_map.getTile(candidate)
    if not tile or type(tile.isWalkable)~='function' then return nil end
    local ok,walkable=pcall(function() return tile:isWalkable() end)
    if not ok or walkable~=true then return nil end
    if type(tile.hasCreature)=='function' then
        local good,occupied=pcall(function()return tile:hasCreature()end)
        if good and occupied then return nil end
    end
    return candidate
end

-- Evidencia de escada de pisar: alvo foi visto andando para O tile
-- da escada imediatamente antes de desaparecer. Isso nao depende do ID.
local function targetSteppedOntoStair(f, last, stair)
    if not f.lastTargetMovedAt or now-f.lastTargetMovedAt>1250 then return false end
    if not last or not stair or not f.previousTargetPos then return false end
    local prev=f.previousTargetPos
    if prev.z~=last.z or last.z~=stair.z then return false end
    if last.x~=stair.x or last.y~=stair.y then return false end
    return math.abs(last.x-prev.x)+math.abs(last.y-prev.y)==1
end

-- O deslocamento ate a ultima casa leva tempo. Use a evidencia
-- salva no instante da perda de visibilidade (nao o relogio atual).
local function jumpEvidenceAtDisappearance(f, last)
    if not f.lostAt or not last then return false end
    local dirs={[0]={0,-1},[1]={1,0},[2]={0,1},[3]={-1,0}}
    local prev=f.previousTargetPos
    local dir=nil
    -- A direcao de um movimento OBSERVADO tem prioridade.
    if prev and prev.z==last.z and f.lastTargetMovedAt
       and f.lostAt-f.lastTargetMovedAt<=2200 then
        local dx,dy=last.x-prev.x,last.y-prev.y
        if math.abs(dx)>math.abs(dy) then dir=dx>0 and 1 or 3
        elseif dy~=0 then dir=dy>0 and 2 or 0 end
    end
    -- Alguns Jumps ocorrem com o alvo parado diante da parede, sem evento
    -- de caminhada entre a ultima posicao e o desaparecimento. Aceitar
    -- a direcao realmente observada SOMENTE se a parede for solida e o
    -- alvo tiver sido visto imediatamente antes da perda de visibilidade.
    local weakHeading=false
    if dir==nil and type(f.lastTargetDir)=='number' and f.lastVisibleAt
       and f.lostAt-f.lastVisibleAt<=650 then
        dir=f.lastTargetDir
        weakHeading=true
    end
    local function solidWallAhead(direction)
        if not dirs[direction] then return false end
        local wall={x=last.x+dirs[direction][1],y=last.y+dirs[direction][2],z=last.z}
        if stairTileAt(wall) then return false end
        local tile=g_map.getTile(wall)
        if not tile or type(tile.isWalkable)~='function' then return false end
        local ok,walkable=pcall(function()return tile:isWalkable()end)
        return ok and walkable==false
    end
    if not weakHeading and solidWallAhead(dir) then return true end
    -- O alvo pode ter CAMINHADO numa direcao e depois GIRADO para a parede
    -- antes de saltar. Nesse caso o movimento observado nao aponta para ela.
    local facingRecent=type(f.lastTargetDir)=='number' and f.lastVisibleAt
        and f.lostAt-f.lastVisibleAt<=650
    if facingRecent and getDistanceBetween(pos(),last)<=6
       and solidWallAhead(f.lastTargetDir) then return true end
    return false
end

setDefaultTab("Macros")
local FollowATK = UI.Label()
FollowATK:setColor(corText)
FollowATK:setText(" ~~ Follow Attack ~~ ")

local directionToOtherFloor
local function createFollow(playerMode)
    local f = {
        targetId = nil,

        obstaclesQueue = {},

        obstacleWalkTime = 0,
        currentTargetId = nil,
        keyToClearTarget = 'Escape',

        walkDirTable = {
            [0] = {'y', -1},
            [1] = {'x', 1},
            [2] = {'y', 1},
            [3] = {'x', -1},
        },

        flags = {
            ignoreNonPathable = true,
            precision = 0,
            ignoreCreatures = true
        },

        jumpSpell = {
            up = 'jump up',
            down = 'jump down'
        },

        defaultItem = 1111,

        defaultSpell = 'skip',

        maxJumpAttempts = 3,

        customIds = {
            {
                id = 1948,
                castSpell = false
            },
            {
                id = 595,
                castSpell = false
            },
            {
                id = 1067,
                castSpell = false
            },
            {
                id = 1080,
                castSpell = false
            },
            {
                id = 386,
                castSpell = true
            },
        }
    };

    f.distanceFromPlayer = function(position)
        local distx = math.abs(posx() - position.x);
        local disty = math.abs(posy() - position.y);

        return math.sqrt(distx * distx + disty * disty);
    end

    f.walkToPathDir = function(path)
        if (path and path[1] ~= nil) then
            g_game.walk(path[1], false);
        end
    end

    f.getDirection = function(playerPos, direction)
        return FollowSafety.direction(playerPos, direction);
    end

    f.checkItemOnTile = function(tile, table)
        if (not tile) then return nil end;
        for _, item in ipairs(tile:getItems()) do
            local itemId = item:getId();
            for _, itemSelected in ipairs(table) do
                if (itemId == itemSelected.id) then
                    return itemSelected;
                end
            end
        end
        return nil;
    end

    f.checkIfWentToCustomId = function(creature, newPos, oldPos, scheduleTime)
        local tile = g_map.getTile(oldPos);

        local customId = f.checkItemOnTile(tile, f.customIds);

        if (not customId) then return; end

        if (not scheduleTime) then
            scheduleTime = 0;
        end

        FollowSafety.schedule(f, scheduleTime, function()
            if (oldPos.z == posz() or #f.obstaclesQueue > 0) then
                f.enqueue({
                    oldPos = oldPos,
                    newPos = newPos,
                    tilePos = oldPos,
                    customId = customId,
                    tile = g_map.getTile(oldPos),
                    isCustom = true
                });
            end
        end);
        return true
    end

    f.checkIfWentToStair = function(creature, newPos, oldPos, confirmedFloor)
        if not oldPos then return false end
        local stairPos=likelyStair(f,oldPos,confirmedFloor)
        if not stairPos then return false end
        local isPhysicalStep=(confirmedFloor and walkStairGeometry(stairPos))
            or isWalkEntryStair(stairPos)
            or (f.stairHint and f.stairHint.walkOnly
                and f.stairHint.position.x==stairPos.x
                and f.stairHint.position.y==stairPos.y
                and f.stairHint.position.z==stairPos.z)
            or targetSteppedOntoStair(f,oldPos,stairPos)
        f.enqueue({
            oldPos=oldPos, newPos=newPos, tilePos=stairPos,
            approachPos=oldPos, isStair=true, attempts=0,
            confirmedFloor=(confirmedFloor==true),
            walkOnly=isPhysicalStep
        })
        followDebug(f,'escada_na_fila',stairPos.x..','..stairPos.y..','..stairPos.z)
        return true
    end

    f.checkIfWentToDoor = function(creature, newPos, oldPos)
        if (f.obstaclesQueue[1] and f.distanceFromPlayer(newPos) < f.distanceFromPlayer(oldPos)) then return; end

        if (math.abs(newPos.x - oldPos.x) == 2 or math.abs(newPos.y - oldPos.y) == 2) then

            local doorPos = {
                z = oldPos.z
            }

            local directionX = oldPos.x - newPos.x
            local directionY = oldPos.y - newPos.y

            if math.abs(directionX) > math.abs(directionY) then

                if directionX > 0 then
                    doorPos.x = newPos.x + 1
                    doorPos.y = newPos.y
                else
                    doorPos.x = newPos.x - 1
                    doorPos.y = newPos.y
                end
            else
                if directionY > 0 then
                    doorPos.x = newPos.x
                    doorPos.y = newPos.y + 1
                else
                    doorPos.x = newPos.x
                    doorPos.y = newPos.y - 1
                end
            end

            local doorTile = g_map.getTile(doorPos);

            if not doorTile then return end
        -- Preserve each mode's existing door predicate until real-game validation.
        local rejectPath = doorTile:isPathable()
        if playerMode then rejectPath = not rejectPath end
        if rejectPath or doorTile:isWalkable() then return end

            f.enqueue({
                newPos = newPos,
                tilePos = doorPos,
                tile = doorTile,
                isDoor = true,
            });
        end
    end

    f.checkifWentToJumpPos = function(creature, newPos, oldPos)
        if not oldPos then return false end
        local spell, confirmed = nil, false
        if newPos and newPos.z~=oldPos.z then
            spell = newPos.z<oldPos.z and f.jumpSpell.up or f.jumpSpell.down
            confirmed=true
        elseif f.lastJumpSpell and now-(f.lastJumpSpellAt or 0)<1600 then
            spell=f.lastJumpSpell
            confirmed=true
        elseif f.jumpObstacleHint and now-f.jumpObstacleHint<=500 then
            -- Controlled fallback only after observing approach toward a blocked tile.
            -- The actual direction is unknown; at most one up and one down attempt.
            spell=f.jumpInferredSpell or f.jumpSpell.up
            confirmed=true
        end
        if not confirmed then return false end
        local targetDir=f.lastTargetDir or (creature and creature:getDirection())
        if confirmed and newPos and newPos.z>oldPos.z then
            -- O deslocamento ENTRE andares e um teleporte e pode conter offset
            -- lateral (ex.: alvo vai para direita e chega 1 tile ao sul).
            -- Priorize o ultimo PASSO CARDINAL do proprio alvo, quando recente.
            local observedDir=nil
            local prev=f.previousTargetPos
            if prev and prev.z==oldPos.z and f.lastTargetMovedAt and
               now-f.lastTargetMovedAt<=1400 then
                local dx,dy=oldPos.x-prev.x,oldPos.y-prev.y
                if dx==1 and dy==0 then observedDir=1
                elseif dx==-1 and dy==0 then observedDir=3
                elseif dx==0 and dy==1 then observedDir=2
                elseif dx==0 and dy==-1 then observedDir=0 end
            end
            local face=(type(targetDir)=='number' and targetDir>=0 and targetDir<=3) and targetDir or nil
            targetDir=observedDir or face or directionToOtherFloor(oldPos,newPos)
            if f==FollowAttack then followLogAdd('JUMP_DOWN_DIRECAO',
                'passo='..tostring(observedDir)..' face='..tostring(face)..
                ' teleport='..tostring(directionToOtherFloor(oldPos,newPos))..
                ' escolhida='..tostring(targetDir),nil,true) end
        end
        f.enqueue({
            oldPos = oldPos,
            newPos = newPos,
            confirmedFloor=confirmed and newPos and newPos.z~=oldPos.z or false,
            tilePos = oldPos,
            spell = spell,
            -- Uma segunda tentativa pode experimentar a direcao oposta
            -- quando nao houve informacao explicita do andar ou da magia.
            fallbackSpell = (f.jumpObstacleHint and not newPos and not
                (f.lastJumpSpell and now-(f.lastJumpSpellAt or 0)<1600))
                and (spell==f.jumpSpell.down and f.jumpSpell.up or f.jumpSpell.down) or nil,
            isJump = true,
            dir = targetDir,
            attempts = 0
        })
        return true
    end

    if playerMode then f.lastCancelFollow=0; f.followDelay=300 end
    return f
end

FollowAttack = createFollow(false)
FollowPlayer = createFollow(true)

local function copyTrackedPosition(p)
    return p and {x=p.x,y=p.y,z=p.z} or nil
end
-- O TXT v17 confirmou attackPos no andar diferente ja em EVENTO_DESAPARECER.
-- Usar esse sinal apenas para a MESMA criatura, com deslocamento espacial pequeno.
-- Nao inferir jump simplesmente porque alguem sumiu ou ficou invisivel.
local function observedOtherFloor(f,last,eventPos,creature)
    if not last or not f or not f.currentTargetId then return nil end
    if not f.lastVisibleAt or now-f.lastVisibleAt>1200 then return nil end
    local function valid(c,p)
        if not c or not p or p.z==last.z then return false end
        local ok,id=pcall(function()return c:getId()end)
        if not ok or id~=f.currentTargetId then return false end
        return math.max(math.abs(p.x-last.x),math.abs(p.y-last.y))<=3
           and math.abs(p.z-last.z)==1
    end
    if creature and valid(creature,eventPos) then return copyTrackedPosition(eventPos) end
    if g_game and type(g_game.getAttackingCreature)=='function' then
        local ok,c=pcall(g_game.getAttackingCreature)
        if ok and c then
            local got,p=pcall(function()return c:getPosition()end)
            if got and valid(c,p) then return copyTrackedPosition(p) end
        end
    end
    return nil
end

-- No Jump Down, o destino observado pode indicar a direcao da borda mesmo
-- quando a orientacao antiga da criatura esta desatualizada.
directionToOtherFloor=function(from,to)
    if not from or not to then return nil end
    local dx,dy=to.x-from.x,to.y-from.y
    if dx~=0 and dy~=0 then return nil end
    if dx>0 then return 1 elseif dx<0 then return 3
    elseif dy>0 then return 2 elseif dy<0 then return 0 end
    return nil
end

local function markGone(f, creature, oldPos, newPos)
    local lost=oldPos or f.lastTargetPos
    if not lost or lost.z~=posz() then return end
    if f.floorTransitionGuardUntil and now<f.floorTransitionGuardUntil then
        if f==FollowAttack then followLogAdd('GUARDA_REENTRADA',
            'desaparecimento ignorado apos mudanca local; ate='..tostring(f.floorTransitionGuardUntil),350) end
        return
    end
    if f.lastTransitionAt and now-f.lastTransitionAt<1100 then return end
    -- A mudanca de andar do alvo pode estar disponivel SOMENTE no ponteiro
    -- de ataque: o callback de desaparicao normalmente envia newPos=nil.
    local otherFloor=observedOtherFloor(f,lost,newPos,creature)
    if otherFloor then
        newPos=otherFloor
        followLogAdd('ANDAR_ALVO_CONFIRMADO',
            'antes='..followLogPos(lost)..' depois='..followLogPos(newPos),nil,true)
    end
    -- Monstro que some sem evidencia de ter trocado de andar (sem andar novo observado e sem Jump falado por
    -- nos) morreu: nao ha escada nem Jump para investigar, mesmo que tenha morrido perto de parede ou escada.
    local wasMonster=f.lastTargetMonster
    if creature and creature.isMonster then
        local okM,isM=pcall(function() return creature:isMonster() end)
        if okM then wasMonster=isM end
    end
    local movedFloor=newPos and newPos.z~=lost.z
    local ownJump=f.lastJumpSpell and now-(f.lastJumpSpellAt or 0)<1600
    if wasMonster and not movedFloor and not ownJump then
        followDebug(f,'alvo_monstro_morreu',lost.x..','..lost.y..','..lost.z)
        FollowSafety.clear(f)
        f.currentTargetId=nil; f.lostAt=nil; f.lostPosition=nil; f.lostReason=nil
        return
    end
    f.lostAt=now
    f.lostPosition=copyTrackedPosition(lost)
    followDebug(f,'alvo_sumiu',lost.x..','..lost.y..','..lost.z)
    followLogSnapshot('ALVO_DESAPARECEU',f)
    followLogTile('ULTIMO_ALVO',lost)
    local delta={[0]={0,-1},[1]={1,0},[2]={0,1},[3]={-1,0}}
    local v=delta[f.lastTargetDir]
    if v then followLogTile('FRENTE_ALVO',{x=lost.x+v[1],y=lost.y+v[2],z=lost.z}) end
    local distanceToLost = getDistanceBetween(pos(),lost)
    if distanceToLost > LAST_SEEN_APPROACH_LIMIT or now-(f.lastSeen or 0)>1400 then
        followDebug(f,'busca_fora_de_alcance','dist='..tostring(distanceToLost))
        return
    end
    local confirmedFloor=newPos and newPos.z~=lost.z
    local explicitJump=f.lastJumpSpell and now-(f.lastJumpSpellAt or 0)<1600
    local stairCandidate=likelyStair(f,lost,confirmedFloor)
    local lastTile=g_map.getTile(lost)
    local customEvidence=lastTile and f.checkItemOnTile(lastTile,f.customIds)
    local plausibleJump=plausibleJumpObstacle(f,lost)
    local likelyDown=likelyJumpDownAtDisappearance(f,lost)
    -- Se o alvo acabou de caminhar rumo a um tile acessivel e desapareceu,
    -- a recuperacao pode tentar esse UNICO passo fisico sem esperar chegar
    -- a ultima posicao e so entao investigar a escada (v15).
    local physicalStep=(confirmedFloor and not stairCandidate and not explicitJump and not
        plausibleJump and not likelyDown)
        and inferWalkStairAhead(f,lost) or nil
    followLogAdd('CLASSIFICACAO_PERDA','floor='..tostring(confirmedFloor)..
        ' explicitJump='..tostring(explicitJump)..' probableUp='..tostring(plausibleJump)..
        ' probableDown='..tostring(likelyDown)..' stair='..followLogPos(stairCandidate)..
        ' physical='..followLogPos(physicalStep)..' player='..followLogPos(pos()),nil,true)
    if likelyDown then followDebug(f,'jump_down_borda','borda reconhecida no desaparecimento') end
    if physicalStep then followDebug(f,'escada_pisar_antecipada',
        physicalStep.x..','..physicalStep.y..','..physicalStep.z) end
    if plausibleJump or likelyDown then
        f.jumpObstacleHint=now
        f.jumpInferredSpell=likelyDown and f.jumpSpell.down or f.jumpSpell.up
    end
    if not confirmedFloor and not explicitJump and not plausibleJump and not likelyDown
       and not customEvidence and not stairCandidate and not physicalStep then
        -- Antes o Follow simplesmente parava aqui. Agora segue ate a ULTIMA
        -- casa observada, com prazo curto, sem inventar uma escada ou Jump.
        f.lostReason='investigando_ultima_posicao'
        f.enqueue({oldPos=lost, tilePos=lost, isSearch=true, attempts=0})
        followDebug(f,'busca_ultima_posicao',lost.x..','..lost.y..','..lost.z)
        return
    end
    f.lastTransitionAt=now
    f.lastTransitionPos=copyTrackedPosition(lost)
    if explicitJump and f.checkifWentToJumpPos(creature,newPos,lost) then
        followDebug(f,'jump_explicito',f.lastJumpSpell)
        return
    end
    if customEvidence and f.checkIfWentToCustomId(creature,newPos,lost,0) then return end
    if stairCandidate and f.checkIfWentToStair(creature,newPos,lost,confirmedFloor) then return end
    if physicalStep then
        f.enqueue({oldPos=lost,newPos=newPos,tilePos=physicalStep,
            approachPos=lost,isStair=true,walkOnly=true,
            inferredPhysicalProbe=true,attempts=0})
        return
    end
    if f.checkifWentToJumpPos(creature,newPos,lost) then
        followDebug(f,'jump_inferido',f.lastJumpSpell or 'obstaculo')
        return
    end
    f.lostReason='sem_evidencia_de_transicao'
end
-- A fala de Jump pode chegar depois de onCreatureDisappear. Converter a busca
-- pendente para Jump imediatamente, sem esperar 2.6s nem a reaparição do alvo.
local function promoteLateJump(f)
    if not f or not f.lostAt or not f.lostPosition then return end
    if not f.lastJumpSpell or now-(f.lastJumpSpellAt or 0)>1600 then return end
    local active=f.obstaclesQueue[1]
    if active and (active.isJump or active.isStair or active.isCustom) then return end
    if getDistanceBetween(pos(),f.lostPosition)>LAST_SEEN_APPROACH_LIMIT then return end
    if active and not active.isSearch then return end
    if active then FollowSafety.clear(f) end
    f.lastTransitionAt=now
    f.checkifWentToJumpPos(nil,nil,f.lostPosition)
    followDebug(f,'jump_confirmado_tarde','recuperacao imediata')
end

for _, f in ipairs({FollowAttack, FollowPlayer}) do
    onCreaturePositionChange(function(creature,newPos,oldPos)
        if not creature or creature:getId()~=f.currentTargetId then return end
        if not f.mainMacro or f.mainMacro.isOff() then return end
        if f==FollowAttack then
            followLogAdd('ALVO_MOVE','de='..followLogPos(oldPos)..' para='..followLogPos(newPos)..
                ' dir='..tostring(creature.getDirection and creature:getDirection() or '?'),100)
        end
        if newPos and oldPos and newPos.z==oldPos.z then
            if oldPos.x~=newPos.x or oldPos.y~=newPos.y then
                f.previousTargetPos=copyTrackedPosition(oldPos)
                f.lastTargetMovedAt=now
            end
            f.lastTargetPos=copyTrackedPosition(newPos)
            f.lastTargetDir=creature:getDirection()
            f.lastVisibleAt=now
            rememberStair(f,newPos)
            if f.lostAt then
                f.lostAt=nil
                f.lostPosition=nil
                if #f.obstaclesQueue>0 then FollowSafety.clear(f) end
                f.nextWalkAt=now
            end
            f.checkIfWentToDoor(creature,newPos,oldPos)
            return
        end
        -- Posicao ausente ou andar alterado: preservar a ultima posicao valida.
        if oldPos and (not newPos or oldPos.z~=newPos.z) then
            f.lastTargetDir=creature:getDirection()
            markGone(f,creature,oldPos,newPos)
        end
        if newPos then f.lastTargetPos=copyTrackedPosition(newPos) end
    end)
    if type(onCreatureDisappear)=='function' then
        onCreatureDisappear(function(creature)
            if not creature or creature:getId()~=f.currentTargetId then return end
            if f==FollowAttack then followLogAdd('EVENTO_DESAPARECER','ultima='..followLogPos(f.lastTargetPos),nil,true) end
            markGone(f,creature,f.lastTargetPos,nil)
        end)
    end
    if type(onCreatureAppear)=='function' then
        onCreatureAppear(function(creature)
            if creature and creature:getId()==f.currentTargetId then
                local appeared=creature:getPosition()
                if f==FollowAttack then followLogAdd('EVENTO_REAPARECER','pos='..followLogPos(appeared),nil,true) end
                -- Segundo caminho: se o ponteiro so revelou o andar depois,
                -- converter SEARCH em travessia, sem aguardar expirar o timeout.
                if f.lostAt and f.lostPosition and appeared and
                   appeared.z~=f.lostPosition.z and
                   math.max(math.abs(appeared.x-f.lostPosition.x),
                            math.abs(appeared.y-f.lostPosition.y))<=3 and
                   math.abs(appeared.z-f.lostPosition.z)==1 then
                    local o=f.obstaclesQueue[1]
                    if o and o.isSearch then
                        local departure=copyTrackedPosition(f.lostPosition)
                        FollowSafety.clear(f)
                        local stair=likelyStair(f,departure,true)
                        if stair then
                            f.checkIfWentToStair(creature,appeared,departure,true)
                        else
                            f.checkifWentToJumpPos(creature,appeared,departure)
                        end
                        followLogAdd('ANDAR_ALVO_TARDIO',
                            'antes='..followLogPos(departure)..' depois='..followLogPos(appeared),nil,true)
                    end
                end
                f.lostAt=nil
                f.lostPosition=nil
                f.lostReason=nil
                f.lastVisibleAt=now
                f.lastTargetPos=copyTrackedPosition(creature:getPosition())
                -- Desaparecimento falso / invisibilidade: nao manter fila antiga.
                if f.lastTargetPos and f.lastTargetPos.z==posz() and #f.obstaclesQueue>0 then
                    FollowSafety.clear(f)
                end
                f.nextWalkAt=now
            end
        end)
    end
end

-- Uma fala do proprio alvo pode indicar qual tipo de jump ele executou.
-- Se chat de terceiros estiver restrito, o fallback permanece limitado.
if type(onTalk)=='function' then
    onTalk(function(name,_,_,text)
        if type(text)~='string' then return end
        local t=text:lower()
        local spell=t:find('jump up',1,true) and 'jump up'
                or (t:find('jump down',1,true) and 'jump down')
        if not spell then return end
        for _,f in ipairs({FollowAttack,FollowPlayer}) do
            if f.mainMacro and f.mainMacro.isOn() then
                if f.lastTargetName and type(name)=='string'
                   and f.lastTargetName:lower()==name:lower() then
                    if f==FollowAttack then followLogAdd('FALA_ALVO_JUMP','spell='..spell,nil,true) end
                    f.lastJumpSpell=spell
                    f.jumpInferredSpell=nil
                    f.lastJumpSpellAt=now
                    promoteLateJump(f)
                end
            end
        end
    end)
end

-- Orange floating texts may still reach onStaticText when chat callbacks are
-- restricted. Accept only text coming from the current target's last tile.
if type(onStaticText)=='function' then
    onStaticText(function(thing,text)
        if type(text)~='string' then return end
        local t=text:lower()
        local spell=t:find('jump up',1,true) and 'jump up'
                    or (t:find('jump down',1,true) and 'jump down')
        if not spell or not thing or type(thing.getPosition)~='function' then return end
        local ok,p=pcall(function()return thing:getPosition()end)
        if not ok or not p then return end
        for _,f in ipairs({FollowAttack,FollowPlayer}) do
            local old=f.lastTargetPos
            if f.mainMacro and f.mainMacro.isOn() and old and old.z==p.z
               and getDistanceBetween(old,p)<=1 and now-(f.lastVisibleAt or 0)<1000 then
                if f==FollowAttack then followLogAdd('TEXTO_LARANJA_JUMP','spell='..spell..' tile='..followLogPos(p),nil,true) end
                f.lastJumpSpell=spell
                f.jumpInferredSpell=nil
                f.lastJumpSpellAt=now
                promoteLateJump(f)
            end
        end
    end)
end

-- Confirma apenas a mensagem de Levitate do NOSSO personagem, depois
-- de um say(jump up/down) enviado por este Follow. Ela significa que houve
-- uma tentativa reconhecida, nao garante que o servidor trocou de andar.
-- Nao usar a mensagem de Jump do alvo como confirmacao do proprio cast.
local function followLevitateSpell(message)
    if type(message)~='string' then return nil end
    local t=message:lower()
    if t:find('levitate up',1,true) then return 'jump up' end
    if t:find('levitate down',1,true) then return 'jump down' end
    return nil
end
local function confirmOwnLevitate(spell, source, sourcePos)
    if not spell then return end
    for _,f in ipairs({FollowAttack,FollowPlayer}) do
        local o=f.obstaclesQueue and f.obstaclesQueue[1]
        if o and o.isJump and o.lastCastAt and o.attempts>0 and
           not o.orangeConfirmed and o.lastCastSpell==spell and
           now-o.lastCastAt>=0 and now-o.lastCastAt<=1600 then
            local associated=true
            if sourcePos and o.lastCastPos then
                -- A mensagem laranja deve surgir perto do local do cast
                -- ou da chegada, nao em outro jogador distante na tela.
                associated=(sourcePos.z==o.lastCastPos.z and
                    math.max(math.abs(sourcePos.x-o.lastCastPos.x),
                             math.abs(sourcePos.y-o.lastCastPos.y))<=1)
                if not associated then
                    local me=pos()
                    associated=(sourcePos.z==me.z and
                        math.max(math.abs(sourcePos.x-me.x),
                                 math.abs(sourcePos.y-me.y))<=1)
                end
            end
            if associated then
                o.orangeConfirmed=true
                followLogAdd('JUMP_LEVITATE_CONFIRMADO',
                    'spell='..spell..' origem='..tostring(source)..
                    ' tentativa='..tostring(o.attempts)..
                    ' pos='..followLogPos(sourcePos),nil,true)
                -- O usuario pediu: se laranja apareceu, nao repetir Jump,
                -- mesmo quando o servidor nao efetua a troca de andar.
                f.shiftFromQueue()
            end
        end
    end
end
if type(onStaticText)=='function' then
    onStaticText(function(thing,message)
        local spell=followLevitateSpell(message)
        if not spell then return end
        local position=nil
        if thing and type(thing.getPosition)=='function' then
            local ok,value=pcall(function()return thing:getPosition()end)
            if ok then position=value end
        end
        -- Se a fonte nao fornece posicao, aceitar apenas pela janela curta
        -- de cast, como o onTextMessage faz.
        confirmOwnLevitate(spell,'static',position)
    end)
end
if type(onTextMessage)=='function' then
    onTextMessage(function(_,message)
        confirmOwnLevitate(followLevitateSpell(message),'text',nil)
    end)
end
if type(onTalk)=='function' then
    onTalk(function(name,_,_,message)
        local spell=followLevitateSpell(message)
        if not spell or not player or type(player.getName)~='function' or
           type(name)~='string' then return end
        local ok,ownName=pcall(function()return player:getName()end)
        if ok and type(ownName)=='string' and name:lower()==ownName:lower() then
            confirmOwnLevitate(spell,'talk',nil)
        end
    end)
end

-- Guren ZY follow v1: separate mode state, shared safety implementation.
local offsets = {[0]={0,-1},{1,0},{0,1},{-1,0},{1,-1},{1,1},{-1,1},{-1,-1}}
local function copyPos(p) return p and {x=p.x,y=p.y,z=p.z} end
local function samePos(a,b) return a and b and a.x==b.x and a.y==b.y and a.z==b.z end
FollowSafety.direction = function(p,d)
    local q=copyPos(p)
    local v=offsets[d]
    if q and v then q.x=q.x+v[1]; q.y=q.y+v[2] end
    return q
end
local function selected(f)
    if f==FollowAttack then return g_game.getAttackingCreature() end
    if not storage.FollowPlayerName or storage.FollowPlayerName=='' then return nil end
    return getCreatureByName(storage.FollowPlayerName)
end
-- On some clients g_game.getAttackingCreature() retains a stale creature
-- and stale coordinates after it disappears. getSpectators on the same floor
-- is an independent visual signal. Trust absence only after the creature was
-- previously observed in spectators and it is absent on two consecutive ticks.
local function visiblyPresent(f, creature)
    if not creature then return false end
    if type(getSpectators)~='function' then return true end
    if f.visibilityCheckedAt==now then return f.visibilityCached end
    local ok, specs=pcall(getSpectators,false)
    if not ok or type(specs)~='table' then return true end
    local id=creature:getId()
    local found=false
    for _,c in ipairs(specs) do
        if c and c:getId()==id then found=true; break end
    end
    if found then
        f.spectatorConfirmed=true
        f.missingVisualTicks=0
    elseif f.spectatorConfirmed then
        f.missingVisualTicks=(f.missingVisualTicks or 0)+1
    end
    local visible=found or not f.spectatorConfirmed or (f.missingVisualTicks or 0)<2
    f.visibilityCheckedAt=now
    f.visibilityCached=visible
    return visible
end

local function cancelOwned(f)
    if f~=FollowPlayer then return end
    local c=g_game.getFollowingCreature()
    if c and (c:getId()==f.ownedId or c:getId()==f.currentTargetId) then g_game.cancelFollow() end
    f.ownedId=nil
    f.lastCancelFollow=now+f.followDelay
end
local function clear(f)
    f.generation=f.generation+1
    f.obstaclesQueue={}
    f.obstacleWalkTime=0
end
FollowSafety.clear=clear
-- Pausa de movimento manual contada a partir do ULTIMO tick segurando tecla.
FollowAttack.manualResumeDelay=500
FollowAttack.manualUntil=0
local arrows={Up=true,Down=true,Left=true,Right=true,Numpad1=true,Numpad2=true,Numpad3=true,Numpad4=true,Numpad6=true,Numpad7=true,Numpad8=true,Numpad9=true}
local letters={W=true,A=true,S=true,D=true,Q=true,E=true,Z=true,C=true}
local function movementKey(key)
    if arrows[key] then return true end
    return type(key)=='string' and letters[string.upper(key)] and not modules.game_console:isChatEnabled()
end
-- Update compatibility: the corelib keyboard namespace is no longer exposed.
local function followKeyPressed(key)
    if g_keyboard and type(g_keyboard.isKeyPressed)=='function' then
        return g_keyboard.isKeyPressed(key)
    end
    if type(isKeyPressed)=='function' then
        return isKeyPressed(key)
    end
    return false
end
local function manualAttempt()
    local f=FollowAttack
    if not f.mainMacro or f.mainMacro.isOff() then return end
    if now>=f.manualUntil then clear(f) end
    f.manualUntil=now+f.manualResumeDelay
end
local function manualHeld()
    for k in pairs(arrows) do if followKeyPressed(k) then return true end end
    if not modules.game_console:isChatEnabled() then
        for k in pairs(letters) do if followKeyPressed(k) then return true end end
    end
    return false
end
-- Verdadeiro enquanto o personagem ataca um monstro ou o TargetBot acabou de atacar
-- (janela de 300 ms do proprio TargetBot, que cobre o intervalo entre dois monstros).
FollowSafety.fightingMonster = function()
    local attacked = g_game.getAttackingCreature()
    if attacked and attacked:isMonster() then return true end
    if TargetBot and type(TargetBot.isOn)=='function' and TargetBot.isOn()
       and type(TargetBot.isActive)=='function' and TargetBot.isActive()
       and type(TargetBot.getStatus)=='function' then
        return tostring(TargetBot.getStatus()):find('Attack',1,true)~=nil
            or tostring(TargetBot.getStatus()):find('Luring',1,true)~=nil
    end
    return false
end
FollowSafety.ready = function(f)
    if not f.mainMacro or f.mainMacro.isOff() then return false end
    if f==FollowAttack then
        if manualHeld() then manualAttempt() end
        if now<f.manualUntil then return false end
    elseif (FollowAttack.mainMacro and FollowAttack.mainMacro.isOn() and selected(FollowAttack))
           or FollowSafety.fightingMonster() then
        -- Monstro na tela: o target tem prioridade e o follow so se retira (sem trocar
        -- toda hora). Sem atraso extra: quando o ataque acaba, o follow volta no proximo tick.
        if #f.obstaclesQueue>0 then clear(f) end
        if f.ownedId then cancelOwned(f) end
        f.lastCancelFollow=0
        return false
    end
    if f==FollowPlayer and f.selectedName~=storage.FollowPlayerName then
        cancelOwned(f); clear(f); f.currentTargetId=nil
        f.selectedName=storage.FollowPlayerName
    end
    local target=selected(f)
    local inSight=visiblyPresent(f,target)
    local id=inSight and target and target:getId()
    local tp=inSight and target and target:getPosition()
    if not id or not tp or tp.z~=posz() then
        -- Some updated clients do not dispatch onCreatureDisappear for attacked
        -- creatures. Detect the visible->missing edge through polling, once.
        if f.currentTargetId and not f.lostAt and f.lastTargetPos
            and now-(f.lastVisibleAt or 0)<=1000 then
            markGone(f,nil,f.lastTargetPos,(tp and tp.z~=posz()) and tp or nil)
        end
        -- Se o alvo saiu da lista nativa e reapareceu, existe evidencia
        -- de retorno mesmo quando reaparece na mesma casa.
        if f.lostAt then f.selectedWasMissing=true end
    end
    if id and tp and tp.z==posz() then
        local sameTarget = id==f.currentTargetId
        if not sameTarget then
            cancelOwned(f); clear(f); f.currentTargetId=id
            f.lastCheckedPosition=nil; f.lastPositionChange=now
            f.reportedStall=false; f.selectedWasMissing=nil
            f.nextWalkAt=0
            f.visibilityCheckedAt=nil; f.missingVisualTicks=0
            f.lastTransitionPos=nil; f.lastTransitionAt=nil
            f.lastJumpSpell=nil; f.lastJumpSpellAt=nil
            f.jumpObstacleHint=nil; f.jumpInferredSpell=nil; f.stairHint=nil
            f.previousTargetPos=nil; f.lastTargetMovedAt=nil
        elseif f.lostAt and (f.selectedWasMissing or
               (f.lostPosition and not (tp.x==f.lostPosition.x
                and tp.y==f.lostPosition.y and tp.z==f.lostPosition.z))) then
            -- Reaparicao confirmada pela nova posicao (ou evento de appear).
            f.lostAt=nil; f.lostPosition=nil; f.lostReason=nil
            f.selectedWasMissing=nil
            if #f.obstaclesQueue>0 then clear(f) end
            f.nextWalkAt=now
            f.lastPositionChange=now
            followDebug(f,'reapareceu','retomando perseguicao')
        end
        if not f.lostAt then
            if f.lastTargetPos and (f.lastTargetPos.x~=tp.x or f.lastTargetPos.y~=tp.y)
               and f.lastTargetPos.z==tp.z then
                f.previousTargetPos=copyTrackedPosition(f.lastTargetPos)
                f.lastTargetMovedAt=now
            end
            f.lastSeen=now
            f.lastVisibleAt=now
            f.lastTargetPos=copyTrackedPosition(tp)
            rememberStair(f,tp)
        end
        if target.getDirection then f.lastTargetDir=target:getDirection() end
        if target.getName then f.lastTargetName=target:getName() end
        if target.isMonster then f.lastTargetMonster=target:isMonster() end
    elseif f.currentTargetId and now-(f.lastVisibleAt or f.lastSeen or now)>
           (#f.obstaclesQueue>0 and f.obstacleTimeout or f.targetGrace) then
        cancelOwned(f); clear(f)
        f.currentTargetId=nil; f.lostAt=nil; f.lostPosition=nil
        f.selectedWasMissing=nil
    end
    return f.currentTargetId~=nil
end
FollowSafety.schedule = function(f,ms,fn)
    local generation=f.generation
    local targetId=f.currentTargetId
    schedule(ms,function()
        if FollowSafety.ready(f) and generation==f.generation and targetId==f.currentTargetId then fn() end
    end)
end
local function initialize(f)
    f.generation=0; f.lastSeen=0; f.lastVisibleAt=0; f.targetGrace=3200
    f.obstacleTimeout=5600; f.maxJumpAttempts=FOLLOW_JUMP_MAX_SENDS
    f.selectedName=storage.FollowPlayerName
    f.enqueue=function(o)
        if not FollowSafety.ready(f) then return end
        o.oldPos=copyPos(o.oldPos); o.newPos=copyPos(o.newPos); o.tilePos=copyPos(o.tilePos)
        o.created=now; o.attempts=o.attempts or 0
        o.lastMotionAt=now; o.lastMotionPos=copyPos(pos())
        -- Avoid duplicate stair/custom notifications for the same transition.
        for _,existing in ipairs(f.obstaclesQueue) do
            if existing.isJump==o.isJump and existing.isDoor==o.isDoor and existing.isStair==o.isStair and existing.isCustom==o.isCustom and samePos(existing.oldPos or existing.tilePos,o.oldPos or o.tilePos) then return end
        end
        if #f.obstaclesQueue>=20 then clear(f) end
        table.insert(f.obstaclesQueue,o)
        if f==FollowAttack then followLogSnapshot('FILA_ENTRADA',f,o) end
        cancelOwned(f)
    end
    f.shiftFromQueue=function()
        if f==FollowAttack and f.obstaclesQueue[1] then followLogSnapshot('FILA_SAIDA',f) end
        if f.obstaclesQueue[1] then table.remove(f.obstaclesQueue,1) end
        f.obstacleWalkTime=now+250
        cancelOwned(f)
    end
end
initialize(FollowAttack); initialize(FollowPlayer)
if type(onPlayerPositionChange)=='function' then
    onPlayerPositionChange(function(newPos,oldPos)
        if newPos and oldPos and FollowAttack and FollowAttack.mainMacro
           and FollowAttack.mainMacro.isOn() then
            followLogAdd(newPos.z~=oldPos.z and 'JOGADOR_MUDOU_ANDAR' or 'JOGADOR_MOVE',
                'de='..followLogPos(oldPos)..' para='..followLogPos(newPos),
                newPos.z~=oldPos.z and nil or 100,newPos.z~=oldPos.z)
        end
        if not newPos or not oldPos or newPos.z==oldPos.z then return end
        for _,f in ipairs({FollowAttack,FollowPlayer}) do
            if #f.obstaclesQueue>0 then clear(f) end
            f.nextWalkAt=now+120
            -- Evita reentrar em QUALQUER escada dupla logo ao trocar z;
            -- nao depende de sprite, coordenada ou tipo de entrada.
            f.floorTransitionGuardUntil=now+FLOOR_REENTRY_GUARD_MS
            f.lastTransitionAt=nil
            f.lostAt=nil
            f.lostPosition=nil
        end
    end)
end
local function useTile(tile)
    if not tile then return false end
    local thing=tile:getTopUseThing()
    if not thing then return false end
    use(thing)
    return true
end
-- NTO Ultimate atualizado: deslocamento por Use em tile, como aBugMap.
-- No cliente, g_game.walk() pode retornar sem erro mas nao movimentar.
-- Por isso, nao interpretamos retorno nil como confirmacao de caminhada.
local followUseIntervalMs = 280
local followNoPathRetryMs = 450
local followMaxWaypointSteps = 5

local function tileForUse(position)
    if not position or not g_map or type(g_map.getTile) ~= 'function' then return nil end
    local tile = g_map.getTile(position)
    if not tile or type(tile.getTopUseThing) ~= 'function' then return nil end
    -- Nao usar um tile reconhecido como escada de pisar para caminhar
    -- ate ele: Use para uma casa ANTES, nao entra na escada.
    if isWalkEntryStair(position) then return nil end
    local thing = tile:getTopUseThing()
    if not thing then return nil end
    return thing
end

local function useDestination(position)
    local thing = tileForUse(position)
    if not thing then return false end
    if g_game and type(g_game.use) == 'function' then
        local ok, accepted = pcall(g_game.use, thing, 1, {
            ignoreNonPathable = true, precision = 1
        })
        -- Algumas variantes retornam nil mesmo quando o pedido e enviado.
        -- Apenas o deslocamento posterior confirma se realmente funcionou.
        if ok and accepted ~= false then return true end
        -- A chamada simples e usada por aBugMap.tryMove e pelo Follow antigo.
        ok, accepted = pcall(g_game.use, thing)
        if ok and accepted ~= false then return true end
    end
    if type(use) == 'function' then
        local ok = pcall(use, thing)
        if ok then return true end
    end
    return false
end

local function resolveFollowPath(origin, target, flags)
    local path = findPath(origin, target, 50, flags)
    if type(path) == 'table' and path[1] ~= nil then return path end

    -- O tile do alvo pode estar ocupado; busque a casa acessivel mais proxima.
    local best, bestScore
    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                local dest = {x = target.x + dx, y = target.y + dy, z = target.z}
                local tile = g_map.getTile(dest)
                if tile and tileForUse(dest) then
                    local walkable = not tile.isWalkable or tile:isWalkable()
                    if walkable then
                        local testPath = findPath(origin, dest, 50, flags)
                        if type(testPath) == 'table' and testPath[1] ~= nil then
                            local score = #testPath
                            if not bestScore or score < bestScore then
                                best, bestScore = testPath, score
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

local function approach(f, destination, maxSteps)
    local current = pos()
    if not destination or not current or destination.z ~= current.z then return false end
    if now < (f.nextWalkAt or 0) then return false end

    -- Tente a casa ocupada pelo alvo, inclusive quando esta a apenas 1 SQM.
    -- O servidor pode impedir dois personagens no mesmo tile; nesse caso
    -- a distancia minima fisicamente possivel continuara sendo 1.
    if getDistanceBetween(current,destination)<=1 and not samePos(current,destination) then
        if useDestination(destination) then
            f.nextWalkAt=now+followUseIntervalMs
            f.lastApproachMethod='tile_use_target'
            return true
        end
    end
    local path = resolveFollowPath(current, destination, f.flags)
    if type(path) == 'table' and path[1] ~= nil then
        -- A distancia maxima nao deve ser parada artificialmente em 1 SQM.
        local limit = math.min(#path, maxSteps or followMaxWaypointSteps)
        local p = copyPos(current)
        local candidates = {}
        for i = 1, limit do
            p = FollowSafety.direction(p, path[i])
            if p then candidates[#candidates + 1] = p end
        end
        for i = #candidates, 1, -1 do
            if useDestination(candidates[i]) then
                f.nextWalkAt = now + followUseIntervalMs
                f.lastApproachMethod = 'tile_use_path'
                return true
            end
        end
    end

    -- Fallback sem path: o mesmo principio do Bug Map (Use em tile visivel).
    -- Avanca em direcao ao alvo, sem depender de Chase, walk ou autoWalk.
    local dx = destination.x - current.x
    local dy = destination.y - current.y
    if dx == 0 and dy == 0 then return false end
    local sx = dx > 0 and 1 or (dx < 0 and -1 or 0)
    local sy = dy > 0 and 1 or (dy < 0 and -1 or 0)
    local maxAdvance = math.min(maxSteps or followMaxWaypointSteps, math.max(math.abs(dx), math.abs(dy)))
    for step = maxAdvance, 1, -1 do
        local xStep = sx * math.min(math.abs(dx), step)
        local yStep = sy * math.min(math.abs(dy), step)
        local candidate = {x = current.x + xStep, y = current.y + yStep, z = current.z}
        if useDestination(candidate) then
            f.nextWalkAt = now + followUseIntervalMs
            f.lastApproachMethod = 'tile_use_direct'
            return true
        end
    end
    f.nextWalkAt = now + followNoPathRetryMs
    f.lastApproachMethod = 'no_usable_tile'
    return false
end
-- Nao confundir pcall=executou chamada com movimento concluido.
-- Exige mudanca real de posicao/andar para confirmar sucesso.
-- Detecta direcao CARDINAL do passo final; somente usado quando ja estamos
-- adjacentes a escada de pisar. Nao usa comandos de movimento distantes.
local function cardinalStep(fromPos,toPos)
    if not fromPos or not toPos or fromPos.z~=toPos.z then return nil end
    local dx=toPos.x-fromPos.x
    local dy=toPos.y-fromPos.y
    if dx==0 and dy==-1 then return 0 end
    if dx==1 and dy==0 then return 1 end
    if dx==0 and dy==1 then return 2 end
    if dx==-1 and dy==0 then return 3 end
    return nil
end

-- Para atravessar escadas de pisar e chegar ao ponto de partida do Jump,
-- precision=1 costuma significar "chegar a 1 SQM". Isso pode interromper
-- a caminhada ANTES de entrar na escada ou de alcancar a parede.
local function requestExactWalk(destination)
    if type(autoWalk)~='function' or not destination then return false end
    local ok, accepted=pcall(autoWalk,destination,0)
    if ok and accepted~=false then return true end
    -- Compatibilidade com implementacoes que nao aceitam precision=0.
    ok, accepted=pcall(autoWalk,destination)
    return ok and accepted~=false
end

-- O Use percorre o caminho ATE UM TILE ANTES do destino. Para o ultimo
-- passo de uma escada de pisar ou chegada ao ponto de Jump usamos movimento
-- fisico. Alterna metodos somente se ainda nao houver deslocamento real.
local function requestPhysicalStep(current, destination, attempt)
    local dir=cardinalStep(current,destination)
    if dir==nil then return false,'nao_cardinal' end
    if attempt%2==1 and g_game and type(g_game.walk)=='function' then
        local ok,accepted=pcall(g_game.walk,dir,false)
        if ok and accepted~=false then return true,'walk_cardinal' end
    end
    if requestExactWalk(destination) then return true,'autowalk_exato' end
    if g_game and type(g_game.walk)=='function' then
        local ok,accepted=pcall(g_game.walk,dir,false)
        if ok and accepted~=false then return true,'walk_cardinal' end
    end
    return false,'sem_movimento'
end

local function useStairTarget(targetPos, attempt, savedWalkOnly, forceUse)
    local tile=stairTileAt(targetPos)
    if not tile and (savedWalkOnly or forceUse) then tile=g_map and g_map.getTile(targetPos) end
    if not tile then return 'tile_indisponivel' end
    local current=pos()
    local distance=getDistanceBetween(current,targetPos)
    if distance>1 then return 'distante' end
    local stairItem=stairItemAt(targetPos)
    local walkOnly=not forceUse and (savedWalkOnly or isWalkEntryStair(targetPos))

    -- Escada de pisar: primeiro autoWalk como Auto Escadas; em seguida um
    -- passo cardinal explicito se o primeiro pedido nao mudou de posicao.
    -- Nao enviar Use quando a geometria indica escada de pisar.
    if walkOnly then
        if distance==0 then return 'pisar_ja_no_tile' end
        local dir=cardinalStep(current,targetPos)
        -- Distancia 1 em Chebyshev tambem inclui diagonais. Nao atravessa
        -- uma escada de pisar na diagonal com g_game.walk cardinal.
        if dir==nil then return 'pisar_exige_entrada_cardinal' end
        -- Nunca use o objeto de uma escada de pisar: Use para UMA casa antes.
        -- A primeira tentativa e um passo fisico imediato; as subsequentes
        -- alternam com autoWalk exato para clientes com caminhada distinta.
        if attempt%2==1 and g_game and type(g_game.walk)=='function' then
            local ok,accepted=pcall(g_game.walk,dir,false)
            if ok and accepted~=false then return 'pisar_passo_direto_enviado' end
        end
        local didAuto=requestExactWalk(targetPos)
        if didAuto then return 'pisar_autowalk_exato_enviado' end
        if g_game and type(g_game.walk)=='function' then
            local ok,accepted=pcall(g_game.walk,dir,false)
            if ok and accepted~=false then return 'pisar_passo_direto_enviado' end
        end
        return 'pisar_sem_caminho'
    end

    local walkable=false
    if type(tile.isWalkable)=='function' then
        local ok,result=pcall(function()return tile:isWalkable()end)
        walkable=ok and result==true
    end
    if walkable and not stairItem and attempt==1 and requestExactWalk(targetPos) then
        return 'andar_solicitado'
    end

    -- Escada de Use: se a propria escada ja foi localizada e estamos perto,
    -- experimentar diretamente o item evita preparar uma rota adicional.
    -- Na tentativa seguinte, usar o metodo do Auto Escadas (ja validado).
    local thing=stairItem or tile:getTopUseThing()
    if attempt%2==1 and thing and type(use)=='function' then
        local ok=pcall(use,thing)
        if ok then return stairItem and 'use_item_escada_enviado' or 'use_topo_tile_enviado' end
    end
    if type(Stairs)=='table' and type(Stairs.goUse)=='function' then
        local ok=pcall(Stairs.goUse,targetPos)
        if ok then return 'autoescadas_use_enviado' end
    end
    if thing and type(use)=='function' then
        local ok=pcall(use,thing)
        if ok then return stairItem and 'use_item_escada_enviado' or 'use_topo_tile_enviado' end
    end
    return 'sem_acao'
end

-- Durante recuperacao, avance por Use ao ultimo tile VISTO, nao diretamente
-- para a escada possivelmente bloqueada. Isso evita "usar" uma escada distante.
-- Navegacao de recuperacao: Use pode retornar sem erro e NAO mover o jogador.
-- Observe posicao, mude de metodo apos ausencia de progresso, nunca confunda
-- uma chamada Lua bem sucedida com deslocamento confirmado.
local function pickRecoveryGoal(from, destination, flags)
    if not from or not destination or destination.z~=from.z then return nil end
    local best, score
    local function consider(q)
        local tile=g_map.getTile(q)
        if not tile then return end
        if type(tile.isWalkable)=='function' then
            local ok,v=pcall(function()return tile:isWalkable()end)
            if not ok or v==false then return end
        end
        local ok, path=pcall(findPath,from,q,50,flags)
        if not ok or type(path)~='table' or path[1]==nil then return end
        local cost=#path*10+getDistanceBetween(q,destination)
        if not score or cost<score then best=q; score=cost end
    end
    consider(destination)
    if best then return best end
    -- Uma escada/obstaculo pode ser nao-pathable. Aproxime-se por uma casa
    -- acessivel adjacente, usando o mesmo tipo de rota do Auto Escadas.
    for dx=-1,1 do
        for dy=-1,1 do
            if dx~=0 or dy~=0 then
                consider({x=destination.x+dx,y=destination.y+dy,z=destination.z})
            end
        end
    end
    return best
end

-- Caminho ate uma casa CARDINALMENTE adjacente a escada de pisar.
-- O tile escada pode ser walkable mas nao pathable, e o caminho direto a
-- ele pode falhar; chegar a um lado valido e uma etapa separada do passo.
local function pickCardinalStairEntrance(current, stair, flags, previousTargetPos)
    if not current or not stair or current.z~=stair.z then return nil end
    local dirs={{0,-1},{1,0},{0,1},{-1,0}}
    local chosen,bestScore
    local function walkableAt(p)
        local t=g_map and g_map.getTile(p)
        if not t then return false end
        if type(t.isWalkable)=='function' then
            local ok,v=pcall(function() return t:isWalkable() end)
            return ok and v==true
        end
        return true
    end
    -- Um tile imediatamente anterior a escada pode ser alcancado por
    -- caminhada fisica mesmo quando findPath retorna nil (p.ex. tile
    -- escada walkable=true/pathable=false). Os logs da v18 mostraram
    -- cerca de 5s de espera desnecessaria nessa situacao.
    local function shortWalkDistance(q)
        local dx=q.x-current.x
        local dy=q.y-current.y
        local nx,ny=math.abs(dx),math.abs(dy)
        local steps=nx+ny
        if steps>6 then return nil end
        local sx=dx>0 and 1 or (dx<0 and -1 or 0)
        local sy=dy>0 and 1 or (dy<0 and -1 or 0)
        -- Se findPath nao inclui escadas ou tiles especiais, aceite apenas
        -- corredores curtos L cujas casas intermediarias estao carregadas
        -- e caminhaveis. O executor confirma cada passo pelo movimento real.
        for route=1,2 do
            local p={x=current.x,y=current.y,z=current.z}
            local firstX=route==1
            local valid=true
            for stage=1,2 do
                local horizontal=(stage==1 and firstX) or (stage==2 and not firstX)
                local count=horizontal and nx or ny
                for i=1,count do
                    if horizontal then p.x=p.x+sx else p.y=p.y+sy end
                    if not walkableAt(p) then valid=false;break end
                end
                if not valid then break end
            end
            if valid then return steps end
        end
        return nil
    end
    for _,d in ipairs(dirs) do
        local candidate={x=stair.x+d[1],y=stair.y+d[2],z=stair.z}
        if walkableAt(candidate) then
            if samePos(current,candidate) then return candidate end
            -- Prioridade ao ultimo tile em que o alvo esteve antes de pisar,
            -- mas somente se esse tile for um vizinho cardinal da escada.
            local bonus=previousTargetPos and samePos(previousTargetPos,candidate) and 0.1 or 0
            local steps=shortWalkDistance(candidate)
            local score
            if steps then
                score=steps-bonus
            else
                local success,path=pcall(findPath,current,candidate,50,flags)
                if success and type(path)=='table' and path[1]~=nil then
                    score=#path+0.25-bonus
                end
            end
            if score and (not bestScore or score<bestScore) then
                chosen=candidate;bestScore=score
            end
        end
    end
    return chosen
end

-- Se uma aproximacao por Use/autoWalk e aceita sem deslocamento, tente
-- um UNICO passo cardinal fisico na direcao da meta. Esta rotina e usada
-- so na recuperacao apos desaparecimento, nao no follow normal.
local function tryRecoveryCardinalStep(f, current, destination, order, physicalOnly)
    if not current or not destination or current.z~=destination.z then return false end
    local dx=destination.x-current.x
    local dy=destination.y-current.y
    if dx==0 and dy==0 then return false end
    local xsign=dx>0 and 1 or (dx<0 and -1 or 0)
    local ysign=dy>0 and 1 or (dy<0 and -1 or 0)
    local choices={}
    if xsign~=0 then choices[#choices+1]={x=current.x+xsign,y=current.y,z=current.z} end
    if ysign~=0 then choices[#choices+1]={x=current.x,y=current.y+ysign,z=current.z} end
    if #choices==0 then return false end

    -- Quando ambas as direcoes reduzem a distancia, alterne a prioridade
    -- depois de tentativas sem movimento, evitando insistir numa parede.
    order.cardinalAttempts=(order.cardinalAttempts or 0)+1
    if #choices==2 and order.cardinalAttempts%4>=2 then
        choices[1],choices[2]=choices[2],choices[1]
    elseif #choices==2 and math.abs(dy)>math.abs(dx) then
        choices[1],choices[2]=choices[2],choices[1]
    end

    for _,candidate in ipairs(choices) do
        local tile=g_map and g_map.getTile(candidate)
        if tile then
            local passable=true
            if type(tile.isWalkable)=='function' then
                local ok,walkable=pcall(function()return tile:isWalkable()end)
                passable=ok and walkable==true
            end
            -- Uma escada de pisar pode nao ser pathable; sua passagem
            -- ainda pode ser autorizada pelo servidor com walk direto.
            if passable or (samePos(candidate,destination) and stairTileAt(candidate)) then
                local direction=cardinalStep(current,candidate)
                local strategy=(order.cardinalAttempts-1)%(physicalOnly and 2 or 3)
                local accepted=false
                local method
                if strategy==0 then
                    method='autowalk_passo'
                    accepted=requestExactWalk(candidate)
                elseif strategy==1 and direction~=nil and g_game and type(g_game.walk)=='function' then
                    method='walk_passo'
                    local ok,res=pcall(g_game.walk,direction,false)
                    accepted=ok and res~=false
                elseif physicalOnly then
                    method='autowalk_passo'
                    accepted=requestExactWalk(candidate)
                else
                    method='use_passo'
                    accepted=useDestination(candidate)
                end
                f.nextWalkAt=now+(physicalOnly and 160 or 260)
                followDebug(f,'passo_cardinal',
                    'de='..current.x..','..current.y..
                    ' para='..candidate.x..','..candidate.y..
                    ' meta='..destination.x..','..destination.y..
                    ' metodo='..tostring(method)..' pedido='..tostring(accepted))
                -- Mesmo accepted=true nao significa que houve movimento.
                -- O proximo tick confirma pela mudanca de posicao.
                if accepted then return true end
            end
        end
    end
    return false
end

-- Passo cardinal imediato em ambos Jump Up e Jump Down, quando o andar
-- do alvo ja foi confirmado. Mantem o mesmo algoritmo rapido validado
-- para Jump Up na v20/v21, sem alterar escolha de direcao ou retry do cast.
local function fastConfirmedJumpStep(f, current, targetPos, order)
    if not order or not order.isJump or not order.confirmedFloor or
       not order.oldPos or not order.newPos or not current or not targetPos or
       current.z~=targetPos.z then return false end
    local expected=order.newPos.z<order.oldPos.z and f.jumpSpell.up or f.jumpSpell.down
    if order.spell~=expected then return false end
    local dx=targetPos.x-current.x
    local dy=targetPos.y-current.y
    local steps=math.abs(dx)+math.abs(dy)
    if steps==0 or steps>3 or math.max(math.abs(dx),math.abs(dy))>2 then return false end
    local choices={}
    if dx~=0 then choices[#choices+1]={x=current.x+(dx>0 and 1 or -1),y=current.y,z=current.z} end
    if dy~=0 then choices[#choices+1]={x=current.x,y=current.y+(dy>0 and 1 or -1),z=current.z} end
    order.fastJumpAttempts=(order.fastJumpAttempts or 0)+1
    if #choices==2 and order.fastJumpAttempts%2==0 then
        choices[1],choices[2]=choices[2],choices[1]
    end
    for _,candidate in ipairs(choices) do
        local tile=g_map and g_map.getTile(candidate)
        if tile and type(tile.isWalkable)=='function' then
            local ok,walkable=pcall(function() return tile:isWalkable() end)
            if ok and walkable==true then
                local sent,method=requestPhysicalStep(current,candidate,order.fastJumpAttempts)
                followDebug(f,expected==f.jumpSpell.up and 'jump_up_passo_rapido' or 'jump_down_passo_rapido',
                    'de='..followLogPos(current)..' para='..followLogPos(candidate)..
                    ' metodo='..tostring(method)..' pedido='..tostring(sent))
                if sent then
                    f.nextWalkAt=now+170
                    return true
                end
            end
        end
    end
    return false
end

-- v23: so antecipa a APROXIMACAO de escadas de pisar quando o
-- outro andar do alvo ja foi confirmado. Nao e um pathfinder autonomo:
-- no maximo quatro passos MANHATTAN, pelas casas carregadas e caminhaveis.
-- O passo FINAL para entrar na escada continua com useStairTarget(), que
-- ja foi validado; Use/autoWalk normal e Jump nao passam por esta rotina.
local function fastConfirmedStairApproach(f, current, entrance, stair, order)
    if not order or not order.isStair or not order.confirmedFloor or
       not order.walkOnly or order.forceUseAfterWalk or not current or
       not entrance or not stair or current.z~=entrance.z or
       current.z~=stair.z then return false end
    if now<(f.nextWalkAt or 0) then return false end
    local dx=entrance.x-current.x
    local dy=entrance.y-current.y
    local remaining=math.abs(dx)+math.abs(dy)
    if remaining<2 or remaining>4 then return false end
    local key=tostring(current.x)..','..tostring(current.y)..','..tostring(current.z)
    if order.fastStairPos~=key then
        order.fastStairPos=key
        order.fastStairTries=0
    end
    -- Duas tentativas sem movimento confirmado sao suficientes; depois
    -- devolva o controle ao fallback da v22 para evitar spam/travamentos.
    if order.fastStairTries>=2 then return false end
    local function loadedAndWalkable(p)
        local tile=g_map and g_map.getTile(p)
        if not tile or type(tile.isWalkable)~='function' then return false end
        local ok,walkable=pcall(function() return tile:isWalkable() end)
        if not ok or walkable~=true then return false end
        -- Nunca atravessar outra escada no caminho ate a entrada escolhida.
        if not samePos(p,entrance) and walkStairGeometry(p) then return false end
        return true
    end
    local sx=dx>0 and 1 or (dx<0 and -1 or 0)
    local sy=dy>0 and 1 or (dy<0 and -1 or 0)
    local routes={}
    for _,firstX in ipairs({true,false}) do
        local p={x=current.x,y=current.y,z=current.z}
        local first=nil
        local valid=true
        for stage=1,2 do
            local horizontal=(stage==1 and firstX) or (stage==2 and not firstX)
            local count=horizontal and math.abs(dx) or math.abs(dy)
            for _=1,count do
                if horizontal then p.x=p.x+sx else p.y=p.y+sy end
                local tilePos={x=p.x,y=p.y,z=p.z}
                if not loadedAndWalkable(tilePos) then valid=false; break end
                if not first then first=tilePos end
            end
            if not valid then break end
        end
        if valid and first then
            local duplicate=false
            for _,r in ipairs(routes) do
                if samePos(r,first) then duplicate=true; break end
            end
            if not duplicate then routes[#routes+1]=first end
        end
    end
    if #routes==0 then return false end
    local choice=routes[math.min(order.fastStairTries+1,#routes)]
    order.fastStairTries=order.fastStairTries+1
    local sent,method=requestPhysicalStep(current,choice,1) -- walk direto primeiro
    followDebug(f,'escada_aproximacao_rapida',
        'de='..followLogPos(current)..' para='..followLogPos(choice)..
        ' entrada='..followLogPos(entrance)..' tentativa='..tostring(order.fastStairTries)..
        ' metodo='..tostring(method)..' pedido='..tostring(sent))
    if sent then
        f.nextWalkAt=now+160
        return true
    end
    return false
end

local function approachRecovery(f, targetPos, order)
    if not targetPos or targetPos.z~=posz() then return false end
    local current=pos()
    if not order then return approach(f,targetPos,2) end
    if not order.lastMotionPos then
        order.lastMotionPos=copyPos(current)
        order.lastMotionAt=now
    elseif not samePos(order.lastMotionPos,current) then
        order.lastMotionPos=copyPos(current)
        order.lastMotionAt=now
        order.lastRecoveryAction=nil
        followDebug(f,'movimento_confirmado',current.x..','..current.y..','..current.z)
    end
    local stalled=now-(order.lastMotionAt or now)
    local dist=getDistanceBetween(current,targetPos)
    if dist==0 then return true end
    if now<(f.nextWalkAt or 0) then return false end
    local physicalOnly=order.isJump or (order.isStair and order.walkOnly)
    -- Ambos os saltos confirmados agora iniciam caminhada cardinal cedo.
    if fastConfirmedJumpStep(f,current,targetPos,order) then return true end
    if order.isJump and dist>1 and stalled<500 and not order.jumpWalkRequested then
        order.jumpWalkRequested=true
        local accepted=requestExactWalk(targetPos)
        f.nextWalkAt=now+260
        followDebug(f,'jump_autowalk_partida','pedido='..tostring(accepted))
        if accepted then return true end
    end
    local directDir=cardinalStep(current,targetPos)
    if physicalOnly and directDir~=nil then
        order.physicalAttempts=(order.physicalAttempts or 0)+1
        local sent,method=requestPhysicalStep(current,targetPos,order.physicalAttempts)
        f.nextWalkAt=now+210
        followDebug(f,'passo_fisico',method..' para='..targetPos.x..','..targetPos.y)
        return sent
    end
    local goal=pickRecoveryGoal(current,targetPos,f.flags)
    if goal and samePos(current,goal) then goal=targetPos end
    local method, sent

    -- Em distancia diagonal, a busca padrao podia repetir Use aceito sem
    -- efetuar passo algum ate expirar. Force um passo CARDINAL alcançavel,
    -- mas apenas depois de confirmar que houve estagnacao.
    if stalled>= (physicalOnly and 250 or 850)
       and tryRecoveryCardinalStep(f,current,goal or targetPos,order,physicalOnly) then
        return true
    end

    -- Primeiro utilize o motor por Use que ja funciona na persecucao normal.
    if stalled<380 then
        method='use_caminho'
        sent=approach(f,goal or targetPos,2)
    elseif stalled<950 then
        -- Quando o Use e aceito mas nao houve deslocamento, mude para autoWalk
        -- SEM depender do retorno do comando anterior.
        method='autowalk'
        sent=goal and requestExactWalk(goal) or false
        f.nextWalkAt=now+350
    else
        -- Em ultima instancia faca Use no PRIMEIRO passo do caminho, nao em
        -- tiles distantes/obstruidos que podem aceitar Use sem movimentar.
        method='use_primeiro_passo'
        if goal then
            local ok,path=pcall(findPath,current,goal,50,f.flags)
            if ok and type(path)=='table' and path[1]~=nil then
                -- Em vez de repetir o mesmo Use sem deslocamento, alterne
                -- entre passos proximos realmente presentes no caminho.
                order.recoveryStep=(order.recoveryStep or 0)+1
                local preferred=(order.recoveryStep%3)+1
                for offset=0,2 do
                    local count=math.min(#path, ((preferred+offset-1)%3)+1)
                    local candidate=copyPos(current)
                    for i=1,count do candidate=FollowSafety.direction(candidate,path[i]) end
                    if candidate and useDestination(candidate) then
                        sent=true; break
                    end
                end
            end
        end
        if not sent then
            -- AutoWalk exato tambem serve como fallback quando a API de Use
            -- aceita o pedido, mas o cliente se recusa a andar.
            sent=goal and requestExactWalk(goal) or false
        end
        f.nextWalkAt=now+350
    end
    order.lastRecoveryAction=method
    followDebug(f,'aproximando',targetPos.x..','..targetPos.y..' dist='..dist..
        ' metodo='..method..' parado='..stalled..'ms pedido='..tostring(sent))
    return sent==true
end

-- Ponto de partida: ultima casa do alvo. A parede normalmente esta uma
-- casa A FRENTE da direcao em que o alvo estava olhando. Se o jogador esta
-- diagonalmente a essa parede, dar Jump ali nao funciona, mesmo a 1 SQM da
-- ultima casa do alvo. Nao inventar posicoes de andar diferente.
local function jumpAlignment(f, order, playerPosition, departure)
    if not playerPosition or not departure or playerPosition.z~=departure.z then return nil,nil end
    local dirs={[0]={0,-1},[1]={1,0},[2]={0,1},[3]={-1,0}}
    local function wallAt(dir)
        local d=dirs[dir]
        if not d then return nil,false end
        local wall={x=departure.x+d[1],y=departure.y+d[2],z=departure.z}
        local tile=g_map.getTile(wall)
        if not tile then return wall,false end
        if stairTileAt(wall) then return wall,false end
        local ok,walkable=pcall(function() return tile:isWalkable() end)
        return wall,ok and walkable==false
    end
    -- O movimento REAL do alvo e evidencia mais confiavel do que a
    -- direcao que ficou gravada quando a criatura sumiu.
    local observedDir=nil
    local prev=f.previousTargetPos
    if prev and prev.z==departure.z then
        observedDir=cardinalStep(prev,departure)
    end
    local heading=order.dir
    -- Descer pode exigir encarar uma borda que o mapa considera caminhavel.
    -- Se confirmamos que o MESMO alvo chegou ao andar inferior, a direcao
    -- estimada pelo deslocamento de andares tem prioridade sobre a parede.
    if not (order.confirmedFloor and order.spell==f.jumpSpell.down
            and dirs[heading]) then
        local _,observedBlocked=wallAt(observedDir)
        local _,oldBlocked=wallAt(heading)
        if observedBlocked then heading=observedDir
        elseif oldBlocked then heading=order.dir
        elseif observedDir~=nil then heading=observedDir end
    end
    local wall=wallAt(heading)
    if not dirs[heading] then return nil,nil end
    -- A partir de uma casa diagonal ou de tras o salto pode sair apontado
    -- na parede errada. Aproximar do ultimo tile primeiro.
    if not samePos(playerPosition,departure) then return nil,wall end
    return heading,wall
end

local function obstacleTick(f)
    local o=f.obstaclesQueue[1]
    if not o then return false end
    local p=pos()
    local origin=o.oldPos or o.tilePos
    if not origin then f.shiftFromQueue(); return true end
    if (o.newPos and samePos(p,o.newPos)) or p.z~=origin.z then
        followDebug(f,'transicao_concluida')
        f.shiftFromQueue(); return true
    end
    -- Timeout conta o tempo sem progresso, nao apenas o tempo desde o
    -- desaparecimento. Ha ainda um limite absoluto para nao perseguir
    -- indefinidamente um alvo invisivel.
    if not o.lastMotionPos then
        o.lastMotionPos=copyPos(p); o.lastMotionAt=now
    elseif not samePos(o.lastMotionPos,p) then
        o.lastMotionPos=copyPos(p); o.lastMotionAt=now
        followDebug(f,'movimento_confirmado',p.x..','..p.y..','..p.z)
    end
    local elapsed=now-(o.created or now)
    local idle=now-(o.lastMotionAt or now)
    local timeout=o.isSearch and RECOVERY_SEARCH_MS or f.obstacleTimeout
    local absoluteLimit=o.isSearch and 6500 or 8500
    if idle>timeout or elapsed>absoluteLimit then
        followDebug(f,'recuperacao_expirada',tostring(o.isSearch and 'busca' or o.isStair and 'escada' or o.isJump and 'jump' or 'outro'))
        f.shiftFromQueue(); return true
    end
    if now<(o.obstacleWalkTime or 0) then return true end
    o.obstacleWalkTime=now+180
    local destination=o.isJump and o.oldPos or o.tilePos
    if not destination then f.shiftFromQueue(); return true end
    local distance=getDistanceBetween(p,destination)
    local tile=g_map.getTile(destination)
    if f==FollowAttack then
        local shouldLog=(not o.lastLogAt or now-o.lastLogAt>=650 or
            o.lastLogDistance~=distance or o.lastLogZ~=p.z)
        if shouldLog then
            o.lastLogAt=now; o.lastLogDistance=distance; o.lastLogZ=p.z
            followLogSnapshot('ESTADO_RECUPERACAO',f,o)
            followLogTile('DESTINO_RECUPERACAO',destination)
        end
    end

    if o.isSearch then
        -- Alguns tiles so ficam carregados quando o perseguidor se aproxima.
        -- Reavalie escadas PERTO da ultima posicao quando chegar la, antes de
        -- desistir. Nao procure escadas aleatorias por todo o mapa.
        if distance<=1 then
            local stairCandidate=likelyStair(f,destination,false)
            -- Escada de Use pode nao ser detectada no desaparecimento, mas
            -- ficar disponivel quando chegamos perto. Limite: vizinhanca de 1
            -- tile da ultima posicao, nao uma varredura pelo mapa.
            if not stairCandidate and now-(f.lastTargetMovedAt or 0)<2200 then
                stairCandidate=findStairNear(destination,nil)
            end
            if stairCandidate then
                o.isSearch=false; o.isStair=true; o.tilePos=copyPos(stairCandidate)
                o.approachPos=copyPos(destination); o.attempts=0; o.created=now
                o.walkOnly=isWalkEntryStair(stairCandidate) or (f.stairHint and f.stairHint.walkOnly and samePos(f.stairHint.position,stairCandidate)) or targetSteppedOntoStair(f,destination,stairCandidate)
                followDebug(f,'escada_reconhecida_tarde',stairCandidate.x..','..stairCandidate.y)
                return true
            end
        end
        -- Busca curta e passiva: chega a ultima posicao, mas NAO faz Jump
        -- sem nenhuma evidencia. Evita perseguir jogadores invisiveis longe.
        local destTile=g_map.getTile(destination)
        local destBlocked=false
        if destTile and type(destTile.isWalkable)=='function' then
            local ok,v=pcall(function()return destTile:isWalkable()end)
            destBlocked=ok and v==false
        end
        if distance==0 or (distance<=1 and destBlocked and idle>700) then
            if distance==0 and not o.jumpSnapshotChecked then
                local downward=likelyJumpDownAtDisappearance(f,destination)
                local upward=jumpEvidenceAtDisappearance(f,destination)
                if downward or upward then
                    o.jumpSnapshotChecked=true
                    f.jumpObstacleHint=now
                    f.jumpInferredSpell=downward and f.jumpSpell.down or f.jumpSpell.up
                    f.shiftFromQueue()
                    if f.checkifWentToJumpPos(nil,nil,destination) then
                        followDebug(f,'jump_inferido_no_local',f.jumpInferredSpell)
                        return true
                    end
                end
            end
            -- A escada de pisar pode ficar exatamente UM tile depois da
            -- ultima casa vista. Sem item reconhecivel, tente esse unico
            -- passo fisico se o alvo vinha caminhando para la.
            if distance==0 and not o.forwardStepChecked then
                o.forwardStepChecked=true
                local step=inferWalkStairAhead(f,destination)
                if step then
                    o.isSearch=false
                    o.isStair=true
                    o.walkOnly=true
                    o.inferredPhysicalProbe=true
                    o.tilePos=copyPos(step)
                    o.attempts=0
                    o.created=now
                    o.obstacleWalkTime=now
                    followDebug(f,'escada_pisar_inferida',step.x..','..step.y..','..step.z)
                    return true
                end
            end
            if distance==0 and not o.jumpSnapshotChecked then
                followDebug(f,'jump_down_sem_borda',
                    'dir='..tostring(f.lastTargetDir)..
                    ' move_age='..tostring(f.lastTargetMovedAt and (f.lostAt or now)-f.lastTargetMovedAt or '?')..
                    ' vis_age='..tostring(f.lastVisibleAt and (f.lostAt or now)-f.lastVisibleAt or '?'))
            end
            followDebug(f,'ultima_posicao_alcancada','sem transicao confirmada; recuperacao limitada')
            f.shiftFromQueue()
        else
            approachRecovery(f,destination,o)
        end
    elseif o.isStair then
        local item=stairItemAt(destination)
        local walkOnly=not o.forceUseAfterWalk and
            (o.walkOnly or (o.confirmedFloor and walkStairGeometry(destination))
             or isWalkEntryStair(destination))
        -- Adaptacao geral: usar a GEOMETRIA, nao a sprite ou coordenadas.
        -- Se um tile inicialmente classificado como fisico nao trocar de
        -- andar em algumas tentativas, experimentar Use UMA vez. Isso
        -- preserva escadas que sao walkable/pathable=false, mas requerem Use.
        if walkOnly and not o.walkProbe and not o.forceUseAfterWalk and
           not o.inferredPhysicalProbe and o.confirmedFloor and
           (o.attempts or 0)>=3 and o.lastPhysicalAttemptAt and
           now-o.lastPhysicalAttemptAt>=TRANSITION_RETRY_MS then
            o.forceUseAfterWalk=true
            o.walkOnly=false
            o.attempts=0
            walkOnly=false
            followDebug(f,'escada_pisar_sem_efeito',
                'sem mudanca de z; experimentar Use, tile='..followLogPos(destination))
        end
        local useAttempts=(o.attempts or 0)
        -- Se a classe inicial foi Use (por exemplo, sprite desconhecida)
        -- e 2 Uses nao provocaram transicao, um passo fisico controlado
        -- sera testado. Funciona para qualquer ID, apenas em piso confirmado.
        if not walkOnly and not o.walkProbeDone and not o.forceUseAfterWalk and
           o.confirmedFloor and useAttempts>=2 then
            local stepTile=g_map.getTile(destination)
            local canStep=false
            if stepTile and type(stepTile.isWalkable)=='function' then
                local ok,v=pcall(function()return stepTile:isWalkable()end)
                canStep=ok and v==true
            end
            if canStep then
                o.walkOnly=true
                o.walkProbe=true
                o.walkProbeDone=true
                o.attempts=0
                walkOnly=true
                followDebug(f,'escada_tentar_pisar',
                    'Use sem andar; teste fisico id='..tostring(item and item:getId() or '-')..
                    ' andar_confirmado='..tostring(o.confirmedFloor))
            end
        end
        -- O passo sem ID foi apenas uma sondagem: sem mudanca de andar
        -- apos duas tentativas, pare. Nao converta para Use indiscriminado.
        if o.inferredPhysicalProbe and (o.attempts or 0)>=2 then
            followDebug(f,'escada_pisar_nao_confirmada','sem troca de andar')
            f.shiftFromQueue(); return true
        end
        if o.walkProbe and (o.attempts or 0)>=2 then
            o.walkProbe=false
            o.walkOnly=false
            o.forceUseAfterWalk=true -- nao reclasificar como fisica no proximo tick
            o.attempts=0
            walkOnly=false
            followDebug(f,'escada_voltar_use','passos nao confirmaram transicao')
        end
        -- Em Chebyshev, distancia 1 pode ser diagonal: precisa posicionar
        -- numa das quatro casas cardinais antes de pisar na escada.
        local diagonalWalk=walkOnly and distance==1 and
            cardinalStep(p,destination)==nil and not samePos(p,destination)
        if distance>1 or diagonalWalk then
            local goal=destination
            if walkOnly then
                goal=pickCardinalStairEntrance(p,destination,f.flags,o.approachPos)
            end
            if goal and not samePos(p,goal) then
                -- Diagnostico pequeno: diferenciar entrada escolhida de
                -- deslocamento confirmado em caso de falha real no cliente.
                local goalText=followLogPos(goal)
                if o.lastStairGoal~=goalText then
                    o.lastStairGoal=goalText
                    followDebug(f,'escada_entrada_escolhida',
                        'de='..followLogPos(p)..' entrada='..goalText..' escada='..followLogPos(destination))
                end
                local oneStep=cardinalStep(p,goal)
                -- Sem caminho completo? A v18 esperava ate 5s para descobrir
                -- o passo que ja era valido. Se o vizinho cardinal esta livre,
                -- iniciar a caminhada imediatamente e confirmar pelo movimento.
                if walkOnly and oneStep~=nil then
                    local sent,method=requestPhysicalStep(p,goal,(o.stairAlignAttempts or 0)+1)
                    o.stairAlignAttempts=(o.stairAlignAttempts or 0)+1
                    followDebug(f,'escada_alinhar_passo',
                        'meta='..followLogPos(goal)..' metodo='..tostring(method)..
                        ' pedido='..tostring(sent))
                    o.obstacleWalkTime=now+180
                    if not sent then approachRecovery(f,goal,o) end
                elseif walkOnly and fastConfirmedStairApproach(f,p,goal,destination,o) then
                    -- Somente para entrada fisica confirmada e caminhada curta;
                    -- a v22 continua responsavel por todas as alternativas.
                    o.obstacleWalkTime=now+170
                else
                    approachRecovery(f,goal,o)
                end
            elseif not goal then
                -- Nao fique parado repetindo o diagnostico. Aproxime-se
                -- primeiro da ultima casa observada do alvo, se valida.
                local fallback=o.approachPos
                if fallback and fallback.z==p.z and not samePos(fallback,destination) then
                    followDebug(f,'escada_aproximar_ultima_pos',followLogPos(fallback))
                    approachRecovery(f,fallback,o)
                else
                    followDebug(f,'escada_sem_entrada_cardinal',destination.x..','..destination.y)
                end
            end
        else
            o.attempts=(o.attempts or 0)+1
            if o.attempts>MAX_STAIR_ATTEMPTS then f.shiftFromQueue(); return true end
            if f==FollowAttack then followLogTile('ESCADA_ALVO',destination) end
            local method=useStairTarget(destination,o.attempts,walkOnly,o.forceUseAfterWalk)
            if walkOnly then o.lastPhysicalAttemptAt=now end
            followDebug(f,'tentativa_escada',tostring(o.attempts)..' metodo='..tostring(method)..' dist='..tostring(distance)..' tipo='..(walkOnly and 'pisar' or 'use'))
            -- A primeira chamada direta de Use ja costuma resolver em ~100-200ms.
            -- Se nao houve troca de andar, antecipe moderadamente o fallback.
            o.obstacleWalkTime=now+(walkOnly and TRANSITION_RETRY_MS or 135)
        end
    elseif o.isJump then
        -- Jump ja reconhecido por Levitate? Encerrar, mesmo sem troca de piso.
        if o.orangeConfirmed then f.shiftFromQueue(); return true end
        -- A schedule de giro pode ser pulada se o usuario assumir controle
        -- manual. Nesse caso, liberar o agendamento anterior para nova tentativa.
        if o.castPending then
            if now-(o.castPendingAt or now)<440 then return true end
            o.castPending=false
            followLogAdd('JUMP_PENDING_EXPIRADO','novo agendamento permitido',nil)
        end
        local castDir,wall=jumpAlignment(f,o,p,destination)
        if distance>0 or castDir==nil then
            approachRecovery(f,destination,o)
            if castDir==nil then
                followDebug(f,'jump_aguardando_partida',
                    'jogador='..p.x..','..p.y..' partida='..destination.x..','..destination.y..
                    ' parede='..(wall and (wall.x..','..wall.y) or '?'))
            end
            return true
        end
        local exceeded=o.attempts>=f.maxJumpAttempts or
            (o.firstCastAt and now-o.firstCastAt>FOLLOW_JUMP_MAX_WINDOW_MS)
        if exceeded and o.lastCastAt and now-o.lastCastAt<750 then return true end
        if not o.spell or exceeded then
            followLogAdd('JUMP_ENCERRADO_SEM_LEVITATE',
                'tentativas='..tostring(o.attempts)..' janela='..
                tostring(o.firstCastAt and now-o.firstCastAt or 0),nil,true)
            f.shiftFromQueue(); return true
        end
        if o.lastCastAt and now-o.lastCastAt<FOLLOW_JUMP_RETRY_MS then return true end
        -- Primeira tentativa com a direcao MAIS provavel, mas nao inverter
        -- de Jump Up para Down quando o andar ja foi confirmado.
        local spell=(o.attempts==0 and o.spell) or (o.fallbackSpell or o.spell)
        if not spell then f.shiftFromQueue(); return true end
        o.castPending=true; o.castPendingAt=now
        followDebug(f,'jump_alinhado',
            'pos='..p.x..','..p.y..' parede='..
            (wall and (wall.x..','..wall.y) or '?')..' dir='..castDir)
        g_game.turn(castDir)
        if f==FollowAttack then
            followLogTile('PAREDE_JUMP',wall)
            followLogAdd('TURN_JUMP','sentDir='..tostring(castDir)..' playerDir='..
                tostring(player and player.getDirection and player:getDirection() or '?')..
                ' spell='..tostring(spell),nil,true)
        end
        local function sendJumpAfterFacing()
            if f.obstaclesQueue[1]~=o or o.orangeConfirmed or posz()~=destination.z then
                o.castPending=false
                return
            end
            local me=pos()
            if not samePos(me,destination) then o.castPending=false;return end
            o.castPending=false
            o.attempts=o.attempts+1 -- contar somente say realmente executado
            o.firstCastAt=o.firstCastAt or now
            o.lastCastAt=now
            o.lastCastSpell=spell
            o.lastCastPos=copyPos(me)
            followDebug(f,'executando_jump',spell..' dir='..castDir..' tentativa='..o.attempts)
            say(spell)
            followLogAdd('CAST_JUMP',
                'spell='..spell..' dir='..tostring(castDir)..
                ' tentativa='..tostring(o.attempts)..
                ' jogador='..followLogPos(me),nil,true)
        end
        FollowSafety.schedule(f,110,function()
            if f.obstaclesQueue[1]~=o then o.castPending=false;return end
            local correctFacing=true
            if player and type(player.getDirection)=='function' then
                local ok,dir=pcall(function()return player:getDirection()end)
                if ok then correctFacing=(dir==castDir) end
            end
            if not correctFacing then
                g_game.turn(castDir)
                FollowSafety.schedule(f,100,sendJumpAfterFacing)
            else
                sendJumpAfterFacing()
            end
        end)
        o.obstacleWalkTime=now+170
    elseif o.isCustom and distance==0 and o.customId.castSpell then
        if o.attempts>=3 then f.shiftFromQueue(); return true end
        o.attempts=o.attempts+1; say(f.defaultSpell); o.obstacleWalkTime=now+500
    elseif o.isCustom and distance<2 and not o.customId.castSpell then
        local item=findItem(f.defaultItem)
        if item and tile then g_game.useWith(item,tile); o.obstacleWalkTime=now+500
        else approachRecovery(f,destination,o) end
    elseif o.isDoor and distance<=1 then
        if tile then
            if tile:isWalkable() then approach(f,o.newPos) else useTile(tile) end
        end
        o.obstacleWalkTime=now+500
    else
        approachRecovery(f,destination)
    end
    return true
end

-- Perseguicao rapida do Follow Attack (nao vale para escada, Jump ou porta).
-- Sempre mira o proprio alvo, para ficar colado nele.
local CHASE_INTERVAL_MS = 50     -- alvo em movimento ou afastado
local CHASE_MOVING_WINDOW_MS = 450

local function chase(f)
    if #f.obstaclesQueue>0 or f.lostAt then return end
    if now<(f.nextWalkAt or 0) then return end
    local target=selected(f)
    local targetPos=target and target:getPosition()
    -- Um objeto de criatura pode manter coordenadas antigas ao desaparecer.
    if not targetPos or targetPos.z~=posz() then return end
    local current=pos()
    if samePos(current,targetPos) then return end
    local moving=f.lastTargetMovedAt~=nil and now-f.lastTargetMovedAt<=CHASE_MOVING_WINDOW_MS
    local distance=getDistanceBetween(current,targetPos)
    approach(f,targetPos)
    if f.lastApproachMethod~='no_usable_tile' and (moving or distance>1) then
        f.nextWalkAt=now+CHASE_INTERVAL_MS
    end
end

-- Reage no mesmo instante em que o alvo aparece, e trocado ou da um passo,
-- sem esperar o intervalo anterior.
local function chaseNow()
    local f=FollowAttack
    if not f.mainMacro or f.mainMacro.isOff() then return end
    if not FollowSafety.ready(f) then return end
    f.nextWalkAt=0
    chase(f)
end

FollowAttack.mainMacro=macro(50,'Follow Attack',function()
    if stackBusyUntil and stackBusyUntil>=now then return end   -- Stack Shift: o monstro do stack e alvo so por um instante
    if not FollowSafety.ready(FollowAttack) then return end
    if obstacleTick(FollowAttack) then return end
    chase(FollowAttack)
end)
addIcon('FollowAttack.mainMacro',{item=14467,text='Follow\nATK'},FollowAttack.mainMacro)
addTextEdit('FollowPlayer',storage.FollowPlayerName or 'Nome do player',function(widget,text)
    if storage.FollowPlayerName~=text then
        cancelOwned(FollowPlayer); clear(FollowPlayer); FollowPlayer.currentTargetId=nil
        FollowPlayer.selectedName=text
    end
    storage.FollowPlayerName=text
end)
FollowPlayer.mainMacro=macro(FollowPlayer.followDelay,'Follow Player',function()
    if not FollowSafety.ready(FollowPlayer) then return end
    if obstacleTick(FollowPlayer) then return end
    local target=selected(FollowPlayer)
    local targetPos=target and target:getPosition()
    local following=g_game.getFollowingCreature()
    if not targetPos or targetPos.z~=posz() then cancelOwned(FollowPlayer); return end
    if following and following:getId()~=target:getId() then
        g_game.cancelFollow(); FollowPlayer.lastCancelFollow=now+FollowPlayer.followDelay
        return
    end
    -- A missing direct path is normal when the target occupies its own tile.
    -- Keep native following and allow approach() to seek an adjacent tile.
    if not following and target:canShoot() and now>=FollowPlayer.lastCancelFollow then
        if g_game and type(g_game.follow)=='function' then
            local ok, accepted = pcall(g_game.follow, target)
            if ok and accepted ~= false then FollowPlayer.ownedId=target:getId() end
        end
    end

    -- The updated client may accept follow() without actually moving.
    -- If the player remains in place while the target is farther away,
    -- use the same path-based walker as Follow Attack as a fallback.
    if getDistanceBetween(pos(), targetPos)>0 then
        local current = pos()
        if not samePos(current,FollowPlayer.lastMovementPos) then
            FollowPlayer.lastMovementPos=copyPos(current)
            FollowPlayer.lastMovementAt=now
        elseif now-(FollowPlayer.lastMovementAt or now)>=800 then
            approach(FollowPlayer,targetPos)
        end
    else
        FollowPlayer.lastMovementPos=copyPos(pos())
        FollowPlayer.lastMovementAt=now
    end
end)
-- Lifecycle wrappers catch off/on even between scheduler ticks (switch and icon use setOff).
local function bindLifecycle(f)
    local oldOff=f.mainMacro.setOff
    if oldOff then f.mainMacro.setOff=function(val)
        if val~=false then cancelOwned(f); clear(f); f.currentTargetId=nil end
        return oldOff(val)
    end end
end
bindLifecycle(FollowAttack); bindLifecycle(FollowPlayer)
onKeyDown(function(key)
    if key=='Escape' then
        cancelOwned(FollowPlayer)
        clear(FollowAttack); clear(FollowPlayer)
        FollowAttack.currentTargetId=nil; FollowPlayer.currentTargetId=nil
        FollowAttack.manualUntil=now+FollowAttack.manualResumeDelay
    elseif movementKey(key) then manualAttempt() end
end)
onKeyPress(function(key) if movementKey(key) then manualAttempt() end end)
onCreaturePositionChange(function(creature,newPos,oldPos)
    if creature and newPos and creature:getId()==FollowAttack.currentTargetId then chaseNow() end
end)
if type(onCreatureAppear)=='function' then
    onCreatureAppear(function(creature)
        if creature and creature:getId()==FollowAttack.currentTargetId then chaseNow() end
    end)
end
if type(onAttackingCreatureChange)=='function' then
    onAttackingCreatureChange(function(creature)
        if creature and not (stackBusyUntil and stackBusyUntil>=now) then chaseNow() end
    end)
end
-- Keep identities fresh even when the main follow is delayed by native follow pacing.
macro(50,function()
    for _,f in ipairs({FollowAttack,FollowPlayer}) do
        if f.mainMacro.isOn() then FollowSafety.ready(f) end
    end
end)
local Bijuus=UI.Label()
Bijuus:setColor(corText)
Bijuus:setText(' ~~ Bijuus ~~ ')
