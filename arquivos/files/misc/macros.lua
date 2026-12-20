-- Compatibilidade com o teclado do cliente atualizado (sem corelib).
local function macroKeyPressed(key)
    if not key or key == "" then return false end
    if g_keyboard and type(g_keyboard.isKeyPressed) == "function" then
        return g_keyboard.isKeyPressed(key)
    end
    if type(isKeyPressed) == "function" then
        return isKeyPressed(key)
    end
    return false
end

local function macroCtrlPressed()
    if g_keyboard then
        if type(g_keyboard.isCtrlPressed) == "function" then
            return g_keyboard.isCtrlPressed()
        end
        if type(g_keyboard.isKeyPressed) == "function" then
            return g_keyboard.isKeyPressed("Ctrl")
        end
    end
    if type(isCtrlPressed) == "function" then
        return isCtrlPressed()
    end
    return false
end

setDefaultTab("Macros")

-------------[[Combos Bijuus]]----------------

local bijuuCombos = {
    [158] = function() -- Ichibi
        say("Bijuu Sabaku Kyu")
        say("Bijuu Sabaku Taisou")
        say("Bijuu Shudan")
    end,
    [161] = function() -- Nibi
        say("Bijuu Katon Ryuka")
        say("Bijuu Katon Endan")
        say("Bijuu Katon no Jutsu")
    end,
    [303] = function() -- Sanbi
        say("Bijuu Suigadan")
        say("Bijuu Goshokuzame")
        say("Bijuu Suisahan")
    end,
    [269] = function() -- Yonbi
        say("Bijuu Yokai Furie")
        say("Bijuu Yokai Youton")
        say("Bijuu Youton Shaku Karyu")
    end,
    [162] = function() -- Gobi
        say("Bijuu Yuugeton Koogeki")
        say("Bijuu Chinbou")
        say("Bijuu Suihei")
    end,
    [301] = function() -- Rokubi
        say("Bijuu Doku Chiri")
        say("Bijuu Suiton Homatsu")
        say("Bijuu Chiyute Saisei")
    end,
    [302] = function() -- Nanabi
        say("Bijuu Fuujin")
        say("Bijuu Doton Kouka")
    end,
    [268] = function() -- Hachibi
        say("Bijuu Chikara")
        say("Bijuu Yoroi Sokudo")
        say("Bijuu Shokushu")
    end,
    [531] = function() -- Kyuubi
        say("Bijuu Dai Panchi")
        say("Bijuu Renzoku Dama")
        say("Bijuu Chakura Tenso")
    end
}

macro(200, "Combo Bijuu", function()
    if not g_game.isAttacking() then return end

    local player = g_game.getLocalPlayer()
    local outfitType = player:getOutfit().type
    local comboFunction = bijuuCombos[outfitType]

    if comboFunction then
        comboFunction()
    end
end)

-------------- SELAR BIJUU -------------
if not (ModoBot and ModoBot.pvp) then   -- Selar Bijuu so no modo Farm

    local config = {19, "kekkai shihou fuujin"}
    local exhausted = 1

    SelarBijuuMacro = macro(1, "Selar Bijuu", function()
        if not g_game.isAttacking() then return end
        local c = g_game.getAttackingCreature()
        if c and c:getHealthPercent() <= config[1] then
            say(config[2])
            delay(exhausted)
        end
    end)
end

addSeparator()

--------------- Time Spell Nuibari --------------

storage.widgetPos = storage.widgetPos or {}

-- Configurações do Widget
local timespellNuibari = setupUI([[
UIWidget
  background-color: black
  opacity: 0.8
  padding: 0 5
  focusable: true
  phantom: false
  draggable: true
]], g_ui.getRootWidget())

timespellNuibari.onDragEnter = function(widget, mousePos)
    if not (macroCtrlPressed()) then
        return false
    end
    widget:breakAnchors()
    widget.movingReference = {x = mousePos.x - widget:getX(), y = mousePos.y - widget:getY()}
    return true
end

timespellNuibari.onDragMove = function(widget, mousePos, moved)
    local parentRect = widget:getParent():getRect()
    local x = math.min(math.max(parentRect.x, mousePos.x - widget.movingReference.x), parentRect.x + parentRect.width - widget:getWidth())
    local y = math.min(math.max(parentRect.y - widget:getParent():getMarginTop(), mousePos.y - widget.movingReference.y), parentRect.y + parentRect.height - widget:getHeight())
    widget:move(x, y)
    storage.widgetPos["timespellNuibari"] = {x = x, y = y}
    return true
end

local name = "timespellNuibari"
storage.widgetPos[name] = storage.widgetPos[name] or {}
timespellNuibari:setPosition({x = storage.widgetPos[name].x or 50, y = storage.widgetPos[name].y or 50})

-- Configurações iniciais de tempo
if type(storage.timeNuibari) ~= 'table' or (storage.timeNuibari.t - now) > 120000 then
    storage.timeNuibari = {t = 0}
end

-- Macro para atualizar o widget
macro(100, function()
    if not storage.timeNuibari.t or storage.timeNuibari.t < now then
        timespellNuibari:setText('Nuibari: OK! ')
        timespellNuibari:setColor('green')
    else
        local remainingTime = math.ceil((storage.timeNuibari.t - now) / 1000)
        timespellNuibari:setColor('red')
        timespellNuibari:setText("Nuibari: ".. remainingTime .. "s ")
    end
end)

-- Detectar mensagem de cooldown e ajustar o tempo
onTextMessage(function(mode, text)
    local match = text:match("Aguarde (%d+) segundos para usar a espada novamente")
    if match then
        local cooldownTime = tonumber(match) * 1000 -- Convertendo segundos para milissegundos
        storage.timeNuibari.t = now + cooldownTime
    end
end)

-------------[[Esconder Nomes Laranjas da tela]]---------------

local esconderz = UI.Label()
esconderz:setColor(corText)
esconderz:setText("~~ Hide Chat/Spells ~~")

TH = macro(100, "Esconder Spell Name", function() end)
onStaticText(function(thing, text)
    if TH.isOff() then return end
    if not text:find('says:') then
        g_map.cleanTexts()
    end
end)

addSeparator()

------------- OTHER MACROS --------------

local panelName = "extras"
local ui = setupUI([[
Panel
  id: extrasPanel
  height: 25
  background-color: #000000
  opacity: 1.0

  Button
    id: editMusica
    opacity: 1.0
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    height: 25
    font: cipsoftFont
    text: "EXTRA MACROS"
    color: ]] .. corText .. [[
]])

ui:setId(panelName)

if not storage[panelName] then
    storage[panelName] = {}
end

local settings = storage[panelName]

extrasWindow = UI.createWindow('ExtrasWindow', rootWidget)
extrasWindow:hide()
if BotPanelSkin then BotPanelSkin.register(extrasWindow, 69) end

extrasWindow.closeButton.onClick = function(widget)
    extrasWindow:hide()
end

-- Se os painéis left/right forem usados, verifique se eles existem:
local rightPanel = extrasWindow.content and extrasWindow.content.right
local leftPanel = extrasWindow.content and extrasWindow.content.left

ui.editMusica.onClick = function(widget)
    extrasWindow:show()
    extrasWindow:raise()
    extrasWindow:focus()
end

addSeparator()

------------------ Nuibari (painel EXTRAS) -------------

local nuibarii = UI.Label("~~ Nuibari ~~", leftPanel)
nuibarii:setColor(corText)

hotkey(".", " ", function()
    local target = g_game.getAttackingCreature()
    if g_game.isAttacking() then
        g_game.setChaseMode(1)
        usewith(3072, target)
    end
end, leftPanel)

UI.Separator(leftPanel)

------------ MACROS ESQUERDA -------


local pillz = UI.Label("~~ Pills ~~",leftPanel)
pillz:setColor(corText)

-- Definindo o ID predefinido diretamente no código
if storage.pillId == nil then storage.pillId = 11821 end  -- ID predefinido

-- Independent target filters; both controls share the pill cooldown.
local pillAttemptUntil = 0
local function usePillFor(targetType)
    if not g_game.isAttacking() or isInPz() then return end
    local target = g_game.getAttackingCreature()
    if not target then return end
    if targetType == 'monster' then
        if not target:isMonster() then return end
    elseif targetType == 'player' then
        if not target:isPlayer() then return end
    else
        return
    end
    local pillId = tonumber(storage.pillId)
    if not pillId or pillId <= 0 then return end
    if userPill and userPill >= os.time() then return end
    -- Avoid a second request when the target type changes before confirmation.
    if now < pillAttemptUntil then return end
    pillAttemptUntil = now + 500
    useWith(pillId, player)
end

local PillsMonsters = macro(500, 'Auto-Pill-Monsters', function()
    usePillFor('monster')
end, leftPanel)

local PillsPlayers = macro(500, 'Auto-Pill-Players', function()
    usePillFor('player')
end, leftPanel)

onTalk(function(name, _, _, text)
    if name == player:getName() then
        if text == 'Crock Crock' or text == 'Nhack Nhack' then
            userPill = os.time() + 30
        end
    end
end)

addIcon('PillsMonsters', {item=11821, text='Pill\nMonsters'}, PillsMonsters)
addIcon('PillsPlayers', {item=11821, text='Pill\nPlayers'}, PillsPlayers)

UI.Separator(leftPanel)

------------------- SKILL POT -----------------------

local potskill = UI.Label("~~ Death POT ~~",leftPanel)
potskill:setColor(corText)

-- Define a duração do cooldown em segundos (10 minutos = 600 segundos)
local potionCooldown = 600
local lastPotionUse = 0

deathpot = macro(100, "Skill Potion", function()
    if (hppercent() <= 35 and os.time() >= lastPotionUse + potionCooldown) then
        usewith(11808, player)
        lastPotionUse = os.time()
    end
end,leftPanel)

-- Icon
deathpot = addIcon("35", {item = 11808, text = "Skill Pot 35%"}, deathpot)

UI.Separator(leftPanel)

------------------ Change Weapon -----------

local cweapon = UI.Label("~~ Change Weapon ~~",leftPanel)
cweapon:setColor(corText)

-- IDs das armas
local gunbaiEquipped = 14467  -- Gunbai equipada
local gunbaiBag = 14466       -- Gunbai na bag
local bowEquipped = 12989     -- Bow equipado
local bowBag = 12988          -- Bow na bag
local distanceLimit = 1       -- Distância limite para troca de arma

-- Macro para trocar entre Gunbai e Bow automaticamente
cweapons = macro(100, "Gunbai P/ Bow", function()
    local target = g_game.getAttackingCreature()  -- Obtém o alvo atual
    local playerPos = pos()  -- Posição atual do jogador
    local checkID = getLeft()  -- Verifica o item equipado na mão esquerda

    if target then
        local targetPos = target:getPosition()  -- Posição do alvo
        if not targetPos then return end

        local distanceToTarget = getDistanceBetween(playerPos, targetPos)  -- Calcula a distância ao alvo

        -- Troca para Gunbai se o alvo estiver próximo
        if distanceToTarget <= distanceLimit then
            if not checkID or checkID:getId() ~= gunbaiEquipped then
                moveToSlot(gunbaiBag, SlotLeft)  -- Equipa a Gunbai da bag
            end
        else
            -- Troca para Bow se o alvo estiver distante
            if not checkID or checkID:getId() ~= bowEquipped then
                moveToSlot(bowBag, SlotLeft)  -- Equipa o Bow da bag
            end
        end
    end
end,leftPanel)

-- Icon
cweapons = addIcon("cweapon", {item = 11793, text = "Change\nWeapon"}, cweapons)

UI.Separator(leftPanel)

local potskill = UI.Label("~~ Full Target ~~", leftPanel)
potskill:setColor(corText)

local keepTarget = {}
keepTarget.keyCancel = "Escape"

HTarget = macro(100, "Hold-Target", function()
    local currentTarget = g_game.getAttackingCreature()

    -- Pressionou ESC cancela tudo
    if macroKeyPressed(keepTarget.keyCancel) then
        keepTarget.storageId = nil
        return g_game.cancelAttack()
    end

    if currentTarget then
        if currentTarget:isPlayer() then
            -- Se for player, sempre salva como prioridade
            local targetId = currentTarget:getId()
            if keepTarget.storageId ~= targetId then
                keepTarget.storageId = targetId
            end
        end
        return
    end

    -- Sem target atual, tenta reatacar o último player, se ele estiver visível
    if keepTarget.storageId then
        local findCreature = getCreatureById(keepTarget.storageId)
        if findCreature and findCreature:isPlayer() then
            -- Se não está atacando ninguém ou está atacando um monstro, troca pro player salvo
            local current = g_game.getAttackingCreature()
            if not current or not current:isPlayer() or current:getId() ~= keepTarget.storageId then
                g_game.attack(findCreature)
                return delay(250)
            end
        end
    end

    return delay(100)
end, leftPanel)

HTarget = addIcon("HTarget", {item = 14463, text = "Hold\nTarget"}, HTarget)

------------------------------------ CORRER ----------------

local zflash = UI.Label("~~ Flash ~~",leftPanel)
zflash:setColor(corText)

-- Restricoes (stopCombo, janela de jutsu recente, espera crescente) SO no modo PVP com player na tela; mobs e modo Farm usam livre.
-- Uso continuo: usa de novo assim que o efeito de haste acaba, sem atrapalhar o resto do bot:
--   * so tenta com o jutsu fora de recarga e sem outro jutsu recem lancado (nao toma o exhaust de combo, fuga ou buff)
--   * respeita stopCombo (fugas e skills importantes), Stack Shift, selo de velocidade e vida minima
--   * se o haste nao aparece depois do uso, ou cai logo em seguida, espera cada vez mais (2,5 s, 5 s, 10 s... ate 60 s),
--     MAS so quando ha outro player na tela (nerf de inimigo): sem player (ou na protection zone) tenta de novo em 1,5 s
--   * falha por exhaust (outro jutsu saiu por volta do uso e o jutsu de velocidade nao saiu) nao conta como falha: tenta de novo em 0,8 s
--   * usar o jutsu na mao zera a espera
local SPEED_SPELL = "concentrate chakra feet"
local SPEED_WAIT, SPEED_QUICK_DROP, SPEED_GAP, SPEED_MAX_GAP, SPEED_QUIET, SPEED_QUIET_PVP = 1500, 4000, 2500, 60000, 900, 1400
local SPEED_FREE_GAP, SPEED_EXHAUST_RETRY = 1500, 800
local speedFails, speedNextTry, speedAttemptAt, speedHasteSince = 0, 0, nil, nil
local lastOwnSpellAt, lastOtherSpellAt, speedSaidAt = 0, 0, 0   -- falas (laranja) de jutsu do proprio personagem

onTalk(function(name, level, mode, text)
    if mode ~= 44 or name ~= player:getName() then return end
    lastOwnSpellAt = now
    if tostring(text or ""):lower():trim() == SPEED_SPELL then
        speedSaidAt = now
        if not speedAttemptAt then speedFails = 0 end                  -- uso manual: zera a espera
    else
        lastOtherSpellAt = now
    end
end)

-- Restricoes de exhaust so valem no modo PVP COM player (nao amigo) na tela; contra mobs e no modo Farm usa sem restricao
-- player (que nao seja amigo) na tela? so consultado quando um uso falha (raro)
local function speedPlayersOnScreen()
    if isInPz() then return false end
    for _, creature in ipairs(getSpectators()) do
        if creature:isPlayer() and not creature:isLocalPlayer() then
            local ok, friend = pcall(isFriend, creature)
            if not (ok and friend == true) then return true end
        end
    end
    return false
end

local function speedRestricted()
    if not (ModoBot and ModoBot.pvp) then return false end
    return speedPlayersOnScreen()
end

local function speedBackoff()
    return math.min(SPEED_MAX_GAP, SPEED_GAP * (2 ^ (speedFails - 1)))
end

flash = macro(500, "Correr", function()
    if hasHaste() then
        if not speedHasteSince then speedHasteSince = now end      -- haste ativo: nada a fazer
        speedAttemptAt = nil
        return
    end
    if speedHasteSince then                                        -- o haste acabou agora
        if now - speedHasteSince < SPEED_QUICK_DROP and speedRestricted() then
            speedFails = math.min(speedFails + 1, 10)                  -- caiu logo e ha player: provavel nerf, espera
            speedNextTry = now + speedBackoff()
    else
        speedFails = 0
    end
    speedHasteSince = nil
    end
    if speedAttemptAt then
        if now - speedAttemptAt < SPEED_WAIT then return end         -- esperando o efeito aparecer
        local attemptAt = speedAttemptAt
        speedAttemptAt = nil                                         -- usou e nao veio haste:
        if speedSaidAt < attemptAt and lastOtherSpellAt >= attemptAt - 1500 then
            speedNextTry = now + SPEED_EXHAUST_RETRY                   --   outro jutsu por perto e o nosso nao saiu: exhaust
        elseif not speedRestricted() then
            speedFails = 0
            speedNextTry = now + SPEED_FREE_GAP                        --   sem player: tenta de novo logo
        else
            speedFails = math.min(speedFails + 1, 10)
            speedNextTry = now + speedBackoff()                        --   com player: espera cada vez mais
        end
    end
    local isSealed = storage.sealedTypes and storage.sealedTypes.speed and storage.sealedTypes.speed >= os.time();
    if isSealed or hppercent() < 80 then return end
    local restricted = speedRestricted()
    if restricted and ((stopCombo and stopCombo >= now) or (stackBusyUntil and stackBusyUntil >= now)) then return end
    if now < speedNextTry then return end
    if restricted then
        local attacked = g_game.getAttackingCreature()
        if now - lastOwnSpellAt < ((attacked and attacked:isPlayer()) and SPEED_QUIET_PVP or SPEED_QUIET) then return end
    end
    if type(getSpellCoolDown) == "function" and getSpellCoolDown(SPEED_SPELL) then return end
    if type(canCast) == "function" and canCast(SPEED_SPELL, true) == false then return end
    speedAttemptAt = now
    say(SPEED_SPELL)
end,leftPanel)

flash = addIcon("flash", {item =13259, text = "Big\nSpeed"}, flash)
