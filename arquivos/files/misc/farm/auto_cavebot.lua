-- Arquivo mesclado em 2026-12-05 (organizacao): autoFarm.lua, autoHospital.lua, zz_AlertaCavebot.lua. Cada parte roda isolada; os arquivos originais estao em history\20261205-organizar-kakashi.

-- ======================== autoFarm.lua ========================
(function()
    -- Funcoes para cavebots automaticos de farm/tasks.
    -- Uso na rota (acao function):
    --   return AutoFarm.bless(retries)
    -- Se o NPC nao estiver por perto (relog no meio da rota), a funcao so segue a rota.
    -- Com o NPC presente, uma falha desliga o CaveBot, toca alarme e fica no mesmo ponto.

    AutoFarm = { states = {} }

    local RANGE = 3           -- distancia maxima do NPC
    local SKIP_MS = 1500      -- sem o NPC por perto, segue a rota
    local OPEN_MS = 4000      -- esperando a janela
    local TRIES = 3           -- quantas vezes tenta abrir a janela
    local BUY_MS = 1000       -- janela carregada antes de comprar
    local RESULT_MS = 3000    -- servidor responder antes de fechar
    local REOPEN_MS = 1500    -- intervalo antes de falar de novo
    local STALE_MS = 3000     -- sem chamadas: CaveBot pausado

    local function fail(key, reason)
        AutoFarm.states[key] = nil
        warn('[Auto Farm] ' .. reason .. ' CaveBot desligado; a rota ficou neste ponto.')
        pcall(playSound, '/sounds/alarm.ogg')
        CaveBot.setOff()
        return 'retry'
    end

    local function findNpc(part)
        local origin = player:getPosition()
        for _, creature in ipairs(getSpectators()) do
            local position = creature:getPosition()
            if creature:isNpc() and creature:getName():lower():find(part, 1, true) and position
                and position.z == origin.z
                and math.max(math.abs(position.x - origin.x), math.abs(position.y - origin.y)) <= RANGE then
                return creature
            end
        end
        return nil
    end

    local function go(state, phase)
        state.phase, state.since = phase, now
    end

    local function getState(key, retries)
        local state = AutoFarm.states[key]
        if not state or retries == 0 or now - state.last > STALE_MS then
            state = { tries = 0, sent = false, last = now }
            go(state, 'find')
            AutoFarm.states[key] = state
        end
        state.last = now
        return state
    end

    ------------------------------------------ BLESS (SAKURA) ------------------------------------------
    -- Sem a Sakura por perto nao ha o que conferir: a rota continua.
    -- O estado da janela da Sakura e legivel: confere se ja tem bless, se ha gold bar
    -- suficiente e, depois de comprar, abre de novo para confirmar.
    local function sakuraModule()
        local ok, m = pcall(function() return modules.game_npc end)
        if ok and m and type(m.sakura) == 'table' and type(m.sakuraAct) == 'function'
            and type(m.sakuraClose) == 'function' then
            return m
        end
        return nil
    end

    function AutoFarm.bless(retries)
        local state = getState('bless', retries)
        CaveBot.delay(200)

        if not findNpc('sakura') then
            -- pequena espera para as criaturas carregarem
            if state.missingSince == nil then state.missingSince = now end
            if now - state.missingSince >= SKIP_MS then
                AutoFarm.states.bless = nil
                info('[Auto Farm] Sakura nao esta por perto; seguindo sem conferir a bless.')
                return true
            end
            return 'retry'
        end
        state.missingSince = nil

        local m = sakuraModule()
        if not m then return fail('bless', 'Funcoes da Sakura nao acessiveis.') end

        if state.phase == 'find' then
            local npc = findNpc('sakura')
            if npc then
                state.tries = state.tries + 1
                state.oldData, state.saidBless = m.sakura.data, false   -- so vale resposta NOVA
                NPC.say('hi ' .. npc:getName())
                go(state, 'open')
            end

        elseif state.phase == 'open' then
            local data = m.sakura.data
            if m.sakura.active == true and type(data) == 'table' and data ~= state.oldData then
                state.tries = 0
                if data.blessed then
                    info('[Auto Farm] bless ' .. (state.sent and 'comprada e confirmada.' or 'ja ativa.'))
                    m.sakuraClose()
                    go(state, 'done')
                elseif state.sent then
                    return fail('bless', 'Comprei a bless mas ela nao consta como ativa.')
                elseif (tonumber(data.haveGoldBars) or 0) < (tonumber(data.cost) or 20) then
                    return fail('bless', 'Gold bar insuficiente para a bless: tem ' .. (tonumber(data.haveGoldBars) or 0)
                        .. ', precisa de ' .. (tonumber(data.cost) or 20) .. '.')
                else
                    go(state, 'buy')
                end
            elseif now - state.since > OPEN_MS then
                if not state.saidBless then
                    state.saidBless = true     -- caso a janela so abra com a palavra
                    NPC.say('bless')
                    go(state, 'open')
                elseif state.tries >= TRIES then
                    return fail('bless', 'A janela da Sakura nao abriu.')
                else
                    NPC.say('bye')
                    go(state, 'reopen')
                end
            end

        elseif state.phase == 'buy' then
            if now - state.since >= BUY_MS then
                if m.sakura.active ~= true then
                    return fail('bless', 'A janela da Sakura fechou antes da compra.')
                end
                state.sent = true            -- marcado antes: no maximo uma compra por visita
                m.sakuraAct('bless')
                go(state, 'result')
            end

        elseif state.phase == 'result' then
            if now - state.since >= RESULT_MS then
                m.sakuraClose()
                go(state, 'reopen')
            end

        elseif state.phase == 'reopen' then
            if now - state.since >= REOPEN_MS then go(state, 'find') end

        elseif state.phase == 'done' then
            if now - state.since >= REOPEN_MS then
                AutoFarm.states.bless = nil
                return true
            end
        end
        return 'retry'
    end
end)()

-- ======================== autoHospital.lua ========================
;(function()
    -- Hospital de outras cidades. Se o personagem APARECE (morte ou relog) num desses pontos com o
    -- CaveBot ligado, troca para HOSPITAL_<cidade>: caminho ate a bless, Minoru, viagem para
    -- Konoha e volta ao cavebot que estava rodando. O hospital de Konoha continua como era.
    -- As rotas HOSPITAL_<cidade> usam: AutoHospital.bless / arrived / finish.

    local CITIES = {   -- onde o personagem aparece em cada cidade (1o waypoint da rota)
        Amegakure = { x = 971, y = 1427, z = 4 },
        Iwagakure = { x = 1874, y = 1254, z = 6 },
        Kirigakure = { x = 1139, y = 1178, z = 7 },
        Kumogakure = { x = 2335, y = 1445, z = 2 },
        Sunagakure = { x = 659, y = 1120, z = 6 },
    }
    local SPAWN_RANGE = 3    -- ao surgir (morte / relog)
    local START_RANGE = 10   -- ao ligar o CaveBot dentro do hospital
    local KONOHA = { x = 1025, y = 906, z = 7 }   -- chegada da viagem em Konoha
    local PREFIX = "HOSPITAL_"

    AutoHospital = {}

    local lastPos, pending, state, arrival = nil, nil, nil, nil

    local function distance(a, b)
        if a.z ~= b.z then return 9999 end
        return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
    end

    local function cityAt(pos, range)
        for city, spawn in pairs(CITIES) do
            if distance(pos, spawn) <= range then return city end
        end
    end

    local function fail(reason)
        state, arrival = nil, nil
        warn("[Hospital] " .. reason .. " CaveBot desligado.")
        pcall(playSound, "/sounds/alarm.ogg")
        CaveBot.setOff()
        return "retry"
    end

    -- vigia: age quando o personagem surge no hospital (entrou no jogo ou foi teleportado)
    -- ou quando o CaveBot e ligado estando no hospital
    local wasOn, range = false, SPAWN_RANGE

    macro(300, function()
        local pos = player:getPosition()
        local appeared = not lastPos or distance(pos, lastPos) > 10
        lastPos = { x = pos.x, y = pos.y, z = pos.z }
        local on = CaveBot.isOn()
        local switchedOn = on and not wasOn
        wasOn = on
        if switchedOn and cityAt(pos, START_RANGE) then
            pending, range = cityAt(pos, START_RANGE), START_RANGE
        elseif appeared then
            pending, range = cityAt(pos, SPAWN_RANGE), SPAWN_RANGE
        end
        if not pending or not on then return end
        if cityAt(pos, range) ~= pending then pending = nil return end
        local current = tostring(CaveBot.getCurrentProfile() or "")
        local city = pending
        pending = nil
        if current:sub(1, #PREFIX) == PREFIX then return end
        if not g_resources.fileExists(configDir .. "/cavebot_configs/" .. PREFIX .. city .. ".cfg") then
            return fail("Falta a rota " .. PREFIX .. city .. ".")
        end
        storage.hospital = { back = current, city = city }
        warn("[Hospital] renascido em " .. city .. ": comprando bless e voltando para " .. current .. ".")
        CaveBot.setCurrentProfile(PREFIX .. city)
    end)

    local function findNpc(part)
        local me = player:getPosition()
        for _, creature in ipairs(getSpectators()) do
            if creature:isNpc() and creature:getName():lower():find(part, 1, true)
                and distance(creature:getPosition(), me) <= 3 then
                return creature
            end
        end
    end

    -- Sakura (Konoha/Kiri): compra conferida pelo AutoFarm.
    -- Hiourinin (demais): o bot nao consegue ler a janela, entao pede a bless uma unica vez.
    function AutoHospital.bless(retries)
        if findNpc("sakura") then
            state = nil
            return AutoFarm.bless(retries)
        end
        CaveBot.delay(200)
        if not state or retries == 0 then state = { phase = "find", since = now } end

        if state.phase == "find" then
            local npc = findNpc("hiourinin")
            if npc then
                NPC.say("hi " .. npc:getName())
                state = { phase = "open", since = now }
            elseif now - state.since > 4000 then
                return fail("NPC da bless nao encontrado.")
            end
        elseif state.phase == "open" and now - state.since >= 2500 then
            local ok, npcModule = pcall(function() return modules.game_npc end)
            if not ok or not npcModule or type(npcModule.hiourininAct) ~= "function" then
                return fail("Funcoes do Hiourinin nao acessiveis.")
            end
            npcModule.hiourininAct("buy_bless")
            state = { phase = "close", since = now, module = npcModule }
        elseif state.phase == "close" and now - state.since >= 2500 then
            if type(state.module.hiourininClose) == "function" then state.module.hiourininClose() end
            state = nil
            warn("[Hospital] bless pedida ao Hiourinin (sem como conferir; veja se ha gold bar).")
            return true
        end
        return "retry"
    end

    -- depois do "konohagakure": espera o teleporte
    function AutoHospital.arrived(retries)
        CaveBot.delay(500)
        if retries == 0 or not arrival then arrival = now end
        if distance(player:getPosition(), KONOHA) <= 10 then
            arrival = nil
            return true
        end
        if now - arrival > 15000 then return fail("A viagem para Konoha nao aconteceu.") end
        return "retry"
    end

    -- label para onde a rota pula quando ja esta na praca de Konoha (conferencia que ela mesma faz)
    local function townLabel()
        for _, child in ipairs(CaveBot.actionList:getChildren()) do
            if child.action == "function" then
                local code = tostring(child.value)
                if code:match("x%s*=%s*10[23]%d%s*,%s*y%s*=%s*9[01]%d%s*,%s*z%s*=%s*7") then
                    local label = code:match("gotoLabel%s*%(%s*[\"']([^\"']+)")
                    if label then return label end
                end
            end
        end
    end

    -- volta ao cavebot de antes
    function AutoHospital.finish()
        local data = storage.hospital
        storage.hospital = nil
        if not data or not data.back or data.back == "" then return fail("Nao sei para qual cavebot voltar.") end
        CaveBot.setCurrentProfile(data.back)
        local label = townLabel()
        if not (label and CaveBot.gotoLabel(label)) then
            -- sem esse label: comeca a rota do inicio (o CaveBot avanca uma linha apos esta acao)
            local children = CaveBot.actionList:getChildren()
            if children[#children] then CaveBot.actionList:focusChild(children[#children]) end
        end
        warn("[Hospital] de volta a " .. data.back .. ".")
        return true
    end
end)()

-- ======================== zz_AlertaCavebot.lua ========================
;(function()
    -- Alerta quando o CaveBot passa 10 s andando sem chegar a nenhum waypoint (goto).
    -- Nao conta o tempo em que o TargetBot esta lutando/lootando nem acoes que nao sao goto
    -- (esperas, falas com NPC). So avisa: nao muda a rota nem desliga nada.

    local LIMIT = 10000   -- ms sem chegar a um waypoint

    local stuck, lastTick = 0, 0

    -- zera a contagem sempre que um goto e concluido
    local go = CaveBot.Actions and CaveBot.Actions["goto"]
    if not go then
        warn("[Alerta CaveBot] acao goto nao encontrada; alerta indisponivel.")
        return
    end
    local original = go.callback
    go.callback = function(value, retries, prev)
        local result = original(value, retries, prev)
        if result == true then stuck = 0 end
        return result
    end

    local function fighting()
        return TargetBot and TargetBot.isActive() and not TargetBot.isCaveBotActionAllowed()
    end

    setDefaultTab("Cave")
    macro(500, "Alerta Cavebot travado", function()
        local elapsed = now - lastTick
        lastTick = now
        -- macro ou CaveBot recem-ligado: comeca do zero
        if elapsed > 2000 or not CaveBot.isOn() then
            stuck = 0
            return
        end
        if fighting() then return end
        local current = CaveBot.actionList and CaveBot.actionList:getFocusedChild()
        if not current or current.action ~= "goto" then return end
        stuck = stuck + elapsed
        if stuck >= LIMIT then
            stuck = 0   -- repete a cada 10 s enquanto continuar travado
            warn("[Alerta CaveBot] 10 s sem chegar a um waypoint: " .. tostring(current.value))
            pcall(playSound, "/sounds/alarm.ogg")
        end
    end)
end)()
