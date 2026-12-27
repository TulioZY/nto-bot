-- Aba User: macros de uso diario (delay das macros, hotkeys, PT, WASD virar, jump scroll, icones CaveBot/TargetBot).

setDefaultTab("User")
UI.Label()

DelayMacro = {}
DelayMacro.horizontalScrollBar = [[
Panel
  height: 35
  margin-top: 3

  Label
    id: text
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    text-align: center
    font: verdana-11px-rounded

  HorizontalScrollBar
    id: scroll
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: prev.bottom
    margin-top: 3
    minimum: 0
    maximum: 10
    step: 1
    font: verdana-11px-rounded
]]
storage.scrollBars1 = storage.scrollBars1 or {}

local function addScrollBar(id, title, min, max, defaultValue)
    local widget = setupUI(DelayMacro.horizontalScrollBar, panel)

    widget.scroll:setRange(min, max)

    if max - min > 1000 then
        widget.scroll:setStep(100)
    elseif max - min > 100 then
        widget.scroll:setStep(10)
    end

    widget.scroll:setValue(storage.scrollBars1[id] or defaultValue)

    function widget.scroll.onValueChange(scroll, value)
        storage.scrollBars1[id] = value

        widget.scroll:setText(title ..value)
    end

    widget.text:setText('MACRO DELAY:')
    widget.text:setColor(corText)
    widget.scroll.onValueChange(widget.scroll, widget.scroll:getValue())
end

addScrollBar("macroDelay", "", 10, 1000, 200);

----------------------------- INGAME SCRIPTS ------------------

-- allows to test/edit bot lua scripts ingame, you can have multiple scripts like this, just change storage.ingame_lua
local hotkeysButton = UI.Button("HOTKEYS", function(newText)
    UI.MultilineEditorWindow(storage.ingame_hotkeys or "", {title="Hotkeys editor", description="Adicione suas scripts aqui!"}, function(text)
        storage.ingame_hotkeys = text
        reload()
    end)
end)
if ConfigsParts then ConfigsParts.add("jutsus", 41, hotkeysButton) end   -- painel CONFIGS > Jutsus
-- lugar do botao Design do Bot (criado no zz_Design.lua)
designSlot = setupUI("Panel\n  height: 28\n")
if ConfigsParts then ConfigsParts.add("visual", 10, designSlot) end   -- painel CONFIGS > Visual (o botao DESIGN DO BOT fica dentro)



for _, scripts in pairs({storage.ingame_hotkeys}) do
    if type(scripts) == "string" and scripts:len() > 3 then
        local status, result = pcall(function()
            assert(load(scripts, "ingame_editor"))()
        end)
        if not status then
            error("Ingame edior error:\n" .. result)
        end
    end
end

UI.Separator()

-------------------------- PARTY SCRIPT -------------------------------

local partyz = UI.Label()
partyz:setColor(corText)
partyz:setText("~~ PTs ~~")

---- ACEITA PT

local aceitarPT = true  -- Defina como 'true' para aceitar convites de PT, ou 'false' para n�o aceitar

macro(1000, "Aceita PT", function()
    if aceitarPT then  -- Verifica se a vari�vel est� ativada
        for z, spec in ipairs(getSpectators()) do
            if spec:isPlayer() and spec:getShield() == 1 then
                g_game.partyJoin(spec:getId())  -- Entra no PT se as condi��es forem atendidas
            end
    end
    end
end)

---- INVITA PT

local ptinvite = true

-- Register once on the first enabled tick. Legacy post-disable behavior is preserved.
-- Alem de responder "pt", convida sozinho quem esta na Player List e aparece na tela (1 verificacao por segundo; cada nome
-- so e convidado de novo depois de 2 min). So convida sem escudo de PT e se voce pode convidar (sem PT ou lider).
local partyInviteHandlerRegistered = false
local INVITE_EVERY_MS, INVITE_AGAIN_MS = 1000, 120000
local inviteCheckAt, inviteCooldown = 0, {}
local listSet, listCount, listBuiltAt = {}, -1, 0
macro(200, "Invita PT", function()
    if not partyInviteHandlerRegistered then
        partyInviteHandlerRegistered = true

        onTalk(function(name, level, mode, text, channelId, pos)
            if ptinvite then
                if name == player:getName() then return end
                if mode ~= 1 then  return end
                if text:lower():match("^%s*pt%s*$") then   -- so "pt" sozinho
                    local friend = getPlayerByName(name)
                    if friend then
                        g_game.partyInvite(friend:getId())
                        if PlayerListAuto then PlayerListAuto.add(name) end   -- entra na Player List (se a caixa estiver marcada)
                    end
                end
            end
        end)
    end

    if now < inviteCheckAt then return end
    inviteCheckAt = now + INVITE_EVERY_MS
    local list = storage.playerList and storage.playerList.friendList
    if type(list) ~= "table" or #list == 0 then return end
    if player:getShield() % 2 ~= 0 then return end   -- convidado ou membro de uma PT: nao pode convidar
    if #list ~= listCount or now - listBuiltAt > 10000 then   -- a lista muda pouco: refaz o indice so de vez em quando
        listSet, listCount, listBuiltAt = {}, #list, now
        for _, listed in ipairs(list) do listSet[tostring(listed):lower()] = true end
    end
    for _, creature in ipairs(getSpectators()) do
        if creature:isPlayer() and not creature:isLocalPlayer() and creature:getShield() == 0 and not creature:isPartyMember() then
            local lower = creature:getName():lower()
            if listSet[lower] and (inviteCooldown[lower] or 0) <= now then
                inviteCooldown[lower] = now + INVITE_AGAIN_MS
                g_game.partyInvite(creature:getId())
            end
        end
    end
end)

addSeparator()

-------------------- WASD VIRAR ---------------

macro(1, function()
    if Spells.keyDown('w') and dir ~= 0 then
        return turn(0)
    elseif Spells.keyDown('d') and dir ~= 1 then
        return turn(1)
    elseif Spells.keyDown('s') and dir ~= 2 then
        return turn(2)
    elseif Spells.keyDown('a') and dir ~= 3 then
        return turn(3)
    end
end)

---------------- JUMP SCROLL -----------------

local gamePanel = modules.game_interface.gameMapPanel

gamePanel.onMouseWheel = function(widget, mousePos, scroll)
    if not ManualPrioridade.ativa() and stopCombo and stopCombo >= now + 350 then return end

    local direction = (scroll == 1) and "up" or "down"
    for i = 1, 5 do
        ManualPrioridade.falar("jump " .. direction)
    end
end

-------------------- Cave/Target Icon ----------------------
if not (ModoBot and ModoBot.pvp) then   -- no PVP nao ha CaveBot/TargetBot

    local cIcon = addIcon("cI",{text="Cave\nBot",switchable=false,moveable=true}, function()
        if CaveBot.isOff() then
            CaveBot.setOn()
        else
            CaveBot.setOff()
        end
    end)
cIcon:setSize({height=30,width=50})
cIcon.text:setFont('verdana-11px-rounded')

local tIcon = addIcon("tI",{text="Target\nBot",switchable=false,moveable=true}, function()
    if TargetBot.isOff() then
        TargetBot.setOn()
    else
        TargetBot.setOff()
    end
end)
tIcon:setSize({height=30,width=50})
tIcon.text:setFont('verdana-11px-rounded')

macro(50,function()
    if CaveBot.isOn() then
        cIcon.text:setColoredText({"CaveBot\n","white","ON","green"})
    else
        cIcon.text:setColoredText({"CaveBot\n","white","OFF","red"})
    end
    if TargetBot.isOn() then
        tIcon.text:setColoredText({"Target\n","white","ON","green"})
    else
        tIcon.text:setColoredText({"Target\n","white","OFF","red"})
    end
end)
end

setDefaultTab("Main")
