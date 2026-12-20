-- Arquivo mesclado em 2026-12-05 (organizacao): Sense.lua, SensePainel.lua. Cada parte roda isolada; os arquivos originais estao em history\20261205-organizar-kakashi.

-- ======================== Sense.lua ========================
(function()
    setDefaultTab("User")

    local sensexyz = UI.Label()
    sensexyz:setColor(corText)
    sensexyz:setText("~~ Senses ~~")


    local senseMaintain = {
        senseRegex = "([a-z A-Z]*) is ([a-z -A-Z]*)to the ([a-z -A-Z]*)."
    };

    storage.senseNames = storage.senseNames or {}

    local function findSenseWidget(id)
        if not g_ui or type(g_ui.getRootWidget) ~= "function" then return nil end
        local ok, widget = pcall(function()
            local root = g_ui.getRootWidget()
            return root and root:recursiveGetChildById(id) or nil
        end)
        return ok and widget or nil
    end

    -- Mantem o nome global que o script anterior disponibilizava.
    gameMapPanel = findSenseWidget("gameMapPanel")

    -- Direction configurations
    local senseDirections = {
        north = {x = 0, y = -6},
        south = {x = 0, y = 6},
        west = {x = -6, y = 0},
        east = {x = 6, y = 0},
        ["north-west"] = {x = -6, y = -6},
        ["north-east"] = {x = 6, y = -6},
        ["south-west"] = {x = -6, y = 6},
        ["south-east"] = {x = 6, y = 6}
    }

    -- As teclas manuais sao capturadas por eventos, sem depender de polling do teclado.

    local function isSenseNearby(creature)
        local creaturePos = creature:getPosition();
        local playerPos = player:getPosition();
        return creaturePos and creaturePos.z == playerPos.z and getDistanceBetween(playerPos, creaturePos) <= 5;
    end

    senseMaintain.searchWithinVariables = function()
        for key, func in pairs(g_game) do
            key = key:lower();
            if (key:match("getatt") and type(func) == 'function') then
                local result = func();
                if (result) then
                    if (result:isPlayer() or result:isMonster()) then
                        return result;
                    end
                end
            end
        end
    end

    -- Battle panel and target handling
    battlePanel = findSenseWidget("battlePanel")
    local ATTACKING_COLORS = {'#FF8888', '#FF0000'}

    senseMaintain.getAttackingCreature = function()
        battlePanel = battlePanel or findSenseWidget("battlePanel")
        local playerPos = pos()
        if battlePanel then
            for _, child in ipairs(battlePanel:getChildren()) do
                local creature = child.creature
                if creature then
                    local creaturePos = creature:getPosition()
                    if creaturePos and creaturePos.z == playerPos.z and table.find(ATTACKING_COLORS, child.color) then
                        return creature
                    end
                end
            end
        end
        -- Se o novo cliente nao expuser battlePanel, use o alvo nativo.
        if g_game and type(g_game.getAttackingCreature) == "function" then
            local target = g_game.getAttackingCreature()
            if target then return target end
        end
        return senseMaintain.searchWithinVariables()
    end

    if (not getPlayerByName(player:getName())) then
        getPlayerByName = function(name)
            if (type(name) ~= 'string') then return; end
            name = name:trim():lower();
            for _, tile in ipairs(g_map.getTiles(posz())) do
                for _, creature in ipairs(tile:getCreatures()) do
                    if (creature:isPlayer()) then
                        if (creature:getName():lower() == name) then
                            return creature;
                        end
                    end
                end
            end
        end
    end

    -- Maintains the target name from the currently attacked player.
    xsense = macro(100, function()
        local target = senseMaintain.getAttackingCreature()
        if target and target:isPlayer() then
            storage.senseNames.targetName = target:getName()
        end
    end)

    -- Cooldown base de 1 s para qualquer comando de sense (tecla T/V, painel, Auto Sense Target).
    -- Sense nao compete com combo/fuga: nao usa stopCombo.
    SENSE_CD_MS = 1000
    SenseGate = SenseGate or { last = -SENSE_CD_MS }
    function SenseGate.say(name)
        if now - SenseGate.last < SENSE_CD_MS then return false end
        SenseGate.last = now
        say('sense "' .. name)
        return true
    end

    -- Manual Sense: key events are more reliable in the updated client than
    -- g_keyboard.isKeyPressed polling (which no longer reports T/V here).
    local function handleManualSenseKey(keys)
        if type(keys) ~= 'string' then return end
        local key = keys:upper():gsub('%s+', '')
        if key ~= 'T' and key ~= 'V' then return end
        -- Manual T/V is independent of the automatic Sense macro switch.

        local console = modules and modules.game_console
        if console and type(console.isChatEnabled) == 'function' then
            local ok, chatEnabled = pcall(function() return console:isChatEnabled() end)
            if ok and chatEnabled then return end
        end

        local names = storage.senseNames or {}
        if key == 'T' then
            local current = senseMaintain.getAttackingCreature()
            if current and current:isPlayer() then
                names.targetName = current:getName()
                storage.senseNames = names
            end
        end
        local name = key == 'T' and names.targetName or names.lastName
        if type(name) ~= 'string' or not name:find('%S') then return end
        local creature = getPlayerByName(name)
        if creature and isSenseNearby(creature) then return end

        -- segurando a tecla, o onKeyPress repete: usa o sense de novo a cada 1 s (onKeyDown e onKeyPress juntos nao duplicam)
        SenseGate.say(name)
    end

    onKeyDown(handleManualSenseKey)
    onKeyPress(handleManualSenseKey)

    -- O desenho do efeito (do jogo ou seta) fica no zz_SenseEfeito.lua
    local senseEffectMacro

    -- Text message handling
    onTextMessage(function(mode, text)
        if (mode ~= 20) then return; end
        local matches = regexMatch(text, senseMaintain.senseRegex)
        local data = matches and matches[1]
        if not data or #data < 4 or type(data[4]) ~= "string" then return end

        local direction = data[4]:trim():lower()
        if not senseDirections[direction] then return end
        storage.senseLastDirection = direction
        local senseName = data[2]
        if not senseName then return end
        if not table.find(storage.senseNames, senseName, true) then
            storage.senseNames.lastName = senseName:trim()
        end
        senseMaintain.lastName = senseName;
        if SenseFx then SenseFx.reply(senseName, direction) end
    end)

    -- ligado e desligado somente por este botao
    senseEffectMacro = macro(100, "Efeito Sense", function()
        if SenseFx then SenseFx.tick() end
    end)

    local trackedPlayer = nil
    local lastSenseTime = 0

    local function senseAutoDiag(message) end

    -- jogador visivel (mesmo andar) pelo nome: so os espectadores, sem varrer o mapa inteiro
    local function senseAutoFind(name)
        local lower = name:lower()
        local ok, list = pcall(function() return g_map.getSpectators(pos(), false) end)
        if not ok or type(list) ~= "table" then return nil end
        for _, creature in ipairs(list) do
            if creature:isPlayer() and not creature:isLocalPlayer() and creature:getName():lower() == lower then return creature end
        end
        return nil
    end

    -- Auto Sense Target: lembra o ultimo player atacado (ou o alvo do Sense/painel) e, quando ele some da tela, usa sense nele
    -- a cada 3 s (o cooldown base de 1 s do SenseGate continua valendo).
    macro(100, "Auto Sense Target", function()
        local current = senseMaintain.getAttackingCreature()
        if current and current:isPlayer() and not current:isLocalPlayer() then
            if trackedPlayer ~= current:getName() then senseAutoDiag("alvo: " .. current:getName() .. " (atacando)") end
            trackedPlayer = current:getName()
            storage.senseNames = storage.senseNames or {}
            storage.senseNames.targetName = trackedPlayer
        elseif not trackedPlayer then
            local names = storage.senseNames
            if type(names) == "table" and type(names.targetName) == "string" and names.targetName:find("%S") then
                trackedPlayer = names.targetName
                senseAutoDiag("alvo: " .. trackedPlayer .. " (do Sense/painel)")
            end
        end
        if not trackedPlayer then return senseAutoDiag("sem alvo") end

        local target = senseAutoFind(trackedPlayer)
        if target then
            local where, here = target:getPosition(), pos()
            if where and here.z == where.z and getDistanceBetween(here, where) <= 8 then
                return senseAutoDiag("alvo visivel: " .. trackedPlayer)
            end
        end
        if now - lastSenseTime < 3000 then return end
        if SenseGate.say(trackedPlayer) then
            lastSenseTime = now
            senseAutoDiag("sense: " .. trackedPlayer)
        else
            senseAutoDiag("sense em cooldown")
        end
    end)

    -- UI Controls
    -- RESET SENSE: aba Main, no FIM da lista e sem fundo (criado depois que os outros arquivos carregaram)
    local senseMainTab = setDefaultTab("Main")
    setDefaultTab("User")   -- o resto deste arquivo continua na aba User
    local function senseReset()
        -- Limpa os nomes armazenados
        storage.senseNames = {}
        senseMaintain.lastName = nil
        senseMaintain.lastKnownPosition = nil
        if SenseFx then SenseFx.reset() end

        -- Limpa o alvo do Auto Sense Target
        trackedPlayer = nil
    end
    -- criado pelo zz_Z_ResetSense.lua (o ultimo arquivo a carregar, depois do botao do Combo Lab); se ele nao chamar, nasce em 5 s
    local senseResetCreated = false
    local senseResetWidget, senseResetRow
    SenseResetUI = { create = function()
        if senseResetCreated then return end
        senseResetCreated = true
        local ok, err = pcall(function()
            -- a aba onde o botao nasce e a "padrao" do momento: poe a Main como padrao logo antes de criar (o parent sozinho nao bastava)
            setDefaultTab("Main")
            local row = setupUI([[
Panel
  height: 17
  Button
    id: designSenseReset
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: RESET SENSE
    image-source:
    font: verdana-11px-rounded
    color: #FFFFFF
]])
            setDefaultTab("Macros")
            senseResetRow = row
            senseResetWidget = row.designSenseReset
            senseResetWidget.onClick = senseReset
        end)
        if not ok then warn("[Sense] botao RESET SENSE: " .. tostring(err)) end
    end }
    schedule(5000, SenseResetUI.create)   -- reserva: o zz_Z_ResetSense.lua cria o botao antes disso

    -- cor do botao: cor do bot enquanto houver sense para resetar (alvo, ultimo sense ou nome acompanhado); sem sense, branco
    local function senseResetHasSense()
        local names = storage.senseNames
        if type(names) == "table" and ((names.targetName and names.targetName ~= "") or (names.lastName and names.lastName ~= "")) then
            return true
        end
        return senseMaintain.lastName ~= nil or trackedPlayer ~= nil
    end
    local senseResetPainted
    macro(300, function()
        if not senseResetWidget then return end
        -- outros arquivos criam botoes na Main depois deste (ex.: COMBO LAB, no 1o ciclo): volta para o fim da aba
        pcall(function()
            local parent = senseResetRow:getParent()
            local kids = parent and parent:getChildren()
            if kids and kids[#kids] ~= senseResetRow then parent:moveChildToIndex(senseResetRow, #kids) end
        end)
        local color = senseResetHasSense() and ((storage.botDesign and storage.botDesign.color) or corText or "#F072DC") or "#FFFFFF"
        if color ~= senseResetPainted then
            senseResetPainted = color
            pcall(function() senseResetWidget:setColor(color) end)
        end
    end)

    addIcon("xsense", {item = 3343, text = "Sense"}, xsense)
end)()   -- sem separador aqui: PAINEL DE SENSE fica colado no Auto Sense Target

-- ======================== SensePainel.lua ========================
;(function()
    -- Painel de Sense: lista os jogadores vistos; clicar no nome da o sense nele.
    -- Complementa o Sense.lua (T = alvo, V = ultimo sense, efeito/seta). Nao repete essas funcoes:
    -- o nome escolhido vai para storage.senseNames.targetName, entao a tecla T o repete.
    -- "*" marca favorito: fica no topo, continua na lista depois de relogar e nao sai com X/Limpar.
    -- Chat: "xNome" escolhe e da sense; "x0" limpa o alvo (so com o painel ligado).
    setDefaultTab("User")

    local accent = corText or "#F072DC"

    storage.sensePanel = storage.sensePanel or { visible = false }
    local config = storage.sensePanel

    config.favorites = config.favorites or {}
    local favorites = config.favorites
    local ORDERS = { "A-Z", "Z-A", "Vistos agora", "Chegada" }

    local names, rows, ignored = {}, {}, {}
    local arrival, lastSeen, arrivals, shown = {}, {}, 0, ""

    local function trim(text)
        return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    end

    local function target()
        return storage.senseNames and storage.senseNames.targetName
    end

    local function setTarget(name)
        storage.senseNames = storage.senseNames or {}
        storage.senseNames.targetName = name
    end

    local function sense(name)
        SenseGate.say(name)
    end

    local window = setupUI([[
UIWindow
  size: 210 270
  padding: 8
  background-color: #00000099
  draggable: true
  focusable: false
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    font: verdana-11px-rounded
    text: ~~ SENSE ~~
    color: ]] .. accent .. [[

  Label
    id: target
    anchors.top: prev.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 5
    font: verdana-11px-rounded
    color: #FFFFFF

  Label
    id: last
    anchors.top: prev.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 2
    font: verdana-11px-rounded
    color: #9A9A9A

  ComboBox
    id: order
    anchors.top: last.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 5
    height: 18
    font: verdana-11px-rounded

  UIWidget
    id: grip
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 2
    size: 60 3
    background-color: #FFFFFF88
    phantom: true

  ResizeBorder
    id: bottomResizeBorder
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    height: 8
    minimum: 180
    maximum: 700

  Button
    id: clear
    text: Limpar lista
    anchors.bottom: bottomResizeBorder.top
    margin-bottom: 4
    anchors.horizontalCenter: parent.horizontalCenter
    width: 100
    height: 18
    font: verdana-11px-rounded

  VerticalScrollBar
    id: scroll
    anchors.top: order.bottom
    anchors.bottom: clear.top
    anchors.right: parent.right
    margin-top: 6
    margin-bottom: 6
    step: 14
    pixels-scroll: true

  ScrollablePanel
    id: list
    anchors.top: scroll.top
    anchors.bottom: scroll.bottom
    anchors.left: parent.left
    anchors.right: scroll.left
    margin-right: 3
    vertical-scrollbar: scroll
    layout:
      type: verticalBox
      spacing: 2

  Button
    id: closeX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: -6
    margin-right: -6
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded
]], g_ui.getRootWidget())

    if BotPanelSkin then BotPanelSkin.register(window, 60) end
    window:breakAnchors()
    config.pos = config.pos or { x = 60, y = 340 }
    window:setPosition(config.pos)
    window:setHeight(math.max(config.height or 270, 180))   -- arraste a barra de baixo para mudar

    local function remember()   -- posicao e tamanho
        config.pos = { x = window:getX(), y = window:getY() }
        config.height = window:getHeight()
    end

    local ROW = [[
Panel
  height: 20

  Button
    id: fav
    text: *
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    width: 20
    font: verdana-11px-rounded

  Button
    id: remove
    text: X
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.right: parent.right
    width: 20
    color: #FF5555
    font: verdana-11px-rounded

  Button
    id: name
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: fav.right
    anchors.right: remove.left
    margin-left: 3
    margin-right: 3
    font: verdana-11px-rounded
]]

    local function currentOrder()
        return ORDERS[config.order] and config.order or 1
    end

    -- favoritos sempre primeiro; dentro de cada grupo vale a ordem escolhida
    local function sort()
        local order = ORDERS[currentOrder()]
        local sorted = {}
        for _, name in ipairs(names) do sorted[#sorted + 1] = name end
        table.sort(sorted, function(a, b)
            if (favorites[a] == true) ~= (favorites[b] == true) then return favorites[a] == true end
            if order == "Vistos agora" and lastSeen[a] ~= lastSeen[b] then return (lastSeen[a] or 0) > (lastSeen[b] or 0) end
            if order == "Chegada" then return arrival[a] < arrival[b] end
            if order == "Z-A" then return a:lower() > b:lower() end
            return a:lower() < b:lower()
        end)
        local key = table.concat(sorted, "\n")
        if key == shown then return end   -- so move as linhas quando a ordem muda
        shown = key
        for i, name in ipairs(sorted) do window.list:moveChildToIndex(rows[name], i) end
    end

    local function update()
        sort()
        local chosen = target()
        window.target:setText("Alvo: " .. (chosen or "nenhum"))
        local lastName = storage.senseNames and storage.senseNames.lastName
        window.last:setText(lastName and ("Ultimo: " .. lastName .. " (" .. (storage.senseLastDirection or "?") .. ")")
            or "Ultimo: -")
        for name, row in pairs(rows) do
            row.name:setColor(name == chosen and accent or "#FFFFFF")
            row.fav:setColor(favorites[name] and "#FFD75E" or "#666666")
            row.remove:setColor(favorites[name] and "#666666" or "#FF5555")
        end
    end

    local function remove(name)
        if rows[name] then rows[name]:destroy() end
        rows[name] = nil
        shown = ""
        for i, saved in ipairs(names) do
            if saved == name then table.remove(names, i) break end
        end
    end

    local function add(name)
        local row = setupUI(ROW, window.list)
        rows[name] = row
        names[#names + 1] = name
        arrivals = arrivals + 1
        arrival[name] = arrivals
        row.name:setText(name)
        row.name.onClick = function()
            setTarget(name)
            sense(name)
            update()
        end
        row.fav.onClick = function()
            favorites[name] = not favorites[name] or nil
            update()
        end
        row.remove.onClick = function()
            if favorites[name] then return end   -- desmarque o "*" antes
            ignored[name] = true   -- nao volta ate "Limpar lista"
            remove(name)
        end
    end

    local function isAlly(creature)
        if creature:getEmblem() == 1 then return true end
        local shield = creature:getShield()
        if shield == 3 or shield == 4 then return true end
        local ok, friend = pcall(isFriend, creature)
        return ok and friend == true
    end

    local function scan()
        for _, creature in ipairs(getSpectators()) do
            if creature:isPlayer() and not creature:isLocalPlayer() then
                local name = creature:getName()
                if isAlly(creature) and not favorites[name] then
                    if rows[name] then remove(name) end
                else
                    if not rows[name] and not ignored[name] then add(name) end
                    lastSeen[name] = now
                end
            end
        end
    end

    window.clear.onClick = function()
        for i = #names, 1, -1 do
            if not favorites[names[i]] then remove(names[i]) end
        end
        ignored = {}
        setTarget(nil)
        update()
    end

    for _, option in ipairs(ORDERS) do window.order:addOption("Ordem: " .. option) end
    window.order:setCurrentOption("Ordem: " .. ORDERS[currentOrder()])
    window.order.onOptionChange = function(widget, text)
        for i, option in ipairs(ORDERS) do
            if text == "Ordem: " .. option then config.order = i end
        end
        update()
    end

    do   -- favoritos ja aparecem ao carregar
        local saved = {}
        for name in pairs(favorites) do saved[#saved + 1] = name end
        table.sort(saved)
        for _, name in ipairs(saved) do add(name) end
    end

    local button = setupUI([[
BotSwitch
  height: 20
  margin-top: 2
  text: PAINEL DE SENSE
  text-align: center
  font: verdana-11px-rounded
  image-source:
  background-color: #00000066
  $on:
    color: ]] .. accent .. [[

  $!on:
    color: #FFFFFF
]])

    local function show(visible)
        if config.visible and not visible then remember() end
        config.visible = visible
        button:setOn(visible)
        window:setVisible(visible)
        if visible then
            scan()
            update()
            window:raise()
        end
    end

    button.onClick = function() show(not config.visible) end
    window.closeX.onClick = function() show(false) end
    show(config.visible == true)

    macro(500, function()
        if not config.visible then return end
        scan()
        update()
        remember()
    end)

    onTalk(function(name, level, mode, text)
        if not config.visible or name ~= player:getName() then return end
        local wanted = text:match("^[xX](.+)$")
        if not wanted then return end
        wanted = trim(wanted)
        if wanted == "" then return end
        if wanted == "0" then
            setTarget(nil)
        else
            setTarget(wanted)
            sense(wanted)
        end
        update()
    end)
end)()
