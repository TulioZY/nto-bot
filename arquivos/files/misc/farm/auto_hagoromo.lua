-- Aceitar task no NPC Hagoromo e esperar ela terminar.
-- Uso na rota (acoes function):
--   return HagoromoTask.accept("Washi", retries)   -- no Hagoromo
--   return HagoromoTask.wait("Washi", retries)     -- no local da caca: parado ate completar
-- Contador proprio: parte do progresso informado pelo Hagoromo e soma as mortes do mob vistas na tela.
-- So aceita a task com o nome pedido, no maximo uma vez por visita, e reabre a janela para confirmar.
-- Nunca cancela task nem compra nada. Falha: avisa, toca alarme e desliga o CaveBot.
-- Cada passo fica em storage/hagoromo_log.txt.

HagoromoTask = {}

local RANGE = 5            -- distancia maxima do NPC
local MISSING_MS = 3000    -- espera o NPC aparecer
local OPEN_MS = 4000       -- espera a janela abrir
local READY_MS = 1000      -- janela carregada antes de aceitar
local RESULT_MS = 2500     -- servidor processar antes de reabrir
local REOPEN_MS = 1500
local TRIES = 3
local STALE_MS = 3000      -- sem chamadas: CaveBot pausado
local state = nil
local lastView = nil   -- ultima leitura da janela do Hagoromo

function HagoromoTask.lastView()
    return lastView
end

local function log(text) end

local function go(phase)
    state.phase, state.since = phase, now
end

local function same(a, b)
    return tostring(a or ""):lower():gsub("^%s+", ""):gsub("%s+$", "") == tostring(b or ""):lower()
end

local function getModule()
    local ok, m = pcall(function() return modules.game_eventaura end)
    if ok and m and type(m.sendAction) == "function" then return m end
    return nil
end

local function findHagoromo()
    local origin, others = player:getPosition(), {}
    for _, creature in ipairs(getSpectators()) do
        local position = creature:getPosition()
        if creature:isNpc() and position and position.z == origin.z then
            if creature:getName():lower():find("hagoromo", 1, true)
                and math.max(math.abs(position.x - origin.x), math.abs(position.y - origin.y)) <= RANGE then
                return creature
            end
            others[#others + 1] = creature:getName() .. " (" .. position.x .. "," .. position.y .. ")"
        end
    end
    return nil, others
end

local function oldWindow()
    local root = g_ui.getRootWidget()
    return root and root:recursiveGetChildById("eventAuraWindow") or nil
end

-- o que marca a resposta atual, para so aceitar dados novos
local function snapshot(m)
    local rml = m.EventAuraRml
    return { data = rml and rml.data or nil, window = oldWindow() }
end

-- tela nova (RmlUi): dados do servidor
local function readNew(m, before)
    local rml = m.EventAuraRml
    local data = rml and rml.active and rml.data
    if type(data) ~= "table" or data == before.data then return nil end
    local view = { kind = "nova", passe = data.hasPasse == true, active = data.hasActiveTask == true, activeName = data.activeTaskName,
        killed = data.taskKilled, total = data.taskTotal,
        used = tonumber(data.tasksUsedToday) or 0, max = tonumber(data.maxTasksPerDay) or 3, monsters = {} }
    for _, mob in ipairs(data.monsters or {}) do
        view.monsters[#view.monsters + 1] = { name = mob.name, count = mob.count, points = mob.points,
            accept = function() m.sendAction("accept_task", mob.index) end }
    end
    return view
end

-- tela antiga: le os componentes e usa o proprio botao
local function readOld(before)
    local window = oldWindow()
    if not window or window == before.window then return nil end
    local scroll = window:recursiveGetChildById("tarefasScroll")
    if not scroll then return nil end
    local view = { kind = "antiga", active = false, used = 0, max = 3, monsters = {} }
    local status = window:recursiveGetChildById("taskStatusLabel")
    local text = status and status:getText() or ""
    local activeName, killed, total = text:match("Task ativa:%s*(.-)%s*%((%d+)/(%d+)")
    if activeName then view.active, view.activeName, view.killed, view.total = true, activeName, killed, total end
    for _, card in ipairs(scroll:getChildren()) do
        local name = card:recursiveGetChildById("nameLabel")
        local button = card:recursiveGetChildById("acceptButton")
        if name and button then
            if button:getText() == "Task ativa" then view.active = true end
            if button:getText() == "Limite atingido" then view.used = view.max end
            view.monsters[#view.monsters + 1] = { name = name:getText(), accept = function()
                button.onClick(button)
                local ok = window:recursiveGetChildById("confirmOk")
                if ok and ok.onClick then ok.onClick(ok) end
            end }
        end
    end
    if #view.monsters == 0 then return nil end
    return view
end

local function close(m)
    if m.EventAuraRml and m.EventAuraRml.active and type(m.eaClose) == "function" then
        m.eaClose()          -- fecha e diz bye
        return
    end
    NPC.say("bye")
    if type(m.close) == "function" then m.close() end
end

local function fail(reason)
    log("FALHA: " .. reason)
    warn("[Hagoromo] " .. reason .. " CaveBot desligado.")
    pcall(playSound, "/sounds/alarm.ogg")
    local m = getModule()
    if m and state and state.greeted then pcall(close, m) end
    state = nil
    if HagoromoAuto then HagoromoAuto.runState = "failed" end   -- lido pela Fila diaria
    CaveBot.setOff()
    return "retry"
end

local function describe(view)
    local names = {}
    for _, mob in ipairs(view.monsters) do
        names[#names + 1] = tostring(mob.name) .. (mob.count and (" x" .. tostring(mob.count)) or "")
    end
    return "tela " .. view.kind .. " | ativa=" .. tostring(view.active) .. " " .. tostring(view.activeName or "")
        .. " " .. tostring(view.killed or "") .. "/" .. tostring(view.total or "")
        .. " | hoje " .. view.used .. "/" .. view.max .. " | monstros: " .. table.concat(names, ", ")
end

-- progresso informado pelo Hagoromo: o contador proprio recomeca a partir dele
local function remember(mob, view)
    local total = tonumber(view.total)
    if not total then
        for _, item in ipairs(view.monsters) do
            if same(item.name, mob) then total = tonumber(item.count) end
        end
    end
    if not total then
        log("total da task desconhecido; contador nao iniciado")
        storage.hagoromo = nil
        return
    end
    storage.hagoromo = { mob = mob:lower(), total = total, base = tonumber(view.killed) or 0, kills = 0 }
    log("contador: " .. storage.hagoromo.base .. "/" .. total)
end

-- Contagem: vale a mensagem do servidor ("Voce ja matou [n - Mob] de um total de [t]"). Como reserva,
-- conta a morte de um mob que eu mirei, caso a mensagem nao venha em alguns segundos.
-- A contagem propria nunca termina a task: para em total-1 ate o servidor dizer "Voce terminou a task" (ou informar
-- o total). Se passarem EXTRA_KILLS mortes sem nenhum aviso, vai conferir no NPC.
local counted = {}    -- [id do monstro] = quando a morte foi contada
local mine = {}       -- [id do monstro] = ultima vez que esteve como meu alvo
local pending = {}    -- mortes de alvos meus esperando a mensagem do servidor
local lastMessage = 0
local WAIT_MESSAGE = 3000
local EXTRA_KILLS = 5
local SAME_FINISH = 60000     -- a mesma mensagem de termino repetida nao conta de novo
local lastFinish = -SAME_FINISH

local function report(task)
    local done = task.base + task.kills
    if done % 5 == 0 or done >= task.total then
        log("contador: " .. done .. "/" .. task.total)
    end
end

local function death(creature)
    local task = storage.hagoromo
    if not task or not creature or not creature:isMonster() then return end
    if creature:getName():lower() ~= task.mob then return end
    local id = creature:getId()
    if not mine[id] or now - mine[id] > 60000 then return end   -- nunca mirei: nao conta
    if counted[id] and now - counted[id] < 60000 then return end
    counted[id] = now
    if now - lastMessage < 1500 then return end   -- o servidor acabou de informar
    pending[#pending + 1] = now
end

-- o resto da mensagem muda (nome do evento, pontos): vale so o comeco
local function finished(text)
    if not tostring(text):lower():find("^%s*voc.-terminou a task") then return false end
    if now - lastFinish < SAME_FINISH then return true end
    lastFinish, lastMessage, pending = now, now, {}
    local task = storage.hagoromo
    if task and task.total then
        task.base, task.kills, task.extra = task.total, 0, nil
        log("task terminada (mensagem do servidor)")
    end
    return true
end

onTextMessage(function(mode, text)
    if finished(text) then return end
    local count, name, total = tostring(text):match("matou %[(%d+) %- (.-)%] de um total de %[(%d+)%]")
    if not count then return end
    lastMessage, pending = now, {}
    storage.hagoromo = { mob = name:lower(), total = tonumber(total), base = tonumber(count), kills = 0 }
    report(storage.hagoromo)
end)

macro(100, function()
    local target = g_game.getAttackingCreature()
    if target and target:isMonster() then mine[target:getId()] = now end
    local task = storage.hagoromo
    if pending[1] and now - pending[1] >= WAIT_MESSAGE then
        table.remove(pending, 1)
        if task and task.base + task.kills < task.total - 1 then
            task.kills = task.kills + 1
            report(task)
        elseif task and task.base + task.kills == task.total - 1 then
            task.extra = (task.extra or 0) + 1
            if task.extra >= EXTRA_KILLS then
                task.kills = task.total - task.base
                log("sem aviso de termino apos " .. EXTRA_KILLS .. " mortes: conferindo no NPC")
            end
        end
    end
end)

onCreatureHealthPercentChange(function(creature, percent)
    if percent <= 0 then death(creature) end
end)

onCreatureDisappear(function(creature)
    local hp = creature:getHealthPercent()
    if hp and hp <= 0 then death(creature) end
end)

-- fica na acao ate a contagem completar
function HagoromoTask.wait(mob, retries)
    CaveBot.delay(1000)
    local task = storage.hagoromo
    if not task or task.mob ~= mob:lower() then
        warn("[Hagoromo] sem contagem para " .. mob .. "; seguindo a rota para conferir no NPC.")
        return true
    end
    if task.base + task.kills >= task.total then
        log("task completa pela contagem: " .. (task.base + task.kills) .. "/" .. task.total)
        info("[Hagoromo] task " .. mob .. " completa.")
        return true
    end
    if retries == 0 then log("esperando: " .. (task.base + task.kills) .. "/" .. task.total) end
    return "retry"
end

-- onLimit (opcional): chamado no lugar da falha quando o limite do dia ja foi atingido
function HagoromoTask.accept(mob, retries, onLimit)
    if not state or retries == 0 or now - state.last > STALE_MS then
        state = { tries = 0, sent = false, last = now, greeted = false }
        go("find")
        log("inicio: task " .. mob)
    end
    state.last = now
    CaveBot.delay(300)

    local m = getModule()
    if not m then return fail("O modulo do Hagoromo nao esta acessivel pelo bot.") end

    if state.phase == "find" then
        local npc, others = findHagoromo()
        if not npc then
            state.missingSince = state.missingSince or now
            if now - state.missingSince < MISSING_MS then return "retry" end
            log("NPCs vistos: " .. (others and table.concat(others, "; ") or "-"))
            return fail("Hagoromo nao esta por perto.")
        end
        state.tries = state.tries + 1
        state.before = snapshot(m)
        state.greeted = true
        NPC.say("hi " .. npc:getName())
        go("open")

    elseif state.phase == "open" then
        local view = readNew(m, state.before) or readOld(state.before)
        if view then
            log(describe(view))
            lastView = view
            state.view, state.tries = view, 0
            go("decide")
        elseif now - state.since > OPEN_MS then
            if state.tries >= TRIES then return fail("A janela do Hagoromo nao abriu.") end
            NPC.say("bye")
            go("reopen")
        end

    elseif state.phase == "decide" then
        if now - state.since < READY_MS then return "retry" end
        local view = state.view
        if view.active then
            if same(view.activeName, mob) then
                log(state.sent and "task aceita e confirmada" or "task ja estava ativa")
                info("[Hagoromo] task " .. mob .. (state.sent and " aceita." or " ja ativa."))
                remember(mob, view)
                close(m)
                state = nil
                return true
            end
            return fail("Ja existe outra task ativa: " .. tostring(view.activeName or "nome desconhecido") .. ".")
        end
        if state.sent then return fail("Pedi a task " .. mob .. " mas ela nao aparece como ativa.") end
        if view.used >= view.max and onLimit then
            log("limite do dia atingido: " .. view.used .. "/" .. view.max)
            close(m)
            state = nil
            return onLimit(view)
        end
        if view.used >= view.max then return fail("Limite diario de tasks atingido (" .. view.used .. "/" .. view.max .. ").") end
        local target = nil
        for _, item in ipairs(view.monsters) do
            if same(item.name, mob) then target = item end
        end
        if not target then return fail("Task " .. mob .. " nao esta na lista do Hagoromo.") end
        state.sent = true            -- marcado antes: no maximo um pedido por visita
        log("aceitando " .. mob)
        target.accept()
        go("result")

    elseif state.phase == "result" then
        if now - state.since >= RESULT_MS then
            close(m)
            go("reopen")
        end

    elseif state.phase == "reopen" then
        if now - state.since >= REOPEN_MS then go("find") end
    end

    return "retry"
end
