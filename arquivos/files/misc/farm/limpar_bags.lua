-- Limpar bags de dungeon: junta os itens que valem a pena numa bag e joga o resto fora (no chao).
-- Fica no painel EXTRAS (abre pelo botao Extras da aba Macros). So roda quando voce clica no botao (clicar de novo para). Procura nas bolsas abertas as bags 2866, abre cada uma,
-- passa os itens guardados (editaveis no botao "Itens guardados") para a bag de destino (ID que voce digita) e dropa o resto, depois dropa a bag vazia.
-- Bags/recipientes DENTRO das bags 2866 nao sao mexidos (podem ter itens bons): ficam la e aparecem no aviso final.
setDefaultTab("User")
local host = extrasWindow and extrasWindow.content and extrasWindow.content.left   -- painel EXTRAS (se nao existir, fica na aba)

local accent = corText or "#F072DC"
local SOURCE_ID = 2866
local DEFAULT_KEEP = { 3043, 11821, 6499, 9635, 107, 3027, 10657 }
local KEEP = {}          -- conjunto montado a partir da lista em uso
local STEP_MS = 350      -- espera entre uma jogada e outra
local STALL_MAX = 10     -- jogadas seguidas sem nada mudar: para

storage.limpaBag = storage.limpaBag or {}
local cfg = storage.limpaBag

-- cfg.keep so existe depois que o usuario edita; ate la vale a lista padrao (que pode mudar numa atualizacao)
local function keepList()
    return cfg.keep or DEFAULT_KEEP
end

local function rebuildKeep()
    KEEP = {}
    for _, id in ipairs(keepList()) do KEEP[tonumber(id)] = true end
end
rebuildKeep()

UI.Separator(host)
local title = UI.Label("~~ Limpar bags de dungeon ~~", host)
title:setColor(accent)
local destinoLabel = UI.Label("ID da bag de destino:", host)
local destinoEdit = UI.TextEdit(tostring(cfg.destino or ""), function(widget, text)
    cfg.destino = text
end, host)

local button = setupUI([[
BotSwitch
  height: 20
  margin-top: 2
  text: LIMPAR BAGS 2866
  text-align: center
  font: verdana-11px-rounded
  image-source:
  background-color: #00000066
  $on:
    color: ]] .. accent .. [[

  $!on:
    color: #FFFFFF
]], host)
local editButton = UI.Button("ITENS GUARDADOS", nil, host)
if ConfigsParts then   -- painel CONFIGS > Itens (a chave LIMPAR BAGS continua no Extra Macros)
    ConfigsParts.add("itens", 40, destinoLabel)
    ConfigsParts.add("itens", 41, destinoEdit)
    ConfigsParts.add("itens", 42, editButton)
end
local status = UI.Label("Parado", host)
status:setColor("#FFFFFF")

-- garante a chave LIMPAR BAGS visivel no Extra Macros (o painel CONFIGS leva so o campo da bag e os itens guardados)
local function keepSwitchVisible()
    pcall(function()
        if host and button:getParent() ~= host then button:setParent(host) end
        button:setVisible(true)
        if button:getHeight() < 20 then button:setHeight(20) end
    end)
end
schedule(1500, keepSwitchVisible)
schedule(5000, keepSwitchVisible)

local running, waitTill, openTries = false, 0, 0
local emptySince, openedAt = nil, 0   -- bag so e dada como vazia depois de ficar vazia por um tempo (evita ler a janela antes de carregar)
local openedBag = nil   -- o item da bag 2866 como aparece na bolsa (e ele que se move; o da janela aberta nao tem posicao)
local kept, dropped, stall, lastSig = 0, 0, 0, 0, nil
local nestedTries, NESTED_MAX = 0, 6   -- aberturas seguidas da bag de dentro (bag de destino cheia)

local function say_(text) status:setText(text) end

local function stop(text)
    running = false
    button:setOn(false)
    say_(text)
    if LimparBags then   -- resultado lido pela Fila diaria
        local plain = tostring(text)
        LimparBags.state = plain:find("^Pronto") and "done" or (plain == "Parado" and "stopped" or "failed")
        LimparBags.message = plain
    end
end

local function destId()
    local id = tonumber((tostring(cfg.destino or ""):gsub("%s", "")))
    if id and id > 0 and id ~= SOURCE_ID then return id end
    return nil
end

local function amount(item)
    if item:isStackable() then return math.max(item:getCount(), 1) end
    return 1
end

-- containers abertos; os "de origem" sao as janelas das bags 2866 que a macro abriu
local function openContainers()
    local list = {}
    for _, container in pairs(g_game.getContainers()) do list[#list + 1] = container end
    return list
end

local function containerId(container)
    local item = container:getContainerItem()
    return item and item:getId() or 0
end

local function findDest(did, exclude)
    for _, container in ipairs(openContainers()) do
        if containerId(container) == did then return container end
    end
    -- nao aberta ainda: procura o item dentro das bolsas abertas
    for _, container in ipairs(openContainers()) do
        if containerId(container) ~= SOURCE_ID then
            for _, item in ipairs(container:getItems()) do
                if item:getId() == did then return nil, item end
            end
        end
    end
    return nil, nil
end

local function moveKeep(item, dest)
    if item:isStackable() then
        for slot, other in ipairs(dest:getItems()) do
            if other:getId() == item:getId() and other:getCount() < 100 then
                g_game.move(item, dest:getSlotPosition(slot - 1), amount(item))
                return true
            end
        end
    end
    if dest:getItemsCount() >= dest:getCapacity() then return false end
    g_game.move(item, dest:getSlotPosition(dest:getItemsCount()), amount(item))
    return true
end

-- sqm de descarte: a 2 sqm do personagem (nao fica no sqm dele, assim a janela da bag aberta fecha). Escolhe qualquer
-- lado livre; fica com o mesmo sqm enquanto ele continuar valido.
local dropTile = nil
local RING = { {2,0}, {-2,0}, {0,2}, {0,-2}, {2,2}, {-2,-2}, {2,-2}, {-2,2},
    {2,1}, {2,-1}, {-2,1}, {-2,-1}, {1,2}, {-1,2}, {1,-2}, {-1,-2} }
local function usable(pos)
    local tile = g_map.getTile(pos)
    if not tile or not tile:isWalkable() then return false end
    local okShoot, shoot = pcall(function() return tile:canShoot() end)
    return not okShoot or shoot ~= false
end
local function dropPos()
    local me = player:getPosition()
    if dropTile and dropTile.z == me.z and math.max(math.abs(dropTile.x - me.x), math.abs(dropTile.y - me.y)) == 2
        and usable(dropTile) then
        return dropTile
    end
    for _, d in ipairs(RING) do
        local pos = { x = me.x + d[1], y = me.y + d[2], z = me.z }
        if usable(pos) then dropTile = pos return pos end
    end
    return nil
end

local function step()
    local did = destId()
    if not did then return stop("Digite o ID da bag de destino (diferente de 2866)") end

    local dest, destItem = findDest(did)
    if not dest then
        if not destItem then return stop("Bag de destino (" .. did .. ") nao encontrada nas bolsas abertas") end
        g_game.open(destItem)           -- janela nova
        waitTill = now + 600
        return
    end

    -- 1) alguma bag 2866 aberta? esvazia
    for _, container in ipairs(openContainers()) do
        if containerId(container) == SOURCE_ID and container ~= dest then
            openTries = 0
            local items = container:getItems()
            local work = nil
            for _, item in ipairs(items) do
                if not item:isContainer() then work = item break end
            end
            if work then
                emptySince = nil
                local sig = #items .. ":" .. dest:getItemsCount()
                stall = (sig == lastSig) and (stall + 1) or 0
                lastSig = sig
                if stall >= STALL_MAX then return stop("Travou (bag destino cheia ou item preso). Veja as bolsas.") end
                if KEEP[work:getId()] then
                    if not moveKeep(work, dest) then
                        -- bag de destino cheia: procura outra bag do mesmo ID dentro dela, abre (troca o conteudo da mesma janela, como o
                        -- looting do TargetBot) e segue depositando la
                        for _, inner in ipairs(dest:getItems()) do
                            if inner:isContainer() and inner:getId() == did then
                                nestedTries = nestedTries + 1
                                if nestedTries > NESTED_MAX then return stop("Nao consegui abrir a bag de dentro da bag de destino") end
                                g_game.open(inner, dest)
                                waitTill = now + 600
                                stall, lastSig = 0, nil
                                say_("Bag de destino cheia: abrindo a bag de dentro...")
                                return
                            end
                        end
                        return stop("Bag de destino cheia (sem outra bag " .. did .. " dentro dela)")
                    end
                    nestedTries = 0
                    kept = kept + amount(work)
                else
                    local where = dropPos()
                    if not where then return stop("Sem sqm livre a 2 sqm para jogar os itens") end
                    g_game.move(work, where, amount(work))
                    dropped = dropped + amount(work)
                end
                waitTill = now + STEP_MS
                say_("Mantidos " .. kept .. " | jogados fora " .. dropped)
                return
            end
            -- so sobraram recipientes dentro da bag: nao mexe (podem ter itens bons); para para voce olhar
            if #items > 0 then
                emptySince = nil
                return stop("Parei: a bag 2866 aberta tem recipiente dentro. Confira e rode de novo")
            end
            -- parece vazia: confirma por ~1,5 s (a janela pode ainda nao ter carregado o conteudo)
            if not emptySince then emptySince = now end
            if now - emptySince < 1500 or now - openedAt < 2000 then
                waitTill = now + 250
                return
            end
            -- vazia mesmo: dropa a propria bag (fecha sozinha)
            stall = stall + 1
            if stall >= STALL_MAX then return stop("Travou ao jogar a bag vazia fora") end
            if not openedBag then return stop("Nao achei a bag vazia para jogar fora; jogue-a a mao") end
            local where = dropPos()
            if not where then return stop("Sem sqm livre a 2 sqm para jogar a bag") end
            g_game.move(openedBag, where, 1)
            emptySince = nil
            waitTill = now + STEP_MS
            return
        end
    end

    -- 2) nenhuma bag aberta: abre a proxima bag 2866 que estiver dentro de uma bolsa aberta
    for _, container in ipairs(openContainers()) do
        if containerId(container) ~= SOURCE_ID and container ~= dest then
            for _, item in ipairs(container:getItems()) do
                if item:getId() == SOURCE_ID then
                    openTries = openTries + 1
                    if openTries > 4 then return stop("Nao consegui abrir uma bag 2866") end
                    g_game.open(item)         -- janela nova (nao troca a bolsa)
                    openedBag, openedAt, emptySince = item, now, nil
                    stall = 0
                    waitTill = now + 600
                    lastSig = nil
                    return
                end
            end
        end
    end

    stop("Pronto: " .. kept .. " mantidos, " .. dropped .. " jogados fora")
end

-- ---------------------------------------------------------------- painel dos itens guardados
local window = setupUI([[
UIWindow
  size: 260 360
  background-color: #000000CC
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
    text: ~~ ITENS GUARDADOS ~~
    color: ]] .. accent .. [[


  Label
    id: help
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    text-align: center
    font: verdana-11px-rounded
    text: Digite o ID ou arraste o item
    color: #A8A8A8

  BotItem
    id: drop
    anchors.top: help.bottom
    anchors.left: parent.left
    margin-top: 6
    margin-left: 10

  TextEdit
    id: input
    anchors.verticalCenter: drop.verticalCenter
    anchors.left: drop.right
    anchors.right: addButton.left
    margin-left: 6
    margin-right: 6

  Button
    id: addButton
    anchors.verticalCenter: drop.verticalCenter
    anchors.right: parent.right
    margin-right: 10
    size: 70 22
    text: Adicionar
    font: verdana-11px-rounded

  Label
    id: message
    anchors.top: drop.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    text-align: center
    font: verdana-11px-rounded

  ScrollablePanel
    id: listScroll
    anchors.top: message.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: resetButton.top
    margin-top: 6
    margin-left: 10
    margin-right: 26
    margin-bottom: 8
    vertical-scrollbar: listBar
    Panel
      id: rows
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        fit-children: true

  VerticalScrollBar
    id: listBar
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: listScroll.right
    margin-left: 2
    step: 14
    pixels-scroll: true

  Button
    id: resetButton
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-left: 10
    margin-bottom: 10
    size: 110 22
    text: Restaurar padrao
    font: verdana-11px-rounded

  Button
    id: closeButton
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-right: 10
    margin-bottom: 10
    size: 80 22
    text: Fechar
    font: verdana-11px-rounded
]], g_ui.getRootWidget())
window:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, true) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end
local rows = window:recursiveGetChildById("rows")

local ROW = [[
UIWidget
  height: 36
  margin-bottom: 2
  background-color: #FFFFFF12

  UIItem
    id: icon
    virtual: true
    size: 32 32
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    margin-left: 2

  Label
    id: name
    anchors.left: icon.right
    anchors.right: remove.left
    anchors.verticalCenter: parent.verticalCenter
    margin-left: 8
    font: verdana-11px-rounded
    text-align: left

  Button
    id: remove
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    margin-right: 4
    size: 66 20
    text: Remover
    font: verdana-11px-rounded
]]

local function note(message, color)
    window.message:setText(message)
    window.message:setColor(color or "#FFFFFF")
end

local refresh

-- mudar a lista com a limpeza andando poderia jogar fora algo que acabou de ser pedido: para antes
local function changed(list, message, color)
    cfg.keep = list
    rebuildKeep()
    if running then stop("Parado: lista alterada") end
    refresh()
    note(message, color)
end

local function copyKeep()
    local list = {}
    for _, id in ipairs(keepList()) do list[#list + 1] = tonumber(id) end
    return list
end

local function addId(id)
    if not id or id ~= math.floor(id) or id < 100 or id > 65535 then return note("ID invalido", "#FF6B6B") end
    if id == SOURCE_ID then return note("2866 e a bag que sera limpa", "#FF6B6B") end
    if KEEP[id] then return note(id .. " ja esta na lista", "#FFD75E") end
    local list = copyKeep()
    list[#list + 1] = id
    changed(list, id .. " adicionado", "#5CFF7A")
end

refresh = function()
    rows:destroyChildren()
    for position, id in ipairs(keepList()) do
        local row = setupUI(ROW, rows)
        row.icon:setItemId(tonumber(id))
        row.name:setText("ID " .. id)
        row.remove.onClick = function()
            local list = copyKeep()
            table.remove(list, position)
            changed(list, id .. " removido", "#FFD75E")
        end
    end
end

window.addButton.onClick = function()
    local typed = (window.input:getText():gsub("%s", ""))
    addId(tonumber(typed))
    window.input:setText("")
end
window.drop.onItemChange = function(widget)
    local id = widget:getItemId()
    if id and id > 0 then
        widget:setItemId(0)
        addId(id)
    end
end
window.resetButton.onClick = function()
    changed(nil, "Lista padrao restaurada", "#5CFF7A")
end
window.closeButton.onClick = function() window:hide() end

editButton.onClick = function()
    refresh()
    note(#keepList() .. " itens guardados")
    window:show()
    window:raise()
    window:focus()
end

button.onClick = function()
    if running then return stop("Parado") end
    if not destId() then return say_("Digite o ID da bag de destino (diferente de 2866)") end
    if #keepList() == 0 then return say_("Lista vazia: adicione os itens a guardar") end
    running, kept, dropped, stall, lastSig, waitTill, openTries = true, 0, 0, 0, nil, 0, 0
    button:setOn(true)
    say_("Limpando...")
end

macro(100, function()
    if not running or now < waitTill then return end
    local ok, err = pcall(step)
    if not ok then stop("Erro: " .. tostring(err)) end
end)

-- usado pela Fila diaria (regra "limpar bags" do passo Auto Dungeons): mesmo que clicar no botao LIMPAR BAGS
LimparBags = { state = nil, message = nil }

function LimparBags.isRunning()
    return running
end

function LimparBags.start()
    if running then return true end
    if not destId() then
        LimparBags.state, LimparBags.message = "failed", "Digite o ID da bag de destino (diferente de 2866)"
        say_(LimparBags.message)
        return false
    end
    running, kept, dropped, stall, lastSig, waitTill, openTries = true, 0, 0, 0, nil, 0, 0
    LimparBags.state, LimparBags.message = "running", nil
    button:setOn(true)
    say_("Limpando...")
    return true
end

function LimparBags.stop()
    if running then stop("Parado") end
end
