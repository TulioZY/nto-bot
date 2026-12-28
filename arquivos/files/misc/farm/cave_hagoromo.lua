-- Auto Hagoromo (task de Rounin Waraji) em um arquivo: saida rapida da cave, vigia de escadas, ciclo e painel.
-- Usa HagoromoTask (autoHagoromo.lua), FarmRoute (zz_RotaFarm.lua) e a rota HagoromoRouninWaraji.cfg.
-- Cada parte fica em um bloco "do ... end" para os nomes locais nao se misturarem.
-- O nome do arquivo mantem o botao logo abaixo do "Battle Pass Tasks" e antes do zz_Design.lua.

-- ============================================================ SAIDA RAPIDA DA CAVE
do

    -- Saida rapida da cave. Calcula para cada waypoint do trecho hunt quanto falta ate a saida (rota gravada, atalhos
    -- entre waypoints proximos do mesmo andar e escadas de pisar no sentido contrario) e segue sempre o menor.
    -- Andando, troca o alvo se houver ao alcance um waypoint bem mais perto da saida; so troca para quem falta MENOS,
    -- entao nao fica indo e voltando. So muda o waypoint atual do CaveBot: escadas, "use" e jumps sao da propria rota.

    local SHORTCUT = 8      -- atalho planejado entre dois waypoints
    local REACH = 12        -- ate onde procura um waypoint melhor ao redor do personagem
    local GAIN = 4          -- so troca de alvo se economizar pelo menos isso
    local STUCK_MS = 8000   -- sem avancar: descarta o atalho e recalcula
    local BACK_MS = 10000   -- tempo maximo para voltar por uma escada
    local DIRS = { ["0,-1"] = 0, ["1,0"] = 1, ["0,1"] = 2, ["-1,0"] = 3,
        ["1,-1"] = 4, ["1,1"] = 5, ["-1,1"] = 6, ["-1,-1"] = 7 }
    local PATH = { ignoreCreatures = true, precision = 1 }

    local run = nil         -- saida em andamento
    local learned = {}      -- atalhos que nao funcionaram, por rota

    local function gap(a, b)
        return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
    end

    local function say(text)
        warn("[Saida da cave] " .. text)
    end

    -- waypoints do trecho hunt. stair = pisar nele muda de andar; plain = nenhuma acao antes dele; exact = precisao 0
    local function readNodes()
        local list = CaveBot.actionList
        local nodes, inside, between = {}, false, false
        for index, child in ipairs(list and list:getChildren() or {}) do
            if child.action == "label" and tostring(child.value):lower() == "hunt" then
                inside = true
            elseif child.action == "label" and tostring(child.value):lower() == "voltar" then
                break
            elseif inside and child.action == "goto" then
                local value = tostring(child.value)
                local x, y, z = value:match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
                if x then
                    local node = { x = tonumber(x), y = tonumber(y), z = tonumber(z), index = index, plain = not between,
                        exact = value:match("^%s*%d+%s*,%s*%d+%s*,%s*%d+%s*,%s*0%s*$") ~= nil }
                    local previous = nodes[#nodes]
                    if previous and previous.z ~= node.z and not between then previous.stair = true end
                    nodes[#nodes + 1] = node
                    between = false
                end
            elseif inside and child.action ~= "label" then
                between = true
            end
        end
        return nodes
    end

    -- escadas de pisar que podem ser refeitas ao contrario: do waypoint depois da troca para o de antes dela.
    -- Escada de volta: no outro andar, um sqm a leste da usada para subir ou a oeste da usada para descer.
    local function reverseStairs(nodes)
        local edges = {}
        for u = 3, #nodes do
            local a, b = nodes[u - 1], nodes[u]
            if a.stair and a.z ~= b.z then
                local k = u - 2
                while k > 1 and nodes[k].z == a.z and gap(nodes[k], a) == 0 do k = k - 1 end
                if nodes[k].z == a.z then
                    local stair = { x = a.x + (b.z < a.z and 1 or -1), y = a.y, z = b.z }
                    edges[u] = { to = k, stair = stair, z = a.z, cost = gap(b, stair) + gap(a, nodes[k]) }
                end
            end
        end
        return edges
    end

    local function isStair(pos)
        local tile = g_map.getTile(pos)
        if not tile then return false end
        local ok, result = pcall(function() return tile:isWalkable() and not tile:isPathable() end)
        return ok and result == true
    end

    -- passos ate "to" pelo mapa; nil se nao ha caminho ou se a volta e grande demais (parede no meio)
    local function steps(from, to)
        local distance = gap(from, to)
        if distance <= 1 then return distance end
        local path = findPath(from, to, 30, PATH)
        if not path or #path > distance * 2 + 3 then return nil end
        return #path
    end

    -- quanto falta de cada waypoint ate a saida, e qual o proximo (Dijkstra a partir do ultimo)
    local function buildField()
        local nodes, blocked = run.nodes, run.blocked
        local into = {}
        for i = 1, #nodes do into[i] = {} end
        local function edge(a, b, cost, kind)
            if not blocked[a .. ">" .. b] then table.insert(into[b], { from = a, cost = math.max(cost, 1), kind = kind }) end
        end
        for i, a in ipairs(nodes) do
            if i < #nodes then
                table.insert(into[i + 1], { from = i, cost = math.max(gap(a, nodes[i + 1]), 1), kind = "next" })
            end
            local reverse = run.reverse[i]
            if reverse then edge(i, reverse.to, reverse.cost, "stair") end
            if not a.stair then
                for j, b in ipairs(nodes) do
                    if j ~= i and j ~= i + 1 and b.z == a.z and not b.stair and gap(a, b) <= SHORTCUT then
                        edge(i, j, gap(a, b), "short")
                    end
                end
            end
        end
        local left, nextNode, kind, done = { [#nodes] = 0 }, {}, {}, {}
        while true do
            local best = nil
            for i, value in pairs(left) do
                if not done[i] and (not best or value < left[best]) then best = i end
            end
            if not best then break end
            done[best] = true
            for _, e in ipairs(into[best]) do
                local value = left[best] + e.cost
                if not done[e.from] and (not left[e.from] or value < left[e.from]) then
                    left[e.from], nextNode[e.from], kind[e.from] = value, best, e.kind
                end
            end
        end
        run.left, run.nextNode, run.kind = left, nextNode, kind
    end

    -- melhor waypoint alcancavel a partir daqui: passos ate ele + quanto falta dele
    local function choose(me)
        local list = {}
        for i, node in ipairs(run.nodes) do
            if node.z == me.z and run.left[i] and gap(me, node) <= REACH and (run.avoid[i] or 0) <= now then
                list[#list + 1] = { i = i, rough = gap(me, node) + run.left[i] }
            end
        end
        table.sort(list, function(a, b) return a.rough < b.rough end)
        local best, bestTotal, tries = nil, nil, 0
        for _, item in ipairs(list) do
            if best and item.rough >= bestTotal then break end
            local walk = steps(me, run.nodes[item.i])
            tries = tries + 1
            if walk and (not best or walk + run.left[item.i] < bestTotal) then
                best, bestTotal = item.i, walk + run.left[item.i]
            end
            if tries >= 25 then break end
        end
        return best, bestTotal
    end

    local function child(node)
        local list = CaveBot.actionList
        return list:getChildren()[node.index]
    end

    local function focus(node)
        local item = child(node)
        if not item then return end
        CaveBot.resetWalking()
        CaveBot.actionList:focusChild(item)
    end

    -- force = o CaveBot deve ir direto para o alvo (sem seguir a ordem da rota)
    local function setTarget(i, from, force)
        run.target, run.from, run.force, run.since = i, from, force, now
        if force then focus(run.nodes[i]) end
    end

    local function retarget()
        run.back = nil
        local me = player:getPosition()
        local i, distance = choose(me)
        if not i then return false end
        setTarget(i, nil, true)
        return true, distance
    end

    SaidaCave = {}

    function SaidaCave.running()
        return run ~= nil
    end

    function SaidaCave.reversing()
        return run ~= nil and run.back ~= nil
    end

    function SaidaCave.stop()
        run = nil
    end

    function SaidaCave.start()
        if CaveBot.isOff() then say("ligue o CaveBot com a rota primeiro.") return false end
        local nodes = readNodes()
        if #nodes < 2 then say("a rota atual nao tem os labels hunt e voltar.") return false end
        local profile = tostring(CaveBot.getCurrentProfile() or "")
        learned[profile] = learned[profile] or {}
        run = { nodes = nodes, blocked = learned[profile], reverse = reverseStairs(nodes), checkAt = 0, avoid = {} }
        buildField()
        local ok, distance = retarget()
        if not ok then
            run = nil
            say("nao achei um waypoint da cave por perto.")
            return false
        end
        TargetBot.setOff()
        say("saindo: " .. distance .. " sqm ate a saida.")
        return true
    end

    local function block(from, to)
        run.blocked[from .. ">" .. to] = true
        buildField()
    end

    -- volta pela escada: pausa o CaveBot, anda ate o lado dela e pisa
    local function goBack(me)
        local back = run.back
        CaveBot.delay(600)
        run.since = now
        if me.z == back.z then
            run.back = nil
            setTarget(back.to, nil, true)
            return
        end
        local failed = now - back.since > BACK_MS or me.z ~= back.stair.z
        if not failed and gap(me, back.stair) <= 6 and g_map.getTile(back.stair) and not isStair(back.stair) then
            failed = true          -- nao e escada: usa outro caminho
        end
        if failed then
            say("nao deu para voltar pela escada, usando outro caminho.")
            block(back.from, back.to)
            retarget()
            return
        end
        if now < back.wait then return end
        back.wait = now + 350
        if gap(me, back.stair) <= 1 then
            local dir = DIRS[(back.stair.x - me.x) .. "," .. (back.stair.y - me.y)]
            if dir then g_game.walk(dir, false) end
        else
            local path = findPath(me, back.stair, 20, PATH)
            if path and path[1] then g_game.walk(path[1], false) end
        end
    end

    -- chegou no alvo: passa para o proximo do menor caminho
    local function advance(me)
        local current = run.target
        local target = run.nextNode[current]
        if not target then retarget() return end
        local a, b, kind = run.nodes[current], run.nodes[target], run.kind[current]
        if (run.avoid[target] or 0) > now then    -- travou indo para la ha pouco: procura outro
            run.avoid[current] = now + 30000
            if not retarget() then run.avoid = {} end
            return
        end
        if kind == "stair" then
            local reverse = run.reverse[current]
            run.back = { stair = reverse.stair, z = reverse.z, from = current, to = target, since = now, wait = 0 }
            run.since = now
            CaveBot.delay(600)
            CaveBot.resetWalking()
            return
        end
        if kind == "short" and not steps(me, b) then
            block(current, target)
            retarget()
            return
        end
        -- na ordem da rota com troca de andar ou acao no meio (jump, use, porta), quem conduz e o CaveBot
        setTarget(target, current, kind == "short" or (b.plain and not a.stair and a.z == b.z))
    end

    macro(100, function()
        if not run then return end
        if CaveBot.isOff() then run = nil return end
        local me = player:getPosition()
        if run.back then goBack(me) return end
        local exit = run.nodes[#run.nodes]
        if exit.z == me.z and gap(me, exit) <= 1 then
            run = nil
            say("na saida, voltando para a cidade.")
            CaveBot.resetWalking()
            CaveBot.gotoLabel("voltar")
            return
        end
        local node = run.nodes[run.target]
        if node.z == me.z and gap(me, node) <= (node.exact and 0 or 1) then
            advance(me)
            return
        end
        if now >= run.checkAt then
            run.checkAt = now + 500
            local best, total = choose(me)
            if best and best ~= run.target and run.left[best] < run.left[run.target] then
                local walk = node.z == me.z and (steps(me, node) or gap(me, node) * 3) or nil
                if walk and total + GAIN <= walk + run.left[run.target] then
                    setTarget(best, nil, true)
                    return
                end
            end
        end
        -- o CaveBot pode ter passado para o proximo da lista: volta ao alvo
        if run.force and CaveBot.actionList:getFocusedChild() ~= child(node) then focus(node) end
        if now - run.since > STUCK_MS then
            if run.from and run.kind[run.from] == "short" then block(run.from, run.target) end
            run.avoid[run.target] = now + 30000     -- travou neste ponto: tenta outro por 30 s
            if not retarget() then
                run.avoid, run.since = {}, now        -- nenhum outro por perto: volta a considerar todos
                retarget()
            end
        end
    end)

end

-- ============================================================ VIGIA DE ESCADAS
do

    -- Vigia de escadas das rotas Rounin Waraji e Senchou (so na hunt): se o andar mudar fora de uma troca prevista na rota,
    -- pausa o CaveBot e o TargetBot, volta pela escada ao lado e continua do mesmo waypoint.
    -- Se nao conseguir voltar, retoma a rota no waypoint mais proximo do andar onde esta (nunca desliga o CaveBot).
    -- O alarme so toca se isso se repetir muitas vezes. Registro em storage/vigia_escada.txt.

    -- perfis do CaveBot vigiados (FARM / TASK). huntOnly: so entre os labels hunt e voltar
    local ROUTES = { { name = "rouninwaraji" }, { name = "senchou", huntOnly = true } }
    local WINDOW = 3               -- folga (acoes) em torno do waypoint atual para aceitar a troca prevista
    local NEAR = 8                 -- acima disso e teleporte / morte, nao escada
    local SEARCH = 3               -- raio para procurar a escada de volta
    local STEP_MS = 1500           -- espera depois de pisar / usar
    local LIMIT_MS = 25000         -- tempo maximo para voltar
    local IDLE_MS = 60000          -- parado sem alvo: avisa

    local recovery = nil           -- volta em andamento
    local stillPos, stillSince = nil, now
    local function log(text) end

    local function alarm(text)
        warn("[Vigia escada] " .. text)
        log(text)
        pcall(playSound, "/sounds/alarm.ogg")
    end

    local function coords(pos)
        return pos.x .. "," .. pos.y .. "," .. pos.z
    end

    local function gap(a, b)
        return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
    end

    local function watchedRoute()
        local profile = tostring(CaveBot.getCurrentProfile() or ""):lower()
        for _, route in ipairs(ROUTES) do
            if profile:find(route.name, 1, true) then return route end
        end
        return nil
    end

    local function watching()
        return not CaveBot.isOff() and watchedRoute() ~= nil
    end

    -- waypoint atual, trecho vigiado (da viagem ate antes do descanso) e trocas de andar previstas
    local function routeState()
        local list = CaveBot.actionList
        local children = list and list:getChildren() or {}
        local focused = list and list:getFocusedChild()
        local current, first, last = nil, 1, #children
        local planned, previous = {}, nil
        local route = watchedRoute()
        local huntOnly = route ~= nil and route.huntOnly == true
        local top = nil                 -- andar mais alto (menor z) usado pela hunt
        if huntOnly then first, last = #children + 1, 0 end
        for index, child in ipairs(children) do
            if child == focused then current = index end
            if child.action == "label" then
                local name = tostring(child.value):lower()
                if name == (huntOnly and "hunt" or "viagem") then first = index end
                if name == (huntOnly and "voltar" or "descanso") then last = index end
            elseif child.action == "goto" then
                local x, y, z = tostring(child.value):match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
                if x then
                    local point = { x = tonumber(x), y = tonumber(y), z = tonumber(z), index = index }
                    if previous and previous.z ~= point.z then
                        planned[#planned + 1] = { from = previous, to = point }
                    end
                    previous = point
                    if index >= first and last == 0 and (not top or point.z < top) then top = point.z end
                end
            end
        end
        local inside = current ~= nil and current >= first and current <= last
        return inside, current, planned, huntOnly and top or nil
    end

    local function expected(oldPos, newPos, current, planned)
        for _, change in ipairs(planned) do
            if change.from.z == oldPos.z and change.to.z == newPos.z and gap(oldPos, change.from) <= 1
                and current >= change.from.index - WINDOW and current <= change.to.index + WINDOW then
                return true
            end
        end
        return false
    end

    VigiaEscada = { recovering = function() return recovery ~= nil end }

    local RESUME_RANGE = 40          -- waypoint mais longe que isso nao serve para retomar
    local REPEAT_MAX, REPEAT_MS = 4, 600000
    local resumes = {}

    -- alarme so quando as retomadas se repetem (algo realmente errado); o CaveBot continua ligado
    local function countResume(me)
        local fresh = { now }
        for _, at in ipairs(resumes) do
            if now - at < REPEAT_MS then fresh[#fresh + 1] = at end
        end
        resumes = fresh
        if #resumes >= REPEAT_MAX then
            resumes = {}
            alarm("retomei a rota " .. REPEAT_MAX .. " vezes em 10 min perto de " .. coords(me) .. ". Confira o caminho.")
        end
    end

    -- foca o waypoint alcancavel mais proximo no andar atual. Cacando, procura so no trecho da cave (hunt..voltar)
    local function resumeNearest(me)
        local list = CaveBot.actionList
        local children = list and list:getChildren() or {}
        local focused = list and list:getFocusedChild()
        local current, hunt, back = nil, nil, nil
        for index, child in ipairs(children) do
            if child == focused then current = index end
            if child.action == "label" then
                local name = tostring(child.value):lower()
                if name == "hunt" then hunt = index end
                if name == "voltar" then back = index end
            end
        end
        local first, last = 1, #children
        if current and hunt and back and current >= hunt and current <= back then first, last = hunt, back end
        local candidates = {}
        for index = first, last do
            local child = children[index]
            if child and child.action == "goto" then
                local x, y, z = tostring(child.value):match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
                if x and tonumber(z) == me.z then
                    local point = { x = tonumber(x), y = tonumber(y), z = tonumber(z) }
                    local distance = gap(point, me)
                    if distance <= RESUME_RANGE then
                        candidates[#candidates + 1] = { index = index, pos = point, distance = distance,
                            ahead = (current and index >= current) and 0 or 1 }
                    end
                end
            end
        end
        table.sort(candidates, function(a, b)
            if a.distance ~= b.distance then return a.distance < b.distance end
            if a.ahead ~= b.ahead then return a.ahead < b.ahead end
            return a.index < b.index
        end)
        local best = nil
        for i = 1, math.min(#candidates, 12) do
            local c = candidates[i]
            if c.distance <= 1 or findPath(me, c.pos, RESUME_RANGE * 2, { precision = 1, ignoreNonPathable = true }) then
                best = c
                break
            end
        end
        best = best or candidates[1]
        CaveBot.resetWalking()
        if best and children[best.index - 1] then
            -- o CaveBot avanca uma linha depois desta acao: foca a anterior para executar esse waypoint em seguida
            list:focusChild(children[best.index - 1])
            log("retomando no waypoint " .. coords(best.pos) .. " (acao " .. best.index .. "), estou em " .. coords(me))
        else
            log("sem waypoint no andar em " .. coords(me) .. ": a rota segue de onde esta")
        end
    end

    local function finish()
        if recovery and recovery.target then TargetBot.setOn() end
        recovery = nil
        stillPos, stillSince = nil, now
    end

    VigiaEscada.cancel = function()
        if recovery then finish() end
    end

    onPlayerPositionChange(function(newPos, oldPos)
        if recovery or not newPos or not oldPos or newPos.z == oldPos.z then return end
        if math.abs(newPos.z - oldPos.z) ~= 1 or gap(newPos, oldPos) > NEAR then return end
        if not watching() then return end
        if SaidaCave and SaidaCave.reversing() then return end   -- escada de volta usada de proposito
        local inside, current, planned = routeState()
        if not inside or expected(oldPos, newPos, current, planned) then return end
        recovery = { z = oldPos.z, from = { x = oldPos.x, y = oldPos.y, z = oldPos.z }, since = now,
            target = TargetBot.isOn(), tries = {}, wait = now + 500 }
        CaveBot.delay(2000)
        CaveBot.resetWalking()
        if recovery.target then TargetBot.setOff() end
        g_game.cancelAttackAndFollow()
        log("mudou de andar sem querer: " .. coords(oldPos) .. " -> " .. coords(newPos) .. " (acao " .. current .. ")")
    end)

    -- escada do NTO: tile que da para pisar mas o caminho automatico evita (nem sempre e amarela no minimapa)
    local function isStair(pos)
        local color = g_map.getMinimapColor(pos)
        if color >= 210 and color <= 213 then return true end
        local tile = g_map.getTile(pos)
        if not tile then return false end
        local ok, result = pcall(function() return tile:isWalkable() and not tile:isPathable() end)
        return ok and result == true
    end

    -- candidatas perto do personagem: primeiro as vizinhas, por ultimo a de baixo dos pes
    local function stairTiles(pos)
        local found = {}
        for dx = -SEARCH, SEARCH do
            for dy = -SEARCH, SEARCH do
                local at = { x = pos.x + dx, y = pos.y + dy, z = pos.z }
                if isStair(at) then
                    local distance = gap(pos, at)
                    found[#found + 1] = { pos = at, distance = distance,
                        order = (distance == 0 and 99 or distance * 10) + (dx ~= 0 and dy ~= 0 and 1 or 0) }
                end
            end
        end
        table.sort(found, function(a, b) return a.order < b.order end)
        return found
    end

    -- direcao do passo para um sqm vizinho
    local DIRS = { ["0,-1"] = 0, ["1,0"] = 1, ["0,1"] = 2, ["-1,0"] = 3,
        ["1,-1"] = 4, ["1,1"] = 5, ["-1,1"] = 6, ["-1,-1"] = 7 }

    local function walkOnto(me, pos)
        local path = findPath(me, pos, 10, { precision = 0, ignoreNonPathable = true })
        if not path or not path[1] then return false end
        g_game.walk(path[1], false)
        return true
    end

    local function stepOff(me)
        for dir, delta in pairs({ [0] = { 0, -1 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { -1, 0 } }) do
            local tile = g_map.getTile({ x = me.x + delta[1], y = me.y + delta[2], z = me.z })
            if tile and tile:isWalkable() and not isStair({ x = me.x + delta[1], y = me.y + delta[2], z = me.z }) then
                g_game.walk(dir, false)
                return
            end
        end
    end

    macro(100, function()
        if not recovery then return end
        if CaveBot.isOff() then finish() return end   -- desligado pelo jogador
        CaveBot.delay(1000)
        if now < recovery.wait then return end
        local me = player:getPosition()
        if me.z == recovery.z then
            log("voltou ao andar certo em " .. coords(me))
            CaveBot.resetWalking()
            finish()
            return
        end
        -- nao deu para voltar (sem escada por perto ou demorou): segue a rota do andar onde esta
        if now - recovery.since > LIMIT_MS or (recovery.empty and now - recovery.since > 2500) then
            log("nao consegui voltar para o andar " .. recovery.z .. " (estou em " .. coords(me) .. ")")
            resumeNearest(me)
            countResume(me)
            finish()          -- TargetBot religado
            return
        end
        -- primeira escada ainda nao esgotada: pisa nela; se nao mudar de andar, tenta usar
        local stairs = stairTiles(me)
        if #stairs == 0 and not recovery.empty then
            recovery.empty = true
            log("nenhuma escada perto de " .. coords(me))
        end
        for _, stair in ipairs(stairs) do
            local key = coords(stair.pos)
            local tries = recovery.tries[key] or 0
            if tries < 4 then
                if stair.distance == 0 then
                    if tries == 0 then
                        stepOff(me)             -- caiu em cima dela: sai para pisar de novo
                        recovery.tries[key] = 1
                    else
                        local tile = g_map.getTile(stair.pos)
                        if tile and tile:getTopUseThing() then use(tile:getTopUseThing()) end
                        recovery.tries[key] = tries + 1
                    end
                    recovery.wait = now + STEP_MS
                elseif stair.distance == 1 then
                    if tries < 2 then
                        g_game.walk(DIRS[(stair.pos.x - me.x) .. "," .. (stair.pos.y - me.y)], false)
                    else
                        local tile = g_map.getTile(stair.pos)
                        if tile and tile:getTopUseThing() then use(tile:getTopUseThing()) end
                    end
                    log("tentando a escada " .. key .. " (" .. (tries < 2 and "pisar" or "usar") .. ")")
                    recovery.tries[key] = tries + 1
                    recovery.wait = now + STEP_MS
                elseif walkOnto(me, stair.pos) then
                    recovery.wait = now + 300
                else
                    recovery.tries[key] = 4   -- sem caminho
                end
                return
            end
        end
    end)

    -- parado muito tempo sem alvo (player bloqueando, canto preso): so avisa
    macro(1000, function()
        if recovery or not watching() then stillPos = nil return end
        local inside, current, _, top = routeState()
        local me = player:getPosition()
        -- acima do andar mais alto da hunt (ex.: o bot foi reiniciado la em cima): desce
        if inside and top and me.z < top then
            recovery = { z = me.z + 1, from = me, since = now, target = TargetBot.isOn(), tries = {}, wait = now + 500 }
            if recovery.target then TargetBot.setOff() end
            g_game.cancelAttackAndFollow()
            log("acima dos andares da hunt em " .. coords(me) .. ": descendo")
            return
        end
        if not inside or g_game.getAttackingCreature() or not stillPos or stillPos.x ~= me.x or stillPos.y ~= me.y
            or stillPos.z ~= me.z then
            stillPos, stillSince = me, now
            return
        end
        if now - stillSince > IDLE_MS then
            log("parado ha 1 minuto em " .. coords(me) .. " (acao " .. current .. ")")
            resumeNearest(me)
            countResume(me)
            stillSince = now
        end
    end)

end

-- ============================================================ CICLO E PAINEL
do

    -- Auto Task Hagoromo: painel (botao na aba Macros) e ciclo da rota HagoromoRouninWaraji.
    -- Pega a task de Rounin Waraji, caca ate completar, sai da cave pelo caminho curto, confere no Hagoromo e
    -- repete ate o limite do dia informado pelo servidor (3, ou mais com o passe).
    -- Usa HagoromoTask (autoHagoromo.lua), SaidaCave e FarmRoute. Nunca cancela task nem compra nada.

    local MOB = "Rounin Waraji"
    local PROFILE = "HagoromoRouninWaraji"
    local ROUTE = PROFILE:lower()
    local RETRY_MS = 5000        -- espera entre tentativas de iniciar a saida
    local MIN_KILLS = 5          -- abates antes de estimar o ritmo
    local MIN_HUNT_MS = 60000    -- tempo de caca antes de estimar o ritmo

    local lastTry = 0
    local lastCount = nil        -- ultima contagem vista (para somar os abates do dia)
    local idaStart, voltaStart = nil, nil
    local lastTick = now
    local stats                  -- storage.hagoromoPainel

    local function today()
        local ok, day = pcall(function() return os.date("%Y-%m-%d") end)
        return ok and day or "?"
    end

    local function loadStats()
        stats = storage.hagoromoPainel
        if type(stats) ~= "table" or stats.day ~= today() then
            local old = type(stats) == "table" and stats or {}
            -- novo dia: zera abates e tempo de caca, mantem os tempos de viagem ja medidos
            stats = { day = today(), kills = 0, huntMs = 0, ida = old.ida, volta = old.volta }
            storage.hagoromoPainel = stats
        end
    end
    loadStats()

    local function counting()
        local task = storage.hagoromo
        if not task or task.mob ~= MOB:lower() then return nil end
        return math.min(task.base + task.kills, task.total), task.total
    end

    local function done()
        local count, total = counting()
        if not count then return true end   -- sem task conhecida: confere no NPC
        return count >= total
    end

    local function onRoute()
        return tostring(CaveBot.getCurrentProfile() or ""):lower() == ROUTE
    end

    -- trecho da rota em que o CaveBot esta, pelo ultimo label conhecido antes do waypoint atual
    local SECTIONS = { inicio = "preparando", hospital = "hospital / bless", viagem = "conferindo stamina",
        hagoromo = "no Hagoromo", farmnpc1 = "indo para a cave", hunt = "cacando", voltar = "voltando",
        descanso = "descansando", kamui = "saindo do Kamui" }

    local function section()
        if not onRoute() then return nil end
        local list = CaveBot.actionList
        local focused = list and list:getFocusedChild()
        if not focused then return nil end
        local current = "inicio"
        for _, child in ipairs(list:getChildren()) do
            if child.action == "label" then
                local name = tostring(child.value):lower()
                if SECTIONS[name] then current = name end
            end
            if child == focused then return current end
        end
        return nil
    end

    HagoromoAuto = {}
    HagoromoAuto.runState = nil   -- running / done / failed / stopped (lido pela Fila diaria)
    function HagoromoAuto.isRunning()
        return not CaveBot.isOff() and tostring(CaveBot.getCurrentProfile() or ""):lower() == ROUTE
    end

    -- Multi-cliente: progresso da task do Hagoromo (nome, abates, total) enquanto a rota esta rodando
    function HagoromoAuto.progress()
        if CaveBot.isOff() or not onRoute() then return nil end
        local count, total = counting()
        if not count or count >= total then return nil end   -- sem task ou ja completa (voltando para entregar/pegar outra)
        -- tasks do dia: concluidas (a em andamento nao conta) e quantas ainda faltam fazer, ate o limite diario (com passe, 6)
        local view = (HagoromoTask.lastView and HagoromoTask.lastView()) or (stats and stats.view)
        local day = nil
        if view and view.max then
            local completed = math.max(view.used - ((count < total) and 1 or 0), 0)
            day = { done = completed, max = view.max, left = math.max(view.max - completed, 0) }
        end
        return MOB, count, total, day
    end

    local travelling = false   -- indo para a cave ou voltando: sem TargetBot

    local function stopRoute()
        CaveBot.gotoLabel("inicio")   -- ao religar, recomeca do inicio
        CaveBot.setOff()
    end

    -- no Hagoromo: aceita ou confirma a task; no limite do dia encerra a rota sem alarme de falha
    function HagoromoAuto.visit(retries)
        TargetBot.setOff()
        local finished = false
        local result = HagoromoTask.accept(MOB, retries, function(view)
            finished = true
            storage.hagoromo = nil
            stats.finished = true
            warn("[Hagoromo] tasks do dia concluidas (" .. view.used .. "/" .. view.max .. "). CaveBot desligado.")
            -- fim normal das tasks do dia: sem alarme (nao e pedido de ajuda)
            return true
        end)
        if finished then
            storage.hagoromoFeito = os.time()      -- a Fila diaria pula o Hagoromo ate o proximo reinicio das tasks
            HagoromoAuto.runState = "done"
            stopRoute()
            return true
        end
        if result == true then
            if not counting() then
                warn("[Hagoromo] nao consegui iniciar a contagem da task. CaveBot desligado.")
                pcall(playSound, "/sounds/alarm.ogg")
                HagoromoAuto.runState = "failed"
                CaveBot.setOff()
                return "retry"
            end
            if voltaStart then stats.volta, voltaStart = now - voltaStart, nil end
            stats.finished = nil
            idaStart = now      -- TargetBot segue desligado ate o label hunt da rota
        end
        return result
    end

    function HagoromoAuto.start()
        if not TargetBot or not CaveBot then return end
        -- iniciar manual zera o contador de mortes
        storage.hagoromoMortes, storage.hagoromoMorreu = 0, nil
        storage.hagoromoParar, storage.hagoromoParado = nil, nil
        HagoromoAuto.runState = "running"
        CaveBot.setCurrentProfile(PROFILE)
        CaveBot.gotoLabel("inicio")
    end

    function HagoromoAuto.stop()
        HagoromoAuto.runState = "stopped"
        SaidaCave.stop()
        CaveBot.setOff()
    end

    macro(500, function()
        loadStats()
        local elapsed = math.min(now - lastTick, 2000)
        lastTick = now
        local count = counting()
        if count and lastCount and count > lastCount then stats.kills = stats.kills + count - lastCount end
        lastCount = count

        if CaveBot.isOff() or not onRoute() then return end
        local where = section()
        -- no caminho os mobs atrasam e sao perigosos: TargetBot desligado na ida, na saida da cave e na volta
        -- (quem bloquear a passagem continua sendo atacado pelo proprio CaveBot)
        local travel = where == "farmnpc1" or where == "voltar" or SaidaCave.running()
        if travel and FarmRoute and FarmRoute.fighting then travel = false end   -- preso entre monstros: o TargetBot precisa lutar
        if travel then
            if TargetBot.isOn() then
                TargetBot.setOff()
                g_game.cancelAttackAndFollow()
            elseif not travelling then
                g_game.cancelAttackAndFollow()
            end
        end
        travelling = travel
        if where == "hunt" then
            if idaStart then stats.ida, idaStart = now - idaStart, nil end
            if not done() then stats.huntMs = stats.huntMs + elapsed end
        end

        if SaidaCave.running() or (VigiaEscada and VigiaEscada.recovering()) then return end
        if where ~= "hunt" or not done() or now - lastTry < RETRY_MS then return end
        lastTry = now
        voltaStart = voltaStart or now
        warn("[Hagoromo] task completa: voltando para o Hagoromo.")
        SaidaCave.start()
    end)

    -- ---------------------------------------------------------------- mortes
    -- Conta as mortes enquanto a rota roda. Com "Parar apos 3 mortes" marcado, na terceira compra a bless,
    -- desliga o CaveBot e fica no hospital. Morte = tela de morte do cliente (jutsu de fuga nao conta).
    local MAX_DEATHS = 3
    local HOSPITAL = { x = 1077, y = 913, z = 7 }
    local BACK_MS = 20000        -- nao apareceu no hospital: recomeca a rota mesmo assim
    local deathShown, lastDeath, back = false, -60000, nil

    local function deathScreen()
        local ok, result = pcall(function()
            local module = modules.game_playerdeath
            if type(module) ~= "table" then return nil end
            return module.deathWindow ~= nil
        end)
        if ok then return result end
        return nil
    end

    local function died()
        if CaveBot.isOff() or not onRoute() or now - lastDeath < 15000 then return end
        lastDeath = now
        storage.hagoromoMortes = (storage.hagoromoMortes or 0) + 1
        storage.hagoromoMorreu = true
        SaidaCave.stop()
        if VigiaEscada.cancel then VigiaEscada.cancel() end
        TargetBot.setOff()
        if storage.hagoromoLimite and storage.hagoromoMortes >= MAX_DEATHS then
            storage.hagoromoParar = true
            warn("[Hagoromo] " .. storage.hagoromoMortes .. "a morte: vou comprar a bless e parar no hospital.")
        else
            warn("[Hagoromo] morte " .. storage.hagoromoMortes .. ": voltando pelo hospital.")
        end
    end

    -- no lugar do AutoFarm.bless na rota: depois da bless, para se o limite de mortes foi atingido
    function HagoromoAuto.bless(retries)
        local result = AutoFarm.bless(retries)
        if result ~= true or not storage.hagoromoParar then return result end
        local me, sakura = player:getPosition(), false
        for _, creature in ipairs(getSpectators()) do
            local at = creature:getPosition()
            if creature:isNpc() and at and at.z == me.z and creature:getName():lower():find("sakura", 1, true)
                and math.max(math.abs(at.x - me.x), math.abs(at.y - me.y)) <= 3 then
                sakura = true
            end
        end
        if not sakura then      -- a bless nao foi conferida: tenta o caminho do hospital de novo
            CaveBot.gotoLabel("Hospital")
            return true
        end
        storage.hagoromoParar, storage.hagoromoParado = nil, true
        warn("[Hagoromo] " .. tostring(storage.hagoromoMortes) .. " mortes: bless conferida, CaveBot desligado.")
        pcall(playSound, "/sounds/alarm.ogg")
        HagoromoAuto.runState = "failed"
        stopRoute()
        return true
    end

    onTextMessage(function(mode, text)
        if deathScreen() == nil and tostring(text):find("You are dead") then died() end
    end)

    macro(200, function()
        local shown = deathScreen()
        if shown and not deathShown then died() end
        deathShown = shown == true
        if not storage.hagoromoMorreu or shown or CaveBot.isOff() or not onRoute() then
            back = nil
            return
        end
        back = back or now
        local me = player:getPosition()
        local there = me.z == HOSPITAL.z and math.max(math.abs(me.x - HOSPITAL.x), math.abs(me.y - HOSPITAL.y)) <= 20
        if not there and now - back < BACK_MS then return end
        storage.hagoromoMorreu, back = nil, nil
        TargetBot.setOff()
        CaveBot.resetWalking()
        CaveBot.gotoLabel(there and "Hospital" or "inicio")
    end)

    -- O Auto Hagoromo nao mexe mais no looting. Isto so religa quem foi atualizado com ele suspenso.
    if storage.hagoromoLoot and LootingSwitch then LootingSwitch.set(true) end
    storage.hagoromoLoot = nil

    -- ---------------------------------------------------------------- painel
    local function duration(ms)
        if not ms then return "--" end
        local minutes = math.floor(ms / 60000 + 0.5)
        if minutes < 1 then return "menos de 1min" end
        if minutes < 60 then return minutes .. "min" end
        return math.floor(minutes / 60) .. "h " .. string.format("%02d", minutes % 60) .. "min"
    end

    -- abates por milissegundo de caca; nil enquanto ha pouco dado
    local function rate()
        if stats.kills < MIN_KILLS or stats.huntMs < MIN_HUNT_MS then return nil end
        return stats.kills / stats.huntMs
    end

    -- tempo para terminar a task atual e todas as do dia (nil = ainda sem dados)
    local function estimate()
        local speed, count, total = rate(), counting()
        local view = HagoromoTask.lastView and HagoromoTask.lastView() or stats.view
        if not speed or not count then return nil, nil end
        local where = section()
        local current = (total - count) / speed
        if where ~= "hunt" and where ~= "voltar" and count < total then current = current + (stats.ida or 0) end
        if not view then return current, nil end
        local left = math.max(view.max - view.used, 0)
        local travel = (stats.ida or 0) + (stats.volta or 0)
        return current, current + (stats.volta or 0) + left * (travel + total / speed)
    end

    local function rows()
        local view = HagoromoTask.lastView and HagoromoTask.lastView()
        if view then stats.view = { used = view.used, max = view.max, passe = view.passe } end
        view = stats.view
        local count, total = counting()
        local where = section()
        local state = "parado"
        if storage.hagoromoParado then state = "parado: limite de mortes"
        elseif stats.finished then state = "tasks do dia concluidas"
        elseif not CaveBot.isOff() and onRoute() then
            state = SaidaCave.running() and "saindo da cave" or SECTIONS[where] or "rodando"
        end
        local speed = rate()
        local current, all = estimate()
        local completed = view and (view.used - ((count and count < total) and 1 or 0)) or nil
        local minutes = stamina()
        return {
            state = "Estado: " .. state,
            task = view and ("Task: " .. view.used .. " de " .. view.max .. " (" .. math.max(completed, 0) .. " concluidas)")
            or "Task: fale com o Hagoromo",
            left = "Faltam pegar: " .. (view and math.max(view.max - view.used, 0) or "--"),
            passe = "Passe: " .. (view and view.passe ~= nil and (view.passe and "ativo" or "inativo") or "--"),
            kills = count and ("Abates: " .. count .. " / " .. total .. " (faltam " .. (total - count) .. ")") or "Abates: --",
            day = "Abates hoje: " .. stats.kills,
            deaths = "Mortes: " .. (storage.hagoromoMortes or 0) .. (storage.hagoromoLimite and " / 3" or ""),
            speed = "Ritmo: " .. (speed and (math.floor(speed * 3600000 + 0.5) .. " por hora") or "medindo..."),
            eta = "Termina esta task: " .. (count and count >= total and "completa" or duration(current)),
            etaDay = "Termina o dia: " .. duration(all),
            travel = "Ida: " .. duration(stats.ida) .. "  |  Volta: " .. duration(stats.volta),
            stamina = "Stamina: " .. math.floor(minutes / 60) .. "h " .. string.format("%02d", minutes % 60) .. "min (descansa < 20h)",
        }
    end

    -- cores: verde = bom / andando, amarelo = atencao, vermelho = parado / baixo, azul = estimativas
    local GREEN, YELLOW, RED, BLUE, ORANGE, WHITE, GRAY = "#5CFF7A", "#FFD75E", "#FF6B6B", "#6FD6FF",
        "#FFA23A", "#FFFFFF", "#A8A8A8"

    local function colors()
        local count, total = counting()
        local minutes = stamina()
        local view = stats.view
        local running = not CaveBot.isOff() and onRoute()
        local state = RED
        local deaths = storage.hagoromoMortes or 0
        if stats.finished and not storage.hagoromoParado then state = GREEN
        elseif running then
            state = (section() == "hunt" and not SaidaCave.running()) and GREEN or YELLOW
        end
        local kills = WHITE
        if count then kills = count >= total and GREEN or YELLOW end
        return {
            state = state,
            task = ORANGE,
            left = (view and view.max <= view.used) and GREEN or ORANGE,
            passe = (view and view.passe) and GREEN or GRAY,
            kills = kills,
            day = WHITE,
            deaths = deaths == 0 and GREEN or (deaths == 1 and YELLOW or RED),
            speed = WHITE,
            eta = (count and count >= total) and GREEN or BLUE,
            etaDay = BLUE,
            travel = GRAY,
            stamina = minutes < 1200 and RED or (minutes < 1320 and YELLOW or GREEN),   -- avisa 2h antes de descansar
        }
    end

    local ROWS = { "state", "task", "left", "passe", "kills", "day", "speed", "eta", "etaDay", "travel", "stamina", "deaths" }

    local layout = [[
UIWindow
  size: 280 318
  padding: 10
  background-color: #000000CC
  draggable: true
  focusable: true
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    font: verdana-11px-rounded
    text: ~~ AUTO HAGOROMO ~~
    color: ]] .. corText .. "\n"
    for _, id in ipairs(ROWS) do
        layout = layout .. "\n  Label\n    id: " .. id .. "\n    anchors.top: prev.bottom\n    anchors.left: parent.left\n"
            .. "    anchors.right: parent.right\n    margin-top: " .. (id == "state" and 8 or 3)
            .. "\n    font: verdana-11px-rounded\n    color: #FFFFFF\n"
    end
    layout = layout .. [[

  CheckBox
    id: limitCheck
    anchors.bottom: startButton.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-bottom: 6
    text: Parar apos 3 mortes
    font: verdana-11px-rounded

  Button
    id: startButton
    text: Iniciar
    anchors.bottom: closeButton.top
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 4
    width: 140

  Button
    id: closeButton
    text: Fechar
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    width: 80
]]

    local window = setupUI(layout, g_ui.getRootWidget())
    if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, false) end
    window:breakAnchors()
    window:setPosition(storage.hagoromoPos or { x = 90, y = 130 })
    window:hide()
    window.onDragLeave = function(widget)
        storage.hagoromoPos = widget:getPosition()
        return true
    end

    local function update()
        for id, text in pairs(rows()) do window[id]:setText(text) end
        for id, color in pairs(colors()) do window[id]:setColor(color) end
        local running = not CaveBot.isOff() and onRoute()
        window.startButton:setText(running and "Parar" or "Iniciar")
        window.startButton:setColor(running and RED or GREEN)
    end

    window.startButton.onClick = function()
        if not CaveBot.isOff() and onRoute() then HagoromoAuto.stop() else HagoromoAuto.start() end
        update()
    end
    window.closeButton.onClick = function()
        storage.hagoromoAberto = nil
        window:hide()
    end
    window.limitCheck:setChecked(storage.hagoromoLimite == true)
    window.limitCheck.onClick = function()
        storage.hagoromoLimite = not storage.hagoromoLimite
        window.limitCheck:setChecked(storage.hagoromoLimite)
        if not storage.hagoromoLimite then storage.hagoromoParar = nil end
        update()
    end

    macro(1000, function()
        if window:isVisible() then update() end
    end)

    -- aba Macros, logo abaixo do "Battle Pass Tasks" (o nome deste arquivo carrega em seguida ao dele)
    setDefaultTab("Macros")
    UI.Button("AUTO HAGOROMO", function()
        storage.hagoromoAberto = true
        update()
        window:show()
        window:raise()
        window:focus()
    end)

    -- usado pela Fila diaria: abre ou fecha este painel
    function HagoromoAuto.showPanel(on)
        if on then
            storage.hagoromoAberto = true
            update()
            window:show()
            window:raise()
        else
            storage.hagoromoAberto = nil
            window:hide()
        end
    end

    -- estava aberto antes de reiniciar o bot: reabre (o macro acima preenche os dados)
    if storage.hagoromoAberto then window:show() end

end
