-- Controle remoto pelo Multi-cliente: manda outro personagem (aberto neste computador) Parar, Voltar ao DP, Continuar,
-- trocar de atividade, ligar / desligar Summons e Looting e mexer na Fila diaria.
-- Cada pedido e um arquivo na pasta storage do destino (nto_pedido_<id>.json); a resposta volta no status que o
-- Multi-cliente ja grava. So comandos desta lista: nao envia texto, codigo nem fala, nao compra, vende ou cancela task.
-- O destino so obedece com "Aceitar comandos remotos" marcado (comeca desligado). Registro: storage/nto_comandos.txt.
-- Carrega depois do zz_CfilaDiaria.lua e do zz_CmultiCliente.lua. Para tirar: apague este arquivo.
setDefaultTab("Macros")

storage.multiCliente = storage.multiCliente or {}
local cfg = storage.multiCliente          -- accept: aceitar comandos; stopped: o que o Parar interrompeu

local OWN = tostring(configDir):match("([^/]+)$")
local EXPIRE_S = 30            -- pedido mais velho que isso nao e executado
local ANSWER_MS = 15000        -- sem resposta nesse tempo: "nao respondeu"
local ACTIVITIES = { farm = "Rota de farm", zoltan = "Zoltan (uma task)", zoltanInf = "Zoltan (infinito)",
    hagoromo = "Auto Hagoromo", dungeons = "Auto Dungeons", bp = "Task do Battle Pass" }
local STEP_KINDS = { { "hagoromo", "Auto Hagoromo" }, { "dungeons", "Auto Dungeons" }, { "bp", "Battle Pass" },
    { "zoltan", "Auto Task Zoltan" }, { "farm", "Rota de farm" } }
local TOWN = { x = 1026, y = 916, z = 7 }

local function playerName()
    local me = g_game.getLocalPlayer()
    return me and me:getName() or ""
end

local function log(text) end

-- ---------------------------------------------------------------- destino: executar
local reply = nil              -- ultima resposta: { id, state, msg, t }
local task = nil               -- comando em andamento: { id, cmd, wait = "dungeon" | "dp" }

local function answer(id, state, msg)
    reply = { id = id, state = state, msg = msg, t = os.time() }
    log("resposta " .. tostring(id) .. ": " .. state .. (msg and (" - " .. msg) or ""))
    if MultiCliente and MultiCliente.update then pcall(MultiCliente.update) end
end

local function awayFromTown()
    local pos = player:getPosition()
    return not isInPz() and not (pos and pos.z == TOWN.z and math.max(math.abs(pos.x - TOWN.x), math.abs(pos.y - TOWN.y)) <= 40)
end

local function dungeonActive()
    return AutoDungeon ~= nil and AutoDungeon.isActive ~= nil and AutoDungeon.isActive() == true
end

-- o que esta rodando agora (para o Continuar)
local function running()
    if FilaDiaria and FilaDiaria.running() then return { kind = "fila", index = FilaDiaria.index() } end
    if ZoltanTask and ZoltanTask.isRunning() then return { kind = "zoltan" } end
    if dungeonActive() then return { kind = "dungeons" } end
    if BPTask and BPTask.isRunning and BPTask.isRunning() then return { kind = "bp" } end
    if HagoromoAuto and HagoromoAuto.isRunning and HagoromoAuto.isRunning() then return { kind = "hagoromo" } end
    if not CaveBot.isOff() then return { kind = "rota", profile = CaveBot.getCurrentProfile() } end
    return nil
end

-- para tudo o que estiver rodando. Longe da cidade o TargetBot fica ligado, para nao apanhar parado.
local function stopAll()
    local was = running()
    if was then cfg.stopped = was end
    if FilaDiaria and FilaDiaria.cancelHome then FilaDiaria.cancelHome() end
    if was then
        if was.kind == "fila" then FilaDiaria.stop()
        elseif was.kind == "zoltan" then ZoltanTask.stop()
        elseif was.kind == "dungeons" then AutoDungeon.stop()
        elseif was.kind == "bp" then BPTask.stop()
        elseif was.kind == "hagoromo" then HagoromoAuto.stop() end
    end
    if SaidaCave then SaidaCave.stop() end
    CaveBot.setOff()
    if awayFromTown() then TargetBot.setOn() else TargetBot.setOff() end
end

local function resume()
    local was = cfg.stopped
    if type(was) ~= "table" then return false, "nada foi parado para continuar" end
    if running() then return false, "ja esta fazendo outra coisa" end
    if was.kind == "fila" then
        if not FilaDiaria.resume(was.index) then return false, "o passo da fila nao existe mais" end
    elseif was.kind == "zoltan" then ZoltanTask.start()
    elseif was.kind == "dungeons" then AutoDungeon.resume() CaveBot.setOn()
    elseif was.kind == "bp" then BPTask.start()
    elseif was.kind == "hagoromo" then HagoromoAuto.start() CaveBot.setOn()
    else
        local profile = tostring(was.profile or "")
        if CaveBot.getCurrentProfile() ~= profile then CaveBot.setCurrentProfile(profile) end
        if profile:find("^FARM") or profile:find("^TASK") then CaveBot.gotoLabel("inicio") end
        TargetBot.setOn()
        CaveBot.setOn()
    end
    cfg.stopped = nil
    return true
end

-- volta ao DP e so entao faz o que veio depois (done)
local function goHome(id, done)
    if not FilaDiaria or not FilaDiaria.goHome then return answer(id, "recusado", "Fila diaria nao carregada") end
    local ok, why = FilaDiaria.goHome()
    if not ok then return answer(id, "recusado", why) end
    task = { id = id, wait = "dp", done = done }
    answer(id, "andando", "voltando ao DP")
end

-- para tudo e segue; dentro de uma dungeon, antes termina o boss e o resto da rota (sem entrar em outras)
local function interrupt(id, after)
    if dungeonActive() then
        AutoDungeon.skipRest = true
        task = { id = id, wait = "dungeon", after = after }
        return answer(id, "andando", "termina a dungeon antes")
    end
    stopAll()
    return after()
end

-- ja no DP: liga a atividade pedida
local function startActivity(id, kind, profile)
    local failed = nil
    if kind == "farm" then
        TargetBot.setOn()
        if CaveBot.getCurrentProfile() ~= profile then CaveBot.setCurrentProfile(profile) end
        CaveBot.gotoLabel("inicio")
        CaveBot.setOn()
    elseif kind == "zoltan" or kind == "zoltanInf" then
        storage.zoltanTask = storage.zoltanTask or {}
        storage.zoltanTask.infinite = kind == "zoltanInf"
        ZoltanTask.start(kind == "zoltan")
    elseif kind == "hagoromo" then
        HagoromoAuto.start()
        CaveBot.setOn()
    elseif kind == "dungeons" then
        AutoDungeon.state = nil
        AutoDungeon.start_button()
        if AutoDungeon.state == "failed" then failed = "as Dungeons nao iniciaram" end
    elseif kind == "bp" then
        BPTask.queued, BPTask.runState = false, nil
        BPTask.start()
        if BPTask.runState == "failed" then failed = "o Battle Pass nao iniciou" end
        if BPTask.runState == "done" then failed = "nenhuma task disponivel" end
    end
    if failed then return answer(id, "recusado", failed) end
    cfg.stopped = nil
    answer(id, "feito", "iniciado: " .. (kind == "farm" and profile or ACTIVITIES[kind]))
end

local function swap(id, arg)
    local kind, profile = arg.kind, arg.profile
    local api = { farm = CaveBot, zoltan = ZoltanTask, zoltanInf = ZoltanTask, hagoromo = HagoromoAuto,
        dungeons = AutoDungeon, bp = BPTask }
    if not ACTIVITIES[kind] or not api[kind] then return answer(id, "recusado", "atividade nao disponivel") end
    if kind == "farm" then
        if not g_resources.fileExists(configDir .. "/cavebot_configs/" .. tostring(profile) .. ".cfg") then
            return answer(id, "recusado", "rota nao encontrada")
        end
        if not (FilaDiaria and FilaDiaria.running()) and not CaveBot.isOff() and CaveBot.getCurrentProfile() == profile then
            return answer(id, "feito", "ja esta nessa rota")
        end
    end
    return interrupt(id, function() return goHome(id, function() startActivity(id, kind, profile) end) end)
end

-- Fila diaria: lista de passos (nao interrompe o que esta rodando) e iniciar / pular
local function queueCommand(id, cmd, arg)
    if not FilaDiaria or not FilaDiaria.add then return answer(id, "recusado", "Fila diaria nao carregada") end
    if cmd == "fila_iniciar" then
        if FilaDiaria.running() then return answer(id, "recusado", "a fila ja esta rodando") end
        return interrupt(id, function()
            if not FilaDiaria.start() then return answer(id, "recusado", "a fila nao tem passos") end
            answer(id, "feito", "fila iniciada")
        end)
    end
    if cmd == "fila_pular" then
        if not FilaDiaria.running() then return answer(id, "recusado", "a fila nao esta rodando") end
        FilaDiaria.skip()
        return answer(id, "feito", "pulando o passo")
    end
    local ok, why
    if cmd == "fila_add" then ok, why = FilaDiaria.add(arg.kind, arg.profile)
    elseif cmd == "fila_remover" then ok, why = FilaDiaria.remove(arg.index, arg.kind)
    else ok, why = FilaDiaria.move(arg.index, arg.delta, arg.kind) end
    answer(id, ok and "feito" or "recusado", ok and "lista atualizada" or why)
end

local function execute(id, cmd, arg)
    if hppercent() <= 0 then return answer(id, "recusado", "personagem morto") end
    -- mudancas que nao interrompem nada valem a qualquer momento
    if cmd == "summons" or cmd == "looting" then
        local switch
        if cmd == "summons" then switch = SummonsSwitch else switch = LootingSwitch end
        if not switch then return answer(id, "recusado", "nao disponivel") end
        switch.set(arg.on == true)
        return answer(id, "feito", (cmd == "summons" and "Summons " or "Looting ") .. (arg.on and "ligado" or "desligado"))
    end
    if cmd == "fila_add" or cmd == "fila_remover" or cmd == "fila_mover" then return queueCommand(id, cmd, arg) end
    if task and cmd ~= "parar" then return answer(id, "recusado", "ainda executando o pedido anterior") end
    if cmd == "parar" then
        task = nil
        return interrupt(id, function() answer(id, "feito", "parado") end)
    end
    if cmd == "dp" then return interrupt(id, function() return goHome(id, function() answer(id, "feito", "no DP") end) end) end
    if cmd == "continuar" then
        local ok, why = resume()
        return answer(id, ok and "feito" or "recusado", ok and "continuando" or why)
    end
    if cmd == "trocar" then return swap(id, arg) end
    if cmd == "fila_iniciar" or cmd == "fila_pular" then return queueCommand(id, cmd, arg) end
    answer(id, "recusado", "comando desconhecido")
end

macro(500, function()
    if not task then return end
    local current = task
    if current.wait == "dungeon" then
        if dungeonActive() then return end
        task = nil
        stopAll()
        return current.after()
    end
    local state, why = FilaDiaria.homeState()
    if state == "andando" then return end
    task = nil
    if state ~= "ok" then return answer(current.id, "recusado", why) end
    local fine, err = pcall(current.done)
    if not fine then answer(current.id, "recusado", "erro: " .. tostring(err)) end
end)

-- pedidos deste personagem (um arquivo por pedido, para um nao apagar o outro)
local function receive()
    local ok, files = pcall(g_resources.listDirectoryFiles, "/bot/" .. OWN .. "/storage", false, false)
    if not ok or type(files) ~= "table" then return end
    for _, file in ipairs(files) do
        local name = tostring(file):match("(nto_pedido_[%w_]+%.json)$")
        if name then
            local path = "/bot/" .. OWN .. "/storage/" .. name
            local good, data = pcall(function() return json.decode(g_resources.readFileContents(path)) end)
            pcall(g_resources.deleteFile, path)
            if good and type(data) == "table" and data.id and data.to == playerName() then
                log("pedido " .. tostring(data.id) .. " de " .. tostring(data.from) .. ": " .. tostring(data.cmd))
                if os.time() - (tonumber(data.at) or 0) > EXPIRE_S then
                    answer(data.id, "recusado", "pedido antigo")
                elseif not cfg.accept then
                    answer(data.id, "recusado", "comandos remotos desligados")
                else
                    local fine, err = pcall(execute, data.id, data.cmd, type(data.arg) == "table" and data.arg or {})
                    if not fine then
                        task = nil
                        answer(data.id, "recusado", "erro: " .. tostring(err))
                    end
                end
            end
        end
    end
end

macro(500, receive)

-- ---------------------------------------------------------------- remetente: janela e envio
-- Mesmo estilo dos outros paineis do bot. Telas: principal -> trocar atividade / rotas / fila / adicionar passo.
local sent = {}                -- [pasta] = { id, name, at }
local target, pending = nil, nil      -- personagem escolhido; pedido esperando o "Sim"
local view, shown = "main", nil
local data_ = {}

local accent = corText or "#F072DC"
local GREEN, YELLOW, RED, GRAY, WHITE, CYAN = "#7EE08A", "#FFCA70", "#FF6B6B", "#9A9A9A", "#FFFFFF", "#00FFFF"
local WIDTH = 264              -- largura util das linhas

local window = setupUI([[
UIWindow
  size: 300 300
  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.centerIn: parent

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    text-align: center
    font: verdana-11px-rounded
    text: ~~ CONTROLAR ~~
    color: #FFFFFF

  Button
    id: closeX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 6
    margin-right: 6
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded

  Label
    id: who
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 8
    height: 14
    text-align: center
    font: verdana-11px-rounded

  Label
    id: doing
    anchors.top: who.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 2
    margin-left: 12
    margin-right: 12
    height: 14
    text-align: center
    font: verdana-11px-rounded
    color: #9A9A9A

  HorizontalSeparator
    id: line
    anchors.top: doing.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    margin-left: 12
    margin-right: 12

  ScrollablePanel
    id: listScroll
    anchors.top: line.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: status.top
    margin-top: 8
    margin-left: 12
    margin-right: 24
    margin-bottom: 4
    vertical-scrollbar: listBar
    Panel
      id: rows
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        spacing: 6
        fit-children: true

  VerticalScrollBar
    id: listBar
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: listScroll.right
    margin-left: 4
    width: 8
    step: 14
    pixels-scroll: true

  Label
    id: status
    anchors.bottom: closeButton.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-left: 12
    margin-right: 12
    margin-bottom: 6
    height: 28
    text-wrap: true
    text-align: center
    font: verdana-11px-rounded

  Button
    id: closeButton
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 10
    size: 100 22
    text: Fechar
    font: verdana-11px-rounded

  Button
    id: backButton
    anchors.bottom: parent.bottom
    anchors.right: parent.horizontalCenter
    margin-bottom: 10
    margin-right: 4
    size: 100 22
    text: Voltar
    font: verdana-11px-rounded

  Button
    id: closeSide
    anchors.bottom: parent.bottom
    anchors.left: parent.horizontalCenter
    margin-bottom: 10
    margin-left: 4
    size: 100 22
    text: Fechar
    font: verdana-11px-rounded

  Button
    id: yesButton
    anchors.bottom: parent.bottom
    anchors.right: parent.horizontalCenter
    margin-bottom: 10
    margin-right: 4
    size: 100 22
    text: Sim
    color: #7EE08A
    font: verdana-11px-rounded

  Button
    id: noButton
    anchors.bottom: parent.bottom
    anchors.left: parent.horizontalCenter
    margin-bottom: 10
    margin-left: 4
    size: 100 22
    text: Nao
    color: #FF6B6B
    font: verdana-11px-rounded
]], g_ui.getRootWidget())
window:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, true) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end

local function tile(id, width, anchor)
    return "\n  BotSwitch\n    id: " .. id .. "\n    anchors.top: parent.top\n    anchors.bottom: parent.bottom\n    anchors.left: "
        .. anchor .. "\n    width: " .. width .. "\n    image-source:\n    background-color: #FFFFFF14\n    font: verdana-11px-rounded\n"
end
local function rowLayout(columns)
    local width = math.floor((WIDTH - 6 * (columns - 1)) / columns)
    local out = "Panel\n  height: 24\n" .. tile("t1", width, "parent.left")
    for i = 2, columns do out = out .. tile("t" .. i, width, "t" .. (i - 1) .. ".right\n    margin-left: 6") end
    return out
end
local LAYOUT = { rowLayout(1), rowLayout(2), rowLayout(3) }
local STEP = [[
UIWidget
  height: 24
  background-color: #FFFFFF14
  focusable: true
  draggable: true

  Label
    id: name
    phantom: true
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: del.left
    margin-left: 8
    text-align: left
    font: verdana-11px-rounded

  Button
    id: del
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 3
    margin-right: 3
    size: 18 18
    text: X
    color: #FF5555
    font: verdana-11px-rounded
]]

local list = window:recursiveGetChildById("rows")

local function say_(text, color)
    window.status:setText(text)
    window.status:setColor(color or WHITE)
end

-- botoes de baixo: Sim / Nao ao confirmar; senao Voltar + Fechar (ou so Fechar na tela principal)
local function footer()
    local asking, inside = pending ~= nil, view ~= "main"
    window.yesButton:setVisible(asking)
    window.noButton:setVisible(asking)
    window.closeButton:setVisible(not asking and not inside)
    window.backButton:setVisible(not asking and inside)
    window.closeSide:setVisible(not asking and inside)
end

local function ask(request)
    pending = request
    footer()
    if request then say_(request.name .. "?", YELLOW) end
end

local function send(request)
    local id = os.time() .. "_" .. math.random(1000, 9999)
    local ok = pcall(function()
        g_resources.writeFileContents("/bot/" .. target.folder .. "/storage/nto_pedido_" .. id .. ".json",
            json.encode({ id = id, to = target.name, from = playerName(), cmd = request.cmd, arg = request.arg, at = os.time() }))
    end)
    if not ok then return say_("Nao consegui enviar o pedido.", RED) end
    sent[target.folder] = { id = id, name = request.name, at = now }
    say_(request.name .. ": enviado...", YELLOW)
end

-- acao com confirmacao
local function command(name, cmd, arg)
    return function()
        if not target then return end
        if not target.alive then return say_("Sem sinal desse client.", RED) end
        if not target.accept then return say_("Ele nao marcou \"Aceitar comandos remotos\".", RED) end
        ask({ name = name, cmd = cmd, arg = arg })
    end
end

local draw   -- definido abaixo

local function go(name)
    return function()
        view = name
        ask(nil)
        say_(name == "queue" and "Arraste para mudar a ordem." or "", GRAY)
        draw()
    end
end

local TITLES = { main = nil, swap = "Trocar atividade", farms = "Escolha a cave", queue = "Fila diaria",
    add = "Adicionar passo", addFarm = "Escolha a cave" }
local HEIGHTS = { main = 236, swap = 266, farms = 400, queue = 400, add = 236, addFarm = 400 }

local function short(name) return (tostring(name):gsub("^FARM", "")) end

-- linhas da tela atual: { blocos = { {text, click, color}, ... } } ou { step = {...} }
local function lines_()
    local out = {}
    local function row(...) out[#out + 1] = { tiles = { ... } } end
    local function b(text, click, color) return { text = text, click = click, color = color or WHITE } end
    local info = data_.remote or {}
    local farms = type(info.farms) == "table" and info.farms or {}
    local queue = type(info.fila) == "table" and info.fila or { steps = {} }
    local function farmGrid(make)
        for i = 1, #farms, 2 do
            local left, right = farms[i], farms[i + 1]
            row(b(short(left), make(left)), right and b(short(right), make(right)) or b("", nil))
        end
    end
    if view == "main" then
        row(b("Parar", command("Parar", "parar"), RED), b("Voltar DP", command("Voltar ao DP", "dp"), YELLOW),
            b("Continuar", command("Continuar", "continuar"), GREEN))
        row(b("Trocar atividade  >", go("swap")))
        row(b("Fila diaria" .. (queue.running and " (rodando)" or "") .. "  >", go("queue"), queue.running and CYAN or WHITE))
        row(b("Summons " .. (info.summons and "ON" or "OFF"),
            command((info.summons and "Desligar" or "Ligar") .. " Summons", "summons", { on = not info.summons }),
            info.summons and GREEN or GRAY),
        b("Looting " .. (info.loot and "ON" or "OFF"),
            command((info.loot and "Desligar" or "Ligar") .. " Looting", "looting", { on = not info.loot }),
            info.loot and GREEN or GRAY))
    elseif view == "swap" then
        local function act(text, kind) return b(text, command("Fazer " .. ACTIVITIES[kind], "trocar", { kind = kind })) end
        row(b("Rota de farm  >", go("farms"), accent))
        row(act("Zoltan: 1 task", "zoltan"), act("Zoltan: infinito", "zoltanInf"))
        row(act("Hagoromo", "hagoromo"), act("Dungeons", "dungeons"))
        row(act("Battle Pass", "bp"))
    elseif view == "farms" then
        farmGrid(function(name) return command("Farmar " .. short(name), "trocar", { kind = "farm", profile = name }) end)
    elseif view == "queue" then
        if queue.running then
            row(b("Pular passo", command("Pular o passo atual", "fila_pular"), YELLOW), b("Parar fila", command("Parar a fila", "parar"), RED))
        else
            row(b("Iniciar fila", command("Iniciar a fila", "fila_iniciar"), GREEN))
        end
        for index, step in ipairs(queue.steps or {}) do
            local current = queue.running and index == queue.index
            local label = index .. ". " .. (step.type == "farm" and short(step.profile) or tostring(step.name))
            out[#out + 1] = { step = { label = label, index = index, kind = step.type,
                color = current and CYAN or (queue.running and index < queue.index and GRAY or WHITE),
                locked = queue.running and index <= queue.index } }
        end
        row(b("+ Adicionar passo", go("add"), accent))
    elseif view == "add" then
        local function add(entry)
            local kind, name = entry[1], entry[2]
            if kind == "farm" then return b(name .. "  >", go("addFarm"), accent) end
            return b(name, command("Adicionar " .. name, "fila_add", { kind = kind }))
        end
        for i = 1, #STEP_KINDS, 2 do
            if STEP_KINDS[i + 1] then row(add(STEP_KINDS[i]), add(STEP_KINDS[i + 1])) else row(add(STEP_KINDS[i])) end
        end
    elseif view == "addFarm" then
        farmGrid(function(name) return command("Adicionar " .. short(name), "fila_add", { kind = "farm", profile = name }) end)
    end
    return out
end

-- realce ao passar o mouse (o evento so marca; a cor muda no macro)
local hovers = {}
local function setTile(widget, item)
    widget:setText(item.text)
    widget:setColor(item.color or WHITE)
    if not item.click then
        if item.text == "" then widget:setVisible(false) end
        return
    end
    widget.onClick = item.click
    local hover = { widget = widget, on = false, shown = false }
    hovers[#hovers + 1] = hover
    widget.onHoverChange = function(_, hovered) hover.on = hovered end
end

macro(100, function()
    for _, hover in ipairs(hovers) do
        if hover.on ~= hover.shown then
            hover.shown = hover.on
            pcall(function() hover.widget:setBackgroundColor(hover.on and "#FFFFFF38" or "#FFFFFF14") end)
        end
    end
end)

-- arrastar um passo: troca de lugar na tela e, ao soltar, pede confirmacao para mover no outro personagem
local dragging = false
local function makeDraggable(row, step)
    row.step = step
    row.onDragEnter = function(self)
        if step.locked then
            say_("O passo atual e os ja feitos nao mudam de lugar.", GRAY)
            return false
        end
        dragging = true
        self:setOpacity(0.6)
        return true
    end
    row.onDragMove = function(self, mousePos)
        for _, other in ipairs(list:getChildren()) do
            if other ~= self and other.step and not other.step.locked and mousePos.y >= other:getY()
                and mousePos.y < other:getY() + other:getHeight() then
                list:moveChildToIndex(self, list:getChildIndex(other))
                break
            end
        end
        return true
    end
    row.onDragLeave = function(self)
        dragging = false
        self:setOpacity(1)
        local position, found = 0, nil
        for _, other in ipairs(list:getChildren()) do
            if other.step then
                position = position + 1
                if other == self then found = position end
            end
        end
        if found and found ~= step.index then
            command("Mover " .. step.label .. " para a posicao " .. found, "fila_mover",
                { index = step.index, kind = step.kind, delta = found - step.index })()
            if not pending then shown = nil draw() end    -- nao pode enviar: volta a ordem
        end
        return true
    end
end

-- so remonta quando o conteudo muda (para o clique nao se perder)
draw = function()
    if dragging then return end
    local current = lines_()
    local keys = { view }
    for _, line in ipairs(current) do
        if line.step then keys[#keys + 1] = line.step.label .. line.step.color .. tostring(line.step.locked)
        else for _, item in ipairs(line.tiles) do keys[#keys + 1] = item.text .. item.color end end
    end
    local key = table.concat(keys, "|")
    if key == shown then return end
    shown = key
    hovers = {}
    for _, widget in ipairs(list:getChildren()) do widget:destroy() end
    for _, line in ipairs(current) do
        if line.step then
            local step = line.step
            local row = setupUI(STEP, list)
            row.name:setText(step.label)
            row.name:setColor(step.color)
            makeDraggable(row, step)
            local hover = { widget = row, on = false, shown = false }
            hovers[#hovers + 1] = hover
            row.onHoverChange = function(_, hovered) hover.on = hovered end
            if step.locked then row.del:setVisible(false)
            else row.del.onClick = command("Remover " .. step.label, "fila_remover", { index = step.index, kind = step.kind }) end
        else
            local row = setupUI(LAYOUT[#line.tiles], list)
            for i, item in ipairs(line.tiles) do setTile(row["t" .. i], item) end
        end
    end
    footer()
    window:setHeight(HEIGHTS[view] or 300)
    window.who:setText((target and target.name or "") .. (TITLES[view] and ("  -  " .. TITLES[view]) or ""))
    window.who:setColor(accent)
end

local BACK = { swap = "main", farms = "swap", queue = "main", add = "queue", addFarm = "add" }
window.backButton.onClick = function() go(BACK[view] or "main")() end
window.yesButton.onClick = function()
    local request = pending
    ask(nil)
    if request then send(request) end
end
window.noButton.onClick = function()
    ask(nil)
    say_("")
    shown = nil          -- desfaz a ordem arrastada
    draw()
end
window.closeButton.onClick = function() ask(nil) window:hide() end
window.closeX.onClick = window.closeButton.onClick
window.closeSide.onClick = window.closeButton.onClick

local COLORS = { andando = YELLOW, feito = GREEN, recusado = RED }

-- chamado pelo Multi-cliente a cada leitura, com os dados do personagem escolhido
local function paint(data)
    data_ = data
    target.alive = data.alive == true
    target.accept = type(data.remote) == "table" and data.remote.accept == true
    window.doing:setText(not target.accept and "comandos remotos desligados nele" or tostring(data.activity or "?"))
    window.doing:setColor(target.accept and GRAY or RED)
    draw()
    local waiting = sent[target.folder]
    if not waiting or pending then return end
    local got = type(data.remote) == "table" and data.remote.reply
    if type(got) == "table" and got.id == waiting.id then
        if not waiting.answered then shown = nil end    -- redesenha com a lista que o destino devolveu
        waiting.answered = true
        say_(waiting.name .. ": " .. tostring(got.msg or got.state), COLORS[got.state])
    elseif not waiting.answered and now - waiting.at > ANSWER_MS then
        say_(waiting.name .. ": nao respondeu.", RED)
    end
end

MultiControle = {}

function MultiControle.open(data)
    target = { folder = data.folder, name = data.name }
    view, shown = "main", nil
    ask(nil)
    say_("")
    paint(data)
    window:show()
    window:raise()
    window:focus()
end

function MultiControle.isOpen() return target ~= nil and window ~= nil and window:isVisible() end

function MultiControle.refresh(data)
    if not target or not window:isVisible() then return end
    for _, entry in ipairs(data) do
        if entry.folder == target.folder then return paint(entry) end
    end
    target.alive = false
    window.doing:setText("sem sinal (client fechado)")
    window.doing:setColor(RED)
end

-- vai no status deste cliente (as listas so quando aceita comandos)
local farms, farmsAt = {}, -60000
function MultiControle.status()
    local out = { accept = cfg.accept == true, reply = reply }
    if not out.accept then return out end
    if now - farmsAt >= 60000 and FilaDiaria and FilaDiaria.farms then farms, farmsAt = FilaDiaria.farms(), now end
    out.farms = farms
    out.fila = FilaDiaria and FilaDiaria.info and FilaDiaria.info() or nil
    out.summons = SummonsSwitch ~= nil and SummonsSwitch.isOn() == true
    out.loot = LootingSwitch ~= nil and LootingSwitch.isOn() == true
    return out
end
