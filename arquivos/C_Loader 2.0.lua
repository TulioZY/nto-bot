-- NTO Ultimate: adaptacao de APIs removidas no update (2026-11).
-- Nao altera dados persistidos, ordem de combo, fugas ou formato de configuracao.
-- A disponibilidade das APIs substitutas depende do novo cliente.
-- A UI de texto abaixo usa o parser do proprio OTClient quando exposto ao bot.
local function createLoaderWidget(otml, explicitParent)
    if not g_ui or type(g_ui.loadUIFromString) ~= 'function' then
        error('[C_Loader] O cliente nao expoe g_ui.loadUIFromString. '
          .. 'Nao e possivel reconstruir as janelas sem a API de UI oficial.')
    end

    local parentWidget = explicitParent
    if not parentWidget then
        local context = G and G.botContext
        parentWidget = (context and context.panel) or panel
    end
    if not parentWidget then
        error('[C_Loader] Painel atual do Bot indisponivel para criar a interface.')
    end

    local widget = g_ui.loadUIFromString(otml, parentWidget)
    if not widget then
        error('[C_Loader] Falha ao criar widget da interface.')
    end
    widget.botWidget = true
    return widget
end

-- Preferir funcoes de teclado exportadas pelo Bot; fallback para teclado global.
-- Sem API valida, nao presumimos tecla apertada (evita casts acidentais).
local missingKeyboardWarning = false
local function unavailableKeyboard()
    if missingKeyboardWarning then return false end
    missingKeyboardWarning = true
    local messageText = '[C_Loader] API de teclado indisponivel; hotkeys e arraste por Ctrl desativados.'
    if type(warn) == 'function' then
        pcall(warn, messageText)
    elseif type(print) == 'function' then
        print(messageText)
    end
    return false
end

-- Botoes do mouse nas Manual Keys: a tecla vira "Mouse<n>" (ex.: Mouse7, Ctrl+Mouse4). Devolve nil se nao for tecla de mouse.
function ManualMouseHeld(keys)
    if type(keys) ~= 'string' or not keys:find('Mouse%d') then return nil end
    for raw in keys:gmatch('[^+]+') do
        local part = raw:match('^%s*(.-)%s*$')
        local n = part:match('^Mouse(%d+)$')
        local ok, held
        if n then
            ok, held = pcall(function() return g_mouse and g_mouse.isPressed(tonumber(n)) end)
        else
            ok, held = pcall(function()
                if type(isKeyPressed) == 'function' then return isKeyPressed(part) end
                return g_keyboard and g_keyboard.isKeyPressed(part)
            end)
        end
        if not (ok and held) then return false end
    end
    return true
end

local function keyDown(key)
    local mouse = ManualMouseHeld(key)
    if mouse ~= nil then return mouse end
    if type(isKeyPressed) == 'function' then
        return not not isKeyPressed(key)
    end
    if g_keyboard and type(g_keyboard.isKeyPressed) == 'function' then
        return not not g_keyboard.isKeyPressed(key)
    end
    return unavailableKeyboard()
end

local function ctrlDown()
    if type(isCtrlPressed) == 'function' then
        return not not isCtrlPressed()
    end
    if g_keyboard and type(g_keyboard.isCtrlPressed) == 'function' then
        return not not g_keyboard.isCtrlPressed()
    end
    return keyDown('Ctrl')
end

local function keysDown(keys)
    local mouse = ManualMouseHeld(keys)
    if mouse ~= nil then return mouse end
    if type(areKeysPressed) == 'function' then
        return not not areKeysPressed(keys)
    end
    if g_keyboard and type(g_keyboard.areKeysPressed) == 'function' then
        return not not g_keyboard.areKeysPressed(keys)
    end
    -- Fallback de atalhos simples/compostos quando so ha leitura individual.
    if type(keys) ~= 'string' or keys == '' then return unavailableKeyboard() end
    local seen = false
    for key in keys:gmatch('[^+]+') do
        key = key:match('^%s*(.-)%s*$')
        if key == '' then return false end
        seen = true
        local lower = key:lower()
        local pressed
        if lower == 'ctrl' or lower == 'control' then
            pressed = ctrlDown()
        elseif lower == 'shift' and g_keyboard and type(g_keyboard.isShiftPressed) == 'function' then
            pressed = g_keyboard.isShiftPressed()
        elseif lower == 'alt' and g_keyboard and type(g_keyboard.isAltPressed) == 'function' then
            pressed = g_keyboard.isAltPressed()
        else
            pressed = keyDown(key)
        end
        if not pressed then return false end
    end
    return seen
end

local function clientIsMobile()
    if g_platform and type(g_platform.isMobile) == 'function' then
        local ok, isMobile = pcall(g_platform.isMobile)
        if ok then return not not isMobile end
    end
    -- Preferir comportamento desktop quando a plataforma nao informa o dispositivo.
    return false
end

corText = (storage.botDesign and storage.botDesign.color) or '#84003E'  -- troque pela aba User > Design do Bot

-- Fresh helpers for each original initialization phase; keep global lookup semantics.
local function createProfileIO()
    local functions = {}
    functions.readProfile = function(filePath, callback)
      if g_resources.fileExists(filePath) then
          local status, result = pcall(function()
              return json.decode(g_resources.readFileContents(filePath))
          end)
          if not status then
              return onError("Erro carregando arquivo (" .. filePath .. "). Para consertar o problema, exclua o arquivo. Detalhes: " .. result)
          end

          callback(result);
      end
    end

    functions.saveProfile = function(configFile, content)
      local status, result = pcall(function()
          return json.encode(content, 2)
      end);

      if not status then
          return onError("Erro salvando configura��o. Detalhes: " .. result);
      end

      if result:len() > 100 * 1024 * 1024 then
          return onError("Arquivo de configura��o acima de 100MB, n�o ser� salvo.");
      end

      g_resources.writeFileContents(configFile, result);
    end
    return functions
end


scriptFuncs = createProfileIO();
comboSpellsWidget = {};
fugaSpellsWidgets = {};



storageProfiles = {
  comboSpells = {},
  fugaSpells = {},
  keySpells = {}
}

MAIN_DIRECTORY = "/bot/" .. modules.game_bot.contentsPanel.config:getCurrentOption().text .. "/storage/"
STORAGE_DIRECTORY = "" .. MAIN_DIRECTORY .. g_game.getWorldName() .. '.json';


if not g_resources.directoryExists(MAIN_DIRECTORY) then
  g_resources.makeDir(MAIN_DIRECTORY);
end

scriptFuncs.readProfile(STORAGE_DIRECTORY, function(result)
  storageProfiles = result
  if (type(storageProfiles.comboSpells) ~= 'table') then
      storageProfiles.comboSpells = {};
  end
  if (type(storageProfiles.fugaSpells) ~= 'table') then
      storageProfiles.fugaSpells = {};
  end
  if (type(storageProfiles.keySpells) ~= 'table') then
      storageProfiles.keySpells = {};
  end
end);


scriptFuncs.reindexTable = function(t)
  if not t or type(t) ~= "table" then return end

  local i = 0
  for _, e in pairs(t) do
      i = i + 1
      e.index = i
  end
end

firstLetterUpper = function(str)
  return (str:gsub("(%a)([%w_']*)", function(first, rest) return first:upper()..rest:lower() end))
end

function formatTime(seconds)
  if seconds < 60 then
      return seconds .. 's'
  else
      local minutes = math.floor(seconds / 60)
      local remainingSeconds = seconds % 60
      return string.format("%dm %02ds", minutes, remainingSeconds)
  end
end


formatRemainingTime = function(time)
  local remainingTime = (time - now) / 1000;
  local timeText = '';
  timeText = string.format("%.0f", (time - now) / 1000).. "s";
  return timeText;
end


attachSpellWidgetCallbacks = function(widget, spellId, table)
  widget.onDragEnter = function(self, mousePos)
      if not ctrlDown() then
          return false
      end
      self:breakAnchors()
      self.movingReference = { x = mousePos.x - self:getX(), y = mousePos.y - self:getY() }
      return true
  end

  widget.onDragMove = function(self, mousePos, moved)
      local parentRect = self:getParent():getRect()
      local newX = math.min(math.max(parentRect.x, mousePos.x - self.movingReference.x), parentRect.x + parentRect.width - self:getWidth())
      local newY = math.min(math.max(parentRect.y - self:getParent():getMarginTop(), mousePos.y - self.movingReference.y), parentRect.y + parentRect.height - self:getHeight())
      self:move(newX, newY)
      if table[spellId] then
          table[spellId].widgetPos = {x = newX, y = newY}
          scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles)
      end
      return true
  end

  widget.onDragLeave = function(self, pos)
      return true
  end
end

function getPlayersAttack(multifloor)
  multifloor = multifloor or false;
  local count = 0;
  for _, spec in ipairs(getSpectators(multifloor)) do
      if spec:isPlayer() and spec:isTimedSquareVisible() and table.equals(spec:getTimedSquareColor(), colorToMatch) then
          count = count + 1;
      end
  end
  return count
end

function calculatePercentage(var)
  local multiplier = getPlayersAttack(false);
  return multiplier and var + (multiplier * 5) or var
end

-- Vari�vel global para controlar o tempo de parada do combo
stopCombo = 500

------------------------- PRIORIDADE DA MANUAL KEY --------------
-- Enquanto uma Manual Key e usada, nenhum outro jutsu do bot sai. Excecao: regeneration (cura).
ManualPrioridade = { janela = 600, ate = 0, ultimo = {} }
local falaDoBot = say

say = function(words, ...)
  if ManualPrioridade.ate >= now and not tostring(words):lower():find("regeneration", 1, true) then return end
  return falaDoBot(words, ...)
end

function ManualPrioridade.ativa()
  return ManualPrioridade.ate >= now
end

-- fala sem passar pelo filtro: so para comandos dados pelo proprio jogador
function ManualPrioridade.falar(words)
  return falaDoBot(words)
end

-- abre a janela de prioridade e solta o jutsu (no maximo um a cada 90 ms por jutsu)
function ManualPrioridade.usar(words)
  ManualPrioridade.ate = now + ManualPrioridade.janela
  stopCombo = math.max(stopCombo or 0, ManualPrioridade.ate)
  if not words or words == "" then return end
  local last = ManualPrioridade.ultimo[words]
  if last and now - last < 90 then return end
  ManualPrioridade.ultimo[words] = now
  falaDoBot(words)
end

-- Fun��o melhorada para verificar se deve parar para lan�ar fuga
function stopToCast()
  -- Verifica se alguma tecla manual de fuga est� pressionada
  if isAnySelectedKeyPressed() then
    -- Se uma tecla manual for pressionada, define stopCombo para parar o combo
    stopCombo = now + 500 -- Para o combo por 2 segundos
    return true -- Prioriza teclas manuais, ignorando cooldowns
  end
  
  -- Verifica situa��es de HP baixo ou cooldowns ativos
  for index, value in ipairs(storageProfiles.fugaSpells) do
    if value.enabled then
      -- Verifica se h� cooldown ativo
      if value.activeCooldown and value.activeCooldown >= now then 
        return true
      end
      
      -- Verifica situa��o de HP extremamente baixo (ignora cooldown total)
      local calculatedHealth = calculatePercentage(value.selfHealth)
      if hppercent() <= calculatedHealth - 15 then -- Situa��o extrema
        -- Define stopCombo para parar o combo em situa��o extrema
        stopCombo = now + 500
        return true -- Ignora cooldown em situa��o extrema
      end
      
      -- Verifica HP baixo normal
      if hppercent() <= calculatedHealth + 5 then
        if not value.totalCooldown or value.totalCooldown <= now then
          return true
        end
      end
    end
  end
  return false
end

-- Fun��o melhorada para verificar se alguma tecla manual est� pressionada
function isAnySelectedKeyPressed()
  for index, value in ipairs(storageProfiles.keySpells) do
    if value.enabled and (not ManualKeyAllowed or ManualKeyAllowed(value)) and keyDown(value.keyPress) then
      -- Se uma tecla manual for pressionada, ativa a fuga correspondente
      if value.spellCast and value.spellCast ~= "" then
        say(value.spellCast)
      end
      return true
    end
  end
  return false
end 

------------------------- USER MACROS -------------------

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
	local widget = createLoaderWidget(DelayMacro.horizontalScrollBar, panel)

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
UI.Button("Hotkeys", function(newText)
  UI.MultilineEditorWindow(storage.ingame_hotkeys or "", {title="Hotkeys editor", description="Adicione suas scripts aqui!"}, function(text)
    storage.ingame_hotkeys = text
    reload()
  end)
end)
-- lugar do botao Design do Bot (criado no zz_Design.lua)
designSlot = setupUI("Panel\n  height: 28\n")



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
local partyInviteHandlerRegistered = false
macro(200, "Invita PT", function()
  if partyInviteHandlerRegistered then return end
  partyInviteHandlerRegistered = true

onTalk(function(name, level, mode, text, channelId, pos)
  if ptinvite then
  if name == player:getName() then return end
    if mode ~= 1 then  return end
    if text:lower():match("^%s*pt%s*$") then   -- so "pt" sozinho
        local friend = getPlayerByName(name)
        if friend then g_game.partyInvite(friend:getId()) end
      end
    end
  end)
end)

addSeparator()

-------------------- WASD VIRAR ---------------

macro(1, function()
  if keyDown('w') and dir ~= 0 then
      return turn(0)
  elseif keyDown('d') and dir ~= 1 then
      return turn(1)
  elseif keyDown('s') and dir ~= 2 then
      return turn(2)
  elseif keyDown('a') and dir ~= 3 then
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

setDefaultTab('Main')


scriptFuncs = createProfileIO();
comboSpellsWidget = {};
fugaSpellsWidgets = {};



storageProfiles = {
    comboSpells = {},
    fugaSpells = {},
    keySpells = {}
}

MAIN_DIRECTORY = "/bot/" .. modules.game_bot.contentsPanel.config:getCurrentOption().text .. "/storage/"
STORAGE_DIRECTORY = "" .. MAIN_DIRECTORY .. g_game.getWorldName() .. '.json';


if not g_resources.directoryExists(MAIN_DIRECTORY) then
    g_resources.makeDir(MAIN_DIRECTORY);
end

function resetCooldowns()
    if storageProfiles then
        if storageProfiles.comboSpells then
            for _, spell in ipairs(storageProfiles.comboSpells) do
                spell.cooldownSpells = nil 
            end
        end
        if storageProfiles.fugaSpells then
            for _, spell in ipairs(storageProfiles.fugaSpells) do
                spell.totalCooldown = nil;
                spell.activeCooldown = nil;
            end
        end
     end
end


scriptFuncs.readProfile(STORAGE_DIRECTORY, function(result)
    storageProfiles = result;
    if (type(storageProfiles.comboSpells) ~= 'table') then
        storageProfiles.comboSpells = {};
    end
    if (type(storageProfiles.fugaSpells) ~= 'table') then
        storageProfiles.fugaSpells = {};
    end
    if (type(storageProfiles.keySpells) ~= 'table') then
        storageProfiles.keySpells = {};
    end
    resetCooldowns();
    -- v1.7: migracao de aplicacoes antigas. comboLabRotation forcava o
    -- executor experimental a tomar o lugar do Combo nativo em todo relog.
    -- O backup da aplicacao antiga permite recuperar jutsus que ficaram FORA
    -- da ordem vencedora. Eles permanecem no Combo como DESATIVADOS.
    if storageProfiles.comboLabRotation ~= nil then
        local oldRotation=storageProfiles.comboLabRotation
        local backupId=type(oldRotation)=='table' and oldRotation.backupId or nil
        if type(backupId)=='string' and backupId:match('^[%w%-]+$') then
            local backupPath=MAIN_DIRECTORY..'combo_lab_backup_'..
                player:getName():gsub('[^%w]','_')..'_'..backupId..'.json'
            local okBackup,backup=pcall(function()
                if not g_resources.fileExists(backupPath) then return nil end
                return json.decode(g_resources.readFileContents(backupPath))
            end)
            if okBackup and type(backup)=='table' and backup.id==backupId and
                type(backup.before)=='table' and type(backup.before.comboSpells)=='table' and
                type(backup.after)=='table' and type(backup.after.comboSpells)=='table' and
                type(backup.scope)=='table' and
                backup.scope.character==player:getName() and
                backup.scope.world==g_game.getWorldName() and
                backup.scope.config==modules.game_bot.contentsPanel.config:getCurrentOption().text then
                local compatible=#storageProfiles.comboSpells==#backup.after.comboSpells
                if compatible then
                    for i,row in ipairs(storageProfiles.comboSpells) do
                        if type(row)~='table' or type(backup.after.comboSpells[i])~='table' or
                            row.spellCast~=backup.after.comboSpells[i].spellCast then
                            compatible=false;break
                        end
                    end
                end
                if compatible then
                    local kept={}
                    for _,row in ipairs(storageProfiles.comboSpells) do kept[row.spellCast]=true end
                    for _,row in ipairs(backup.before.comboSpells) do
                        if type(row)=='table' and type(row.spellCast)=='string' and
                            not kept[row.spellCast] then
                            local spare=json.decode(json.encode(row))
                            spare.index=#storageProfiles.comboSpells+1
                            spare.enabled=false
                            spare.cooldownSpells=nil
                            storageProfiles.comboSpells[#storageProfiles.comboSpells+1]=spare
                            kept[spare.spellCast]=true
                        end
                    end
                end
            end
        end
        storageProfiles.comboLabRotation=nil
        -- Nao iniciar ataques automaticamente depois da migracao no relog.
        -- O usuario reativa o Combo manualmente, apos conferir a ordem.
        if type(storage)=='table' and type(storage.iconScripts)=='table' then
            storage.iconScripts.comboMacro=false
        end
        scriptFuncs.saveProfile(STORAGE_DIRECTORY,storageProfiles)
    end
end);


scriptFuncs.reindexTable = function(t)
    if not t or type(t) ~= "table" then return end

    local i = 0
    for _, e in pairs(t) do
        i = i + 1
        e.index = i
    end
end

firstLetterUpper = function(str)
    return (str:gsub("(%a)([%w_']*)", function(first, rest) return first:upper()..rest:lower() end))
end

storage['iconScripts'] = storage['iconScripts'] or {
    comboMacro = false,
    fugaMacro = false,
    showInfos = false,
    keyMacro = false
}

local isOn = storage['iconScripts'];

function removeTable(tbl, index)
    table.remove(tbl, index)
end

function canCastFuga()
    for key, value in ipairs(storageProfiles.fugaSpells) do
        local isLifesActive = (value.activeCooldown and value.activeCooldown >= now) and (value.enableLifes and value.lifes > 0);
        local isMultipleActive = value.enableMultiple and value.count > 0 ;
        local isNormalActive = value.activeCooldown and value.activeCooldown >= now;
        if (isLifesActive or isNormalActive) then
            return true;
        end
    end
    return false;
end


function getPlayersAttack(multifloor)
    multifloor = multifloor or false;
    local count = 0;
    for _, spec in ipairs(getSpectators(multifloor)) do
        if spec:isPlayer() and spec:isTimedSquareVisible() and table.equals(spec:getTimedSquareColor(), colorToMatch) then
            count = count + 1;
        end
    end
    return count;
end


local storageAttackers = {};
local timeClean = 2;

onTextMessage(function(mode, text)
    if text:find('hitpoints due to an attack by') then
        local pattern = 'You lose (%d+) hitpoints due to an attack by (.+)%.'
        local hp, attackerName = text:match(pattern)
        local attackerCreature = getCreatureByName(attackerName)
        if attackerCreature and attackerCreature:isPlayer() then
            local alreadyExists = false
            for _, attackerInfo in ipairs(storageAttackers) do
                if attackerInfo.name == attackerName then
                    alreadyExists = true;
                    attackerInfo.time = os.time();
                    break
                end
            end
            if not alreadyExists then
                table.insert(storageAttackers, {name = attackerName, time = os.time()})
            end
        end
    end
end);

macro(100, function()
    local currentTime = os.time()
    for i = #storageAttackers, 1, -1 do
        local attackerInfo = storageAttackers[i]
        if (currentTime - attackerInfo.time) > timeClean then
            table.remove(storageAttackers, i)
        end
    end
end);

function calculatePercentage(var)
    local multiplier = #storageAttackers;
    return multiplier and var + (multiplier * 7) or var
end

-- Para o combo SO quando o macro de fuga vai mesmo lancar uma fuga agora. Antes o combo parava tambem quando:
--  - havia uma fuga ATIVA e outra fuga (de indice menor) estava com o HP no limite e pronta: o macro de fuga nao lanca
--    nada enquanto ha fuga ativa, entao o combo ficava parado durante toda a fuga ativa (ex.: Raiton Bunshin do Kakashi);
--  - a fuga com HP no limite estava DESLIGADA (nunca e lancada) e mesmo assim parava o combo.
function stopToCast()
    if not fugaIcon.title:isOn() then return false; end
    if canCastFuga() then return false; end   -- (o nome e invertido) true = ja ha uma fuga ativa: o combo segue normalmente
    for index, value in ipairs(storageProfiles.fugaSpells) do
        if value.enabled and hppercent() <= calculatePercentage(value.selfHealth) + 3 then
            if (not value.totalCooldown or value.totalCooldown <= now) then
                return true;
            end
        end
    end
    return false;
end

function isAnySelectedKeyPressed()
    for index, value in ipairs(storageProfiles.keySpells) do
        if value.enabled and (not ManualKeyAllowed or ManualKeyAllowed(value)) and (keyDown(value.keyPress)) then
            return true;
        end
    end
    return false;
end

function formatTime(seconds)
    if seconds < 60 then
        return seconds .. 's'
    else
        local minutes = math.floor(seconds / 60)
        local remainingSeconds = seconds % 60
        return string.format("%dm %02ds", minutes, remainingSeconds)
    end
end

formatRemainingTime = function(time)
    local remainingTime = (time - now) / 1000;
    local timeText = '';
    timeText = string.format("%.0f", (time - now) / 1000).. "s";
    return timeText;
end

attachSpellWidgetCallbacks = function(widget, spellId, table)
    widget.onDragEnter = function(self, mousePos)
        if not ctrlDown() then
            return false
        end
        self:breakAnchors()
        self.movingReference = { x = mousePos.x - self:getX(), y = mousePos.y - self:getY() }
        return true
    end

    widget.onDragMove = function(self, mousePos, moved)
        local parentRect = self:getParent():getRect()
        local newX = math.min(math.max(parentRect.x, mousePos.x - self.movingReference.x), parentRect.x + parentRect.width - self:getWidth())
        local newY = math.min(math.max(parentRect.y - self:getParent():getMarginTop(), mousePos.y - self.movingReference.y), parentRect.y + parentRect.height - self:getHeight())
        self:move(newX, newY)
        if table[spellId] then
            table[spellId].widgetPos = {x = newX, y = newY}
            scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles)
        end
        return true
    end

    widget.onDragLeave = function(self, pos)
        return true
    end
end

forceSay = function(t)
    if type(t) ~= 'table' then
        for i = 0, 10 do
            stopCombo = now + 350;
            return say(t)
        end
    end
    for i = 0, 10 do
        stopCombo = now + 350;
        return say(t.toSay or t.text)
    end
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

local spellEntry = [[
UIWidget
  background-color: alpha
  text-offset: 18 0
  focusable: true
  height: 16

  CheckBox
    id: enabled
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    width: 15
    height: 15
    margin-top: 2
    margin-left: 3
    image-source: /images/ui/checkbox_round

    $hover !disabled:
      image-color: white
  
    $!checked:
      image-color: red
  
    $checked:
      image-color: red
  
    $disabled:
      image-color: #dfdfdf88
      color: #dfdfdf88
      opacity: 0.8
      change-cursor-image: false

  $focus:
    background-color: 
    opacity: 0.4

  CheckBox
    id: showTimespell
    anchors.left: enabled.left
    anchors.verticalCenter: parent.verticalCenter
    width: 15
    height: 15
    margin-top: 2
    margin-left: 15
    image-source: /images/ui/checkbox_round

    $hover !disabled:
      image-color: white
  
    $!checked:
      image-color: red
  
    $checked:
      image-color: red
  
    $disabled:
      image-color: #dfdfdf88
      color: #dfdfdf88
      opacity: 0.8
      change-cursor-image: false

  $focus:
    background-color: gray		
    opacity: 0.9


  Label
    id: textToSet
    anchors.left: showTimespell.left
    anchors.verticalCenter: parent.verticalCenter
    margin-left: 20

  Button
    id: remove
    !text: tr('x')
    color: red
    anchors.right: parent.right
    margin-right: 15
    width: 15
    height: 15
    tooltip: Remove Spell
]]

local widgetConfig = [[
UIWidget
  background-color: #00000000
  font: verdana-11px-rounded
  opacity: 1.8
  padding: 1 5
  focusable: true
  phantom: false
  draggable: true
  text-auto-resize: true
]]

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

comboIcon = createLoaderWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: COMBO
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

keyIcon = createLoaderWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: MANUAL KEYS
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

comboInterface = createLoaderWidget([[
MainWindow
  text: Combo Panel
  padding: 0
  anchors.centerIn: parent
  font: sans-bold-16px
  size: 560 335
  TextList
    id: spellList
    anchors.left: parent.left
    anchors.top: parent.top
    padding: 1
    size: 247 205
    margin-top: 40
    margin-left: 18
    vertical-scrollbar: spellListScrollBar
  VerticalScrollBar
    id: spellListScrollBar
    anchors.top: spellList.top
    anchors.bottom: spellList.bottom
    anchors.right: spellList.right
    step: 50
    pixels-scroll: true
  Button
    id: moveUp
    anchors.bottom: parent.bottom
    text: Move Up
    anchors.left: spellList.right
    margin-left: 22
    size: 68 26
    margin-bottom: 62
  Button
    id: moveDown
    anchors.bottom: parent.bottom
    text: Move Down
    anchors.left: moveUp.right
    margin-left: 4
    size: 74 26
    margin-bottom: 62
  VerticalSeparator
    id: sep2
    anchors.top: parent.top
    anchors.bottom: closeButton.top
    anchors.horizontalCenter: parent.horizontalCenter
    margin-top: 40
    margin-bottom: 5
    margin-left: 0
  HorizontalSeparator
    id: separator
    anchors.right: parent.right
    anchors.left: parent.left
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: closeButton.top
    margin-bottom: 5
    margin-left: 15
    margin-right: 15
  Label
    id: castSpellLabel
    anchors.left: castSpell.right
    anchors.top: parent.top
    text: Cast Spell
    color: white
    margin-top: 53
    margin-left: 3
  TextEdit
    id: castSpell
    anchors.left: spellList.right
    anchors.top: parent.top
    margin-top: 50
    margin-left: 45
    width: 115
  Label
    id: orangeSpellLabel
    anchors.left: orangeSpell.right
    anchors.top: parent.top
    text: Msg Laranja
    color: white
    margin-top: 83
    margin-left: 3
  TextEdit
    id: orangeSpell
    anchors.left: spellList.right
    anchors.top: parent.top
    margin-top: 80
    margin-left: 45
    width: 114
  CheckBox
    id: sameSpell
    anchors.left: orangeSpellLabel.right
    anchors.top: parent.top
    margin-top: 83
    margin-left: 4
    tooltip: Orange Spell = Cast Spell?
  Label
    id: onScreenLabel
    anchors.left: orangeSpell.right
    anchors.top: parent.top
    text: On Screen
    color: white
    margin-top: 113
    margin-left: 3
  TextEdit
    id: onScreen
    anchors.left: spellList.right
    anchors.top: parent.top
    margin-left: 45
    margin-top: 110
    width: 115
  Label
    id: cooldownLabel
    anchors.left: cooldown.right
    anchors.top: parent.top
    margin-top: 140
    margin-left: 5
    text: Cooldown
    color: white
  HorizontalScrollBar
    id: cooldown
    anchors.left: spellList.right
    margin-left: 45
    anchors.top: parent.top
    margin-top: 140
    width: 125
    minimum: 0
    maximum: 60000
    step: 50
  Button
    id: findCD
    anchors.left: cooldownLabel.right
    anchors.top: parent.top
    margin-top: 140
    margin-left: 5
    tooltip: Calcular cooldown automatico?
    text: !
    color: #ffca70
    size: 20 20
  Label
    id: distanceLabel
    anchors.left: cooldown.right
    anchors.top: parent.top
    margin-top: 170
    margin-left: 5
    text: Distance
    color: white
  HorizontalScrollBar
    id: distance
    anchors.left: spellList.right
    margin-left: 45
    anchors.top: parent.top
    margin-top: 170
    width: 125
    minimum: 0
    maximum: 10
    step: 1
  Button
    id: insertSpell
    text: Insert Spell
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    size: 74 26
    color: #55ee77
    margin-bottom: 62
    margin-right: 28
  Button
    id: closeButton
    !text: tr('Close')
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    size: 76 26
    margin-bottom: 22
    margin-right: 28
]], g_ui.getRootWidget())
comboInterface:hide();

-- Cria��o do �cone do combo com item visual
local comboIconWidget = addIcon("ComboIcon", {
    item = 3570,           -- ID do item (voc� pode alterar)
    moveable = true,
    switchable = false,    -- Desativa o switch padr�o para evitar o "ON"/"OFF"
}, function(widget)
    -- Alterna o estado
    storage['iconScripts'].comboMacro = not storage['iconScripts'].comboMacro
    
    -- Atualiza a apar�ncia baseada no estado
    updateComboIconAppearance(widget)
    
    -- Mant�m sincronia com outros elementos
    if comboIcon and comboIcon.title then
        comboIcon.title:setOn(storage['iconScripts'].comboMacro)
    end
    
    -- Salva as configura��es
    scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles)
end)

-- Fun��o para atualizar a apar�ncia do �cone
function updateComboIconAppearance(widget)
    local isActive = storage['iconScripts'].comboMacro
    widget:setColor(isActive and "#00FF00" or "#FF0000")
    
    -- Texto colorido din�mico
    if isActive then
        widget.text:setColoredText({"Combo","green"})
    else
        widget.text:setColoredText({"Combo","red"})
    end
    
    -- Voc� pode adicionar aqui outras altera��es visuais
end

-- Configura��o inicial
storage['iconScripts'].comboMacro = storage['iconScripts'].comboMacro
updateComboIconAppearance(comboIconWidget)


--comboIcon.title:setOn(isOn.comboMacro);
--comboIcon.title.onClick = function(widget)
    --isOn.comboMacro = not isOn.comboMacro;
    --widget:setOn(isOn.comboMacro);
    --if (not comboIcon.title:isOn()) then return; end




----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

fugaIcon = createLoaderWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: FUGAS
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded

  CheckBox
    id: showInfos
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: title.bottom
    margin-top: 3
    text: Show Info
]])

fugaInterface = createLoaderWidget([[
MainWindow
  text: Fugas Panel
  anchors.centerIn: parent
  font: sans-bold-16px
  size: 560 340
  padding: 0
  TextList
    id: spellList
    anchors.left: parent.left
    anchors.top: parent.top
    padding: 1
    size: 240 215
    vertical-scrollbar: spellListScrollBar
    margin-top: 36
    margin-left: 18
  VerticalScrollBar
    id: spellListScrollBar
    anchors.top: spellList.top
    anchors.bottom: spellList.bottom
    anchors.right: spellList.right
    step: 14
    pixels-scroll: true
  Button
    id: moveUp
    anchors.bottom: parent.bottom
    text: Move Up
    anchors.left: spellList.right
    margin-left: 16
    margin-bottom: 62
    size: 68 26
  Button
    id: moveDown
    anchors.bottom: parent.bottom
    text: Move Down
    anchors.left: moveUp.right
    margin-left: 4
    margin-bottom: 62
    size: 74 26
  VerticalSeparator
    id: sep2
    anchors.top: parent.top
    anchors.bottom: closeButton.top
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 5
    margin-left: -12
    margin-top: 36
  HorizontalSeparator
    id: separator
    anchors.right: parent.right
    anchors.left: parent.left
    anchors.bottom: closeButton.top
    margin-bottom: 5
    margin-left: 15
    margin-right: 15
  Label
    id: castSpellLabel
    anchors.left: castSpell.right
    anchors.top: parent.top
    text: Cast Spell
    margin-left: 5
    color: white
    margin-top: 42
  TextEdit
    id: castSpell
    anchors.left: spellList.right
    anchors.top: parent.top
    margin-left: 40
    width: 125
    margin-top: 39
  Label
    id: orangeSpellLabel
    anchors.left: orangeSpell.right
    anchors.top: parent.top
    text: Msg Laranja
    margin-left: 5
    color: white
    margin-top: 72
  TextEdit
    id: orangeSpell
    anchors.left: spellList.right
    anchors.top: parent.top
    margin-left: 40
    width: 125
    margin-top: 69
  CheckBox
    id: sameSpell
    anchors.left: orangeSpellLabel.right
    anchors.top: parent.top
    margin-left: 3
    tooltip: Orange Spell = Cast Spell?
    margin-top: 72
  Label
    id: onScreenLabel
    anchors.left: orangeSpell.right
    anchors.top: parent.top
    text: Nome na Tela
    margin-left: 5
    color: white
    margin-top: 102
  TextEdit
    id: onScreen
    anchors.left: spellList.right
    anchors.top: parent.top
    margin-left: 40
    width: 125
    margin-top: 99
  Label
    id: hppercentLabel
    anchors.left: hppercent.right
    anchors.top: parent.top
    margin-left: 10
    text: HP Percent
    color: white
    margin-top: 131
  HorizontalScrollBar
    id: hppercent
    anchors.left: spellList.right
    margin-left: 40
    anchors.top: parent.top
    width: 125
    minimum: 0
    maximum: 100
    step: 1
    margin-top: 131
  Label
    id: cooldownTotalLabel
    anchors.left: hppercent.right
    anchors.top: parent.top
    margin-left: 10
    text: CD Total
    color: white
    margin-top: 161
  HorizontalScrollBar
    id: cooldownTotal
    anchors.left: spellList.right
    margin-left: 40
    anchors.top: parent.top
    width: 125
    minimum: 0
    maximum: 180
    step: 1
    margin-top: 161
  Label
    id: cooldownActiveLabel
    anchors.left: hppercent.right
    anchors.top: parent.top
    margin-left: 10
    text: CD Ativo
    color: white
    margin-top: 191
  HorizontalScrollBar
    id: cooldownActive
    anchors.left: spellList.right
    margin-left: 40
    anchors.top: parent.top
    width: 125
    minimum: 0
    maximum: 180
    step: 1
    margin-top: 191
  CheckBox
    id: reviveOption
    anchors.bottom: parent.bottom
    tooltip: Fuga de Reviver [ex: izanagi]
    anchors.left: spellList.right
    margin-left: 40
    margin-bottom: 100
  CheckBox
    id: lifesOption
    anchors.bottom: parent.bottom
    anchors.left: reviveOption.right
    margin-left: 5
    tooltip: Fuga de Vidas [ex: Jiongu no Jutsu]
    margin-bottom: 100
  CheckBox
    id: multipleOption
    anchors.bottom: parent.bottom
    anchors.left: lifesOption.right
    margin-left: 5
    tooltip: Fuga de Diversos Scapes [ex: Bangata Karasu]
    margin-bottom: 100
  SpinBox
    id: lifesValue
    anchors.bottom: parent.bottom
    anchors.left: lifesOption.right
    margin-left: 5
    size: 27 20
    minimum: 0
    maximum: 10
    step: 1
    editable: true
    focusable: true
    margin-bottom: 100
  Button
    id: insertSpell
    text: Insert Spell
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-bottom: 62
    margin-right: 28
    size: 74 26
    color: #55ee77
  Button
    id: closeButton
    !text: tr('Close')
    color: red
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-bottom: 22
    margin-right: 28
    size: 76 26
]], g_ui.getRootWidget())
fugaInterface:hide();

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------


keyInterface = createLoaderWidget([[
MainWindow
  text: Manual Keys
  size: 410 400
  font: sans-bold-16px
  TextList
    id: spellList
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.top
    padding: 1
    size: 350 215
    margin-top: 11
    vertical-scrollbar: spellListScrollBar
  Label
    id: castSpellLabel
    anchors.right: parent.right
    anchors.bottom: castSpell.top
    text: Spell Name
    margin-bottom: 5
    margin-right: 85
  TextEdit
    id: castSpell
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-bottom: 60
    margin-right: 14
    width: 210
  Label
    id: keyLabel
    anchors.left: parent.left
    anchors.bottom: castSpell.top
    text: Key
    margin-bottom: 5
    margin-left: 15
  TextEdit
    id: key
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-bottom: 60
    margin-left: 14
    width: 70
    editable: false
  VerticalScrollBar
    id: spellListScrollBar
    anchors.top: spellList.top
    anchors.bottom: spellList.bottom
    anchors.right: spellList.right
    step: 14
    pixels-scroll: true
  Button
    id: insertKey
    text: Insert Key
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-right: 5
    margin-bottom: 5
    size: 90 26
    color: #55ee77
  HorizontalSeparator
    id: separator
    anchors.right: parent.right
    anchors.left: parent.left
    anchors.bottom: closeButton.top
    margin-bottom: 5
  Button
    id: closeButton
    !text: tr('Close')
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-left: 4
    margin-bottom: 5
    size: 76 26
]], g_ui.getRootWidget())
keyInterface:hide();

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

comboIcon.title:setOn(isOn.comboMacro);
comboIcon.title.onClick = function(widget)
    isOn.comboMacro = not isOn.comboMacro;
    widget:setOn(isOn.comboMacro);
    scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
end

comboIcon.onMouseRelease = function (widget, mousePos, mouseButton)
  if mouseButton == 2 then 
        comboInterface:show();
        comboInterface:raise();
        comboInterface:focus();
    else
        comboInterface:hide();
        scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
    end
end

comboInterface.closeButton.onClick = function(widget)
    comboInterface:hide();
    scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

comboInterface.cooldown:setText('0ms')
comboInterface.cooldown.onValueChange = function(widget, value)
    if value >= 1000 then
        widget:setText(value/1000 .. 's')
    else
        widget:setText(value .. 'ms')
    end
end

comboInterface.distance:setText('0')
comboInterface.distance.onValueChange = function(widget, value)
    widget:setText(value)
end


comboInterface.sameSpell:setChecked(true);
comboInterface.orangeSpell:setEnabled(false);
comboInterface.sameSpell.onCheckChange = function(widget, checked)
    if checked then
        comboInterface.orangeSpell:setEnabled(false)
    else
        comboInterface.orangeSpell:setEnabled(true)
        comboInterface.orangeSpell:setText(comboInterface.castSpell:getText())
    end
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function refreshComboList(list, table)
    if table then
        for i, child in pairs(list.spellList:getChildren()) do
            child:destroy();
        end
        for _, widget in pairs(comboSpellsWidget) do
            widget:destroy()
        end
        for index, entry in ipairs(table) do
            local label = createLoaderWidget(spellEntry, list.spellList)
            local newWidget = createLoaderWidget(widgetConfig, g_ui.getRootWidget())
            newWidget:setText(firstLetterUpper(entry.spellCast))
            attachSpellWidgetCallbacks(newWidget, entry.index, storageProfiles.comboSpells)
            if not entry.widgetPos then
                entry.widgetPos = {x = 0, y = 50}
            end
            newWidget:setPosition(entry.widgetPos)
            comboSpellsWidget[entry.index] = newWidget;
            comboSpellsWidget[entry.index] = newWidget;
            label.onDoubleClick = function(widget)
                local spellTable = entry;
                list.castSpell:setText(spellTable.spellCast);
                list.orangeSpell:setText(spellTable.orangeSpell);
                list.onScreen:setText(spellTable.onScreen);
                list.cooldown:setValue(spellTable.cooldown);
                list.distance:setValue(spellTable.distance);
                for i, v in ipairs(storageProfiles.comboSpells) do
                    if v == entry then
                        removeTable(storageProfiles.comboSpells, i)
                    end
                end
                scriptFuncs.reindexTable(table);
                newWidget:destroy();
                label:destroy();
            end
            label.enabled:setChecked(entry.enabled);
            label.enabled:setTooltip(not entry.enabled and 'Enable Spell' or 'Disable Spell');
            label.enabled.onClick = function(widget)
                entry.enabled = not entry.enabled;
                label.enabled:setChecked(entry.enabled);
                label.enabled:setTooltip(not entry.enabled and 'Enable Spell' or 'Disable Spell');
                scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
            end
            label.showTimespell:setChecked(entry.enableTimeSpell)
            label.showTimespell:setTooltip(not entry.enableTimeSpell and 'Enable Time Spell' or 'Disable Time Spell');
            label.showTimespell.onClick = function(widget)
                entry.enableTimeSpell = not entry.enableTimeSpell;
                label.showTimespell:setChecked(entry.enableTimeSpell);
                label.showTimespell:setTooltip(not entry.enableTimeSpell and 'Enable Time Spell' or 'Disable Time Spell');
                if entry.enableTimeSpell then
                    newWidget:show();
                else
                    newWidget:hide();
                end
                scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
            end
            if entry.enableTimeSpell then
                newWidget:show();
            else
                newWidget:hide();
            end
            label.remove.onClick = function(widget)
                for i, v in ipairs(storageProfiles.comboSpells) do
                    if v == entry then
                        removeTable(storageProfiles.comboSpells, i)
                    end
                end
                scriptFuncs.reindexTable(table);
                newWidget:destroy();
                label:destroy();
            end
            label.onClick = function(widget)
                comboInterface.moveDown:show();
                comboInterface.moveUp:show();
            end
            label.textToSet:setText(firstLetterUpper(entry.spellCast));
	    label.textToSet:setColor("white")
	    label.textToSet:setFont("verdana-11px-rounded")
            label:setTooltip('Orange Message: ' .. entry.orangeSpell .. ' | On Screen: ' .. entry.onScreen .. ' | Cooldown: ' .. entry.cooldown/1000 .. 's | Distance: ' .. entry.distance)
        end
    end
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

comboInterface.insertSpell.onClick = function(widget)
  local spellName = comboInterface.castSpell:getText():trim():lower();
  local orangeMsg = comboInterface.orangeSpell:getText():trim():lower();
  local onScreen = comboInterface.onScreen:getText();
  orangeMsg = (orangeMsg:len() == 0) and spellName or orangeMsg;
  local cooldown = comboInterface.cooldown:getValue();
  local distance = comboInterface.distance:getValue();
  if (not spellName or spellName:len() == 0) then
      return warn('Invalid Spell Name.');
  end
  if (not comboInterface.sameSpell:isChecked() and comboInterface.orangeSpell:getText():len() == 0) then
      return warn('Invalid Orange Spell.')
  end
  if (not onScreen or onScreen:len() == 0) then
      return warn('Invalid Text On Screen')
  end
  if (cooldown == 0) then
      return warn('Invalid Cooldown.')
  end
  if (distance == 0) then
      return warn('Invalid Distance')
  end
  local newSpell = {
      index = #storageProfiles.comboSpells + 1,
      spellCast = spellName,
      onScreen = onScreen,
      orangeSpell = orangeMsg,
      cooldown = cooldown,
      distance = distance,
      enableTimeSpell = true,
      enabled = true
  }
  table.insert(storageProfiles.comboSpells, newSpell)
  scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles)
  refreshComboList(comboInterface, storageProfiles.comboSpells)
  comboInterface.castSpell:clearText();
  comboInterface.orangeSpell:clearText();
  comboInterface.onScreen:clearText();
  comboInterface.sameSpell:setChecked(true);
  comboInterface.orangeSpell:setEnabled(false);
  comboInterface.cooldown:setValue(0);
  comboInterface.distance:setValue(0);
end

refreshComboList(comboInterface, storageProfiles.comboSpells);
-- Sincroniza estado persistido e botoes nativos apos uma edicao do Lab.
local function comboLabReleaseNativeCombo()
  storage['iconScripts'].comboMacro=false
  if comboIcon and comboIcon.title and type(comboIcon.title.setOn)=='function' then
    pcall(comboIcon.title.setOn,comboIcon.title,false)
  end
  if comboIconWidget and type(updateComboIconAppearance)=='function' then
    pcall(updateComboIconAppearance,comboIconWidget)
  end
  return storage['iconScripts'].comboMacro==false
end
-- Explicit configuration-only API; native save has no return contract.
do
 local path=STORAGE_DIRECTORY
 local function copy(v) return json.decode(json.encode(v)) end
 local function safe()
  return STORAGE_DIRECTORY==path and storage['iconScripts'].comboMacro==false
      and not testSpell and not detectOrangeSpell
 end
 ComboLabNativeConfiguration={path=path,safe=safe,
  scope=function() return {character=player:getName(),world=g_game.getWorldName(),config=modules.game_bot.contentsPanel.config:getCurrentOption().text,clientVersion=g_game.getClientVersion()} end,
  read=function() return copy(storageProfiles) end,
  write=function(value)
   if not safe() then return false end
   storageProfiles=copy(value)
   if ComboLabAppliedCombo then ComboLabAppliedCombo.invalidate('configuration_write') end
   comboLabReleaseNativeCombo()
   scriptFuncs.saveProfile(path,storageProfiles)
   local disk=json.decode(g_resources.readFileContents(path))
   local function eq(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~='table' then return a==b end
    for k,v in pairs(a) do if not eq(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
   end
   return eq(disk,storageProfiles)
  end,
  refresh=function()
   if not safe() then return false end
   local rows=copy(storageProfiles.comboSpells)
   refreshComboList(comboInterface,storageProfiles.comboSpells)
   for i,row in ipairs(storageProfiles.comboSpells) do row.widgetPos=rows[i].widgetPos end
   return true
  end}
end


----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

comboInterface.moveUp.onClick = function()
  local action = comboInterface.spellList:getFocusedChild();
  if (not action) then return; end
  local index = comboInterface.spellList:getChildIndex(action);
  if (index < 2) then return; end
  comboInterface.spellList:moveChildToIndex(action, index - 1);
  comboInterface.spellList:ensureChildVisible(action);
  storageProfiles.comboSpells[index].index = index - 1;
  storageProfiles.comboSpells[index - 1].index = index;
  table.sort(storageProfiles.comboSpells, function(a,b) return a.index < b.index end)
  scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
end

comboInterface.moveDown.onClick = function()
  local action = comboInterface.spellList:getFocusedChild()
  if not action then return end
  local index = comboInterface.spellList:getChildIndex(action)
  if index >= comboInterface.spellList:getChildCount() then return end
  comboInterface.spellList:moveChildToIndex(action, index + 1);
  comboInterface.spellList:ensureChildVisible(action);
  storageProfiles.comboSpells[index].index = index + 1;
  storageProfiles.comboSpells[index + 1].index = index;
  table.sort(storageProfiles.comboSpells, function(a,b) return a.index < b.index end)
  scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

comboInterface.findCD.onClick = function(widget)
    detectOrangeSpell, testSpell = true, true;
    spellTime = {0, ''}
end

macro(100, function()
    if testSpell then
        say(comboInterface.castSpell:getText())
    end
end);

onTalk(function(name, level, mode, text, channelId, pos)
    if ComboLabRuntime and ComboLabRuntime.editing then return end
    if not detectOrangeSpell then return; end
    if player:getName() ~= name then return; end

    local verifying = comboInterface.orangeSpell:getText():len() > 0 and comboInterface.orangeSpell:getText():lower():trim() or comboInterface.castSpell:getText():lower():trim();

    if text:lower():trim() == verifying then
        if spellTime[2] == verifying then
            comboInterface.cooldown:setValue(now - spellTime[1]);
            spellTime = {now, verifying}
            detectOrangeSpell = false;
            testSpell = false;
        else
            spellTime = {now, verifying}
        end
    end
end);

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

macro(100, function()
    if not (comboSpellsWidget or storageProfiles.comboSpells) then return; end
    for index, spellConfig in ipairs(storageProfiles.comboSpells) do
        local widget = comboSpellsWidget[spellConfig.index];
        if widget then
            if (not spellConfig.cooldownSpells or spellConfig.cooldownSpells < now) then
                widget:setColor('green')
                widget:setText(firstLetterUpper(spellConfig.onScreen) .. ' |  0s')
            else
                widget:setColor('red')
                widget:setText(firstLetterUpper(spellConfig.onScreen) .. ' | ' .. formatRemainingTime(spellConfig.cooldownSpells))
            end
        end
    end
end);

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

fugaIcon.title:setOn(isOn.fugaMacro);
fugaIcon.title.onClick = function(widget)
    isOn.fugaMacro = not isOn.fugaMacro;
    widget:setOn(isOn.fugaMacro);
    scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
end

fugaIcon.onMouseRelease = function (widget, mousePos, mouseButton)
  if mouseButton == 2 then 
        fugaInterface:show();
        fugaInterface:raise();
        fugaInterface:focus();
    else
        fugaInterface:hide();
        scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
    end
end

fugaInterface.closeButton.onClick = function(widget)
    fugaInterface:hide();
    scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

fugaInterface.hppercent:setText('0%')
fugaInterface.hppercent.onValueChange = function(widget, value)
    widget:setText(value .. '%')
end

fugaInterface.cooldownTotal:setText('0s')
fugaInterface.cooldownTotal.onValueChange = function(widget, value)
    local formattedTime = formatTime(value)
    widget:setText(value .. 's')
    --widget:setText(formattedTime)
end

fugaInterface.cooldownActive:setText('0s')
fugaInterface.cooldownActive.onValueChange = function(widget, value)
    local formattedTime = formatTime(value)
    widget:setText(value .. 's')
    --widget:setText(formattedTime)
end


fugaIcon.showInfos:setChecked(isOn.showInfos)
fugaIcon.showInfos.onClick = function(widget)
    isOn.showInfos = not isOn.showInfos
    widget:setChecked(isOn.showInfos)
end

fugaInterface.sameSpell:setChecked(true);
fugaInterface.orangeSpell:setEnabled(false);
fugaInterface.sameSpell.onCheckChange = function(widget, checked)
    if checked then
        fugaInterface.orangeSpell:setEnabled(false)
    else
        fugaInterface.orangeSpell:setEnabled(true)
        fugaInterface.orangeSpell:setText(fugaInterface.castSpell:getText())
    end
end

-- Explicit tooltips also work when this panel is built from inline OTUI.
fugaInterface.reviveOption:setTooltip('Reviver: fuga de ressurreicao (ex.: Izanagi). Inicia o cooldown na primeira confirmacao da magia.')
fugaInterface.lifesOption:setTooltip('Vidas: numero de mortes/renascimentos suportados durante a fuga ativa (ex.: Jiongu). Defina de 1 a 10.')
fugaInterface.multipleOption:setTooltip('Multiplas fugas: 3 usos por ciclo (ex.: Bangata Karasu). O cooldown total inicia no terceiro uso. Incompativel com Vidas.')
fugaInterface.lifesValue:setTooltip('Quantidade de vidas: cada mensagem de morreu e renasceu consome uma vida enquanto a fuga esta ativa.')
fugaInterface.lifesValue:hide();
fugaInterface.lifesOption.onCheckChange = function(self, checked)
    if checked then
        fugaInterface.multipleOption:setChecked(false);
        fugaInterface.multipleOption:hide();
        fugaInterface.lifesValue:show();
    else
        fugaInterface.multipleOption:show();
        fugaInterface.lifesValue:hide();
    end
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------


function refreshFugaList(list, table)
    if table then
        for i, child in pairs(list.spellList:getChildren()) do
            child:destroy();
        end
        for _, widget in pairs(fugaSpellsWidgets) do
            widget:destroy();
        end
        for index, entry in ipairs(table) do
            local label = createLoaderWidget(spellEntry, list.spellList)
            local newWidget = createLoaderWidget(widgetConfig, g_ui.getRootWidget())
            newWidget:setText(firstLetterUpper(entry.spellCast))
            attachSpellWidgetCallbacks(newWidget, entry.index, storageProfiles.fugaSpells)
  
            if not entry.widgetPos then
                entry.widgetPos = {x = 0, y = 50}
            end
            if entry.enableTimeSpell then
              newWidget:show();
            else
              newWidget:hide();
            end
            newWidget:setPosition(entry.widgetPos)
            fugaSpellsWidgets[entry.index] = newWidget;
            label.onDoubleClick = function(widget)
                local spellTable = entry;
                list.castSpell:setText(spellTable.spellCast);
                list.orangeSpell:setText(spellTable.orangeSpell);
                list.onScreen:setText(spellTable.onScreen);
                list.hppercent:setValue(spellTable.selfHealth);
                list.cooldownTotal:setValue(spellTable.cooldownTotal);
                list.cooldownActive:setValue(spellTable.cooldownActive);
                for i, v in ipairs(storageProfiles.fugaSpells) do
                    if v == entry then
                        removeTable(storageProfiles.fugaSpells, i)
                    end
                end
                scriptFuncs.reindexTable(table);
                newWidget:destroy();
                label:destroy();
            end
            label.enabled:setChecked(entry.enabled);
            label.enabled:setTooltip(not entry.enabled and 'Enable Spell' or 'Disable Spell');
            label.enabled.onClick = function(widget)
                entry.enabled = not entry.enabled;
                label.enabled:setChecked(entry.enabled);
                label.enabled:setTooltip(not entry.enabled and 'Enable Spell' or 'Disable Spell');
                scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
            end
            label.showTimespell:setChecked(entry.enableTimeSpell)
            label.showTimespell:setTooltip(not entry.enableTimeSpell and 'Enable Time Spell' or 'Disable Time Spell');
            label.showTimespell.onClick = function(widget)
                entry.enableTimeSpell = not entry.enableTimeSpell;
                label.showTimespell:setChecked(entry.enableTimeSpell);
                label.showTimespell:setTooltip(not entry.enableTimeSpell and 'Enable Time Spell' or 'Disable Time Spell');
                if entry.enableTimeSpell then
                    newWidget:show();
                else
                    newWidget:hide();
                end
                scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
            end
            label.remove.onClick = function(widget)
                for i, v in ipairs(storageProfiles.fugaSpells) do
                    if v == entry then
                        removeTable(storageProfiles.fugaSpells, i)
                    end
                end
                scriptFuncs.reindexTable(table);
                newWidget:destroy();
                label:destroy();
            end
            label.onClick = function(widget)
                fugaInterface.moveDown:show();
                fugaInterface.moveUp:show();
            end
            label.textToSet:setText(firstLetterUpper(entry.spellCast));
	    label.textToSet:setColor("white")
	    label.textToSet:setFont("verdana-11px-rounded")
            label:setTooltip('Orange Message: ' .. entry.orangeSpell .. ' | On Screen: ' .. entry.onScreen .. ' | Total Cooldown: ' .. entry.cooldownTotal.. 's | Active Cooldown: ' .. entry.cooldownActive .. 's | Hppercent: ' .. entry.selfHealth)
        end
    end
  end
  
----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

fugaInterface.moveUp.onClick = function()
  local action = fugaInterface.spellList:getFocusedChild();
  if (not action) then return; end
  local index = fugaInterface.spellList:getChildIndex(action);
  if (index < 2) then return; end
  fugaInterface.spellList:moveChildToIndex(action, index - 1);
  fugaInterface.spellList:ensureChildVisible(action);
  storageProfiles.fugaSpells[index].index = index - 1;
  storageProfiles.fugaSpells[index - 1].index = index;
  table.sort(storageProfiles.fugaSpells, function(a,b) return a.index < b.index end)
  scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
end

fugaInterface.moveDown.onClick = function()
  local action = fugaInterface.spellList:getFocusedChild()
  if not action then return; end
  local index = fugaInterface.spellList:getChildIndex(action)
  if index >= fugaInterface.spellList:getChildCount() then return end
  fugaInterface.spellList:moveChildToIndex(action, index + 1);
  fugaInterface.spellList:ensureChildVisible(action);
  storageProfiles.fugaSpells[index].index = index + 1;
  storageProfiles.fugaSpells[index + 1].index = index;
  table.sort(storageProfiles.fugaSpells, function(a,b) return a.index < b.index end)
  scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

fugaInterface.insertSpell.onClick = function(widget)
    local spellName = fugaInterface.castSpell:getText():trim():lower();
    local orangeMsg = fugaInterface.orangeSpell:getText():trim():lower();
    local onScreen = fugaInterface.onScreen:getText();
    orangeMsg = (orangeMsg:len() == 0) and spellName or orangeMsg;
    local hppercent = fugaInterface.hppercent:getValue();
    local cooldownTotal = fugaInterface.cooldownTotal:getValue();
    local cooldownActive = fugaInterface.cooldownActive:getValue();
    
    if spellName:len() == 0 then
        return warn('Invalid Spell Name.');
    end
    if not fugaInterface.sameSpell:isChecked() and orangeMsg:len() == 0 then
        return warn('Invalid Orange Spell.')
    end
    if onScreen:len() == 0 then
        return warn('Invalid Text On Screen')
    end
    if hppercent == 0 then
        return warn('Invalid Hppercent.')
    end
    if cooldownTotal == 0 then
        return warn('Invalid Cooldown Total.')
    end
  
    local spellConfig = {
        index = #storageProfiles.fugaSpells + 1,
        spellCast = spellName,
        orangeSpell = orangeMsg,
        onScreen = onScreen,
        selfHealth = hppercent,
        cooldownActive = cooldownActive,
        cooldownTotal = cooldownTotal,
        enableTimeSpell = true,
        enabled = true
    }
  
    if fugaInterface.lifesOption:isChecked() then
        spellConfig.lifes = 0;
        spellConfig.enableLifes = true;
        if fugaInterface.lifesValue:getValue() == 0 then
          return warn('Invalid Life Value.')
        end
        spellConfig.amountLifes = fugaInterface.lifesValue:getValue();
    end
    if fugaInterface.reviveOption:isChecked() then
        spellConfig.enableRevive = true;
        spellConfig.alreadyChecked = false;
    end
    if fugaInterface.multipleOption:isChecked() and not fugaInterface.lifesOption:isChecked() then
        spellConfig.enableMultiple = true; 
        spellConfig.count = 3;
    end
    table.insert(storageProfiles.fugaSpells, spellConfig)
    refreshFugaList(fugaInterface, storageProfiles.fugaSpells)
    scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles)
  
    fugaInterface.castSpell:clearText()
    fugaInterface.orangeSpell:clearText()
    fugaInterface.onScreen:clearText()
    fugaInterface.cooldownTotal:setValue(0)
    fugaInterface.cooldownActive:setValue(0)
    fugaInterface.hppercent:setValue(0)
    fugaInterface.reviveOption:setChecked(false);
    fugaInterface.lifesOption:setChecked(false);
    fugaInterface.multipleOption:setChecked(false);
    fugaInterface.multipleOption:show();
    fugaInterface.lifesValue:hide();
  end
  
  refreshFugaList(fugaInterface, storageProfiles.fugaSpells);

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

storage.widgetPos = storage.widgetPos or {};
informationWidget = {};

local widgetNames = {
  'showText',
}

for i, widgetName in ipairs(widgetNames) do
    informationWidget[widgetName] = createLoaderWidget(widgetConfig, g_ui.getRootWidget())
end

local function attachSpellWidgetCallbacks(key)
  informationWidget[key].onDragEnter = function(widget, mousePos)
      if not ctrlDown() then
        return false
      end
      widget:breakAnchors()
      widget.movingReference = { x = mousePos.x - widget:getX(), y = mousePos.y - widget:getY() }
      return true
  end

  informationWidget[key].onDragMove = function(widget, mousePos, moved)
      local parentRect = widget:getParent():getRect()
      local x = math.min(math.max(parentRect.x, mousePos.x - widget.movingReference.x), parentRect.x + parentRect.width - widget:getWidth())
      local y = math.min(math.max(parentRect.y - widget:getParent():getMarginTop(), mousePos.y - widget.movingReference.y), parentRect.y + parentRect.height - widget:getHeight())        
      widget:move(x, y)
      return true
  end

  informationWidget[key].onDragLeave = function(widget, pos)
    storage.widgetPos[key] = {}
    storage.widgetPos[key].x = widget:getX();
    storage.widgetPos[key].y = widget:getY();
    return true
  end
end

for key, value in pairs(informationWidget) do
  attachSpellWidgetCallbacks(key)
  informationWidget[key]:setPosition(
      storage.widgetPos[key] or {0, 50}
  )
end

local toShow = informationWidget['showText'];

-- situacao das fugas em palavras: segue a mesma regra do macro de fuga
local function fugaStatus()
  if not fugaIcon.title:isOn() then return "Fugas desligadas" end
  local active, nextOne, waiting = nil, nil, nil
  for _, value in ipairs(storageProfiles.fugaSpells) do
    if value.enabled and value.selfHealth and (not MadaraAllows or MadaraAllows(value.spellCast)) then
      local name = tostring(value.onScreen or value.spellCast or "?")
      if value.onScreen then name = firstLetterUpper(value.onScreen) end
      if value.activeCooldown and value.activeCooldown >= now then
        active = active or { name = name, left = value.activeCooldown - now }
      elseif not value.totalCooldown or value.totalCooldown <= now then
        local percent = calculatePercentage(value.selfHealth)
        if not nextOne or percent > nextOne.percent then nextOne = { name = name, percent = percent } end
      elseif not waiting or value.totalCooldown - now < waiting.left then
        waiting = { name = name, left = value.totalCooldown - now }
      end
    end
  end
  if active then return "Fuga ativa: " .. active.name .. " (" .. math.ceil(active.left / 1000) .. "s)" end
  if nextOne then return "Proxima fuga: " .. nextOne.name .. " com " .. nextOne.percent .. "% de vida" end
  if waiting then return "Fugas em recarga: " .. waiting.name .. " volta em " .. math.ceil(waiting.left / 1000) .. "s" end
  return nil
end

macro(math.max(500, storage.scrollBars1.macroDelay or 500), function()   -- so texto: 500 ms no minimo
  if isOn.showInfos then
      local text = 'Inimigos: ' .. getPlayersAttack(false)
      local status = fugaStatus()
      if status then text = text .. ' | ' .. status end
      toShow:show()
      toShow:setText(text)
  else
      toShow:hide();
  end
end); 

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
macro(100, function()
    if not (fugaSpellsWidgets and storageProfiles.fugaSpells) then return; end
    
    for index, spellConfig in ipairs(storageProfiles.fugaSpells) do
        local widget = fugaSpellsWidgets[spellConfig.index];
        if widget then
            local textToSet = firstLetterUpper(spellConfig.onScreen)
            local color = 'green'
            if spellConfig.activeCooldown and spellConfig.activeCooldown > now then
                textToSet = textToSet .. ': ' .. formatRemainingTime(spellConfig.activeCooldown)
                color = '#00FFFF'
                if spellConfig.enableLifes and spellConfig.lifes == 0 then
                    spellConfig.activeCooldown = nil;
                end
            elseif spellConfig.totalCooldown and spellConfig.totalCooldown > now then
                textToSet = textToSet .. ': ' .. formatRemainingTime(spellConfig.totalCooldown)
                color = '#ff007b'
            else
                textToSet = textToSet .. ': 0s'
                if spellConfig.enableMultiple and spellConfig.canReset then
                    spellConfig.count = spellConfig.amountMultiple or 3;
                    spellConfig.canReset = false;
                end
                if spellConfig.enableLifes then
                    spellConfig.lifes = 0;
                end
                if spellConfig.enableRevive then
                    spellConfig.alreadyChecked = false;
                end
            end
            if spellConfig.enableMultiple and spellConfig.count > 0 then
                textToSet = '' .. spellConfig.count .. ' | ' .. textToSet
            end
            if spellConfig.enableLifes and spellConfig.lifes > 0 then
                textToSet = '' .. spellConfig.lifes .. ' | ' .. textToSet
            end
            widget:setText(textToSet)
            widget:setColor(color)
        end
    end
end);



----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

keyIcon.title:setOn(isOn.keyMacro);
keyIcon.title.onClick = function(widget)
    isOn.keyMacro = not isOn.keyMacro;
    widget:setOn(isOn.keyMacro);
    scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
end

keyIcon.onMouseRelease = function (widget, mousePos, mouseButton)
  if mouseButton == 2 then 
        keyInterface:show();
        keyInterface:raise();
        keyInterface:focus();
    else
        keyInterface:hide();
        scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
    end
end

keyInterface.closeButton.onClick = function(widget)
    keyInterface:hide();
    scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

keyInterface.key.onHoverChange = function(widget, hovered)
  if hovered then
      x = true;
      onKeyPress(function(key)
          if not x then return; end
          widget:setText(key)
      end)
  else
      x = false;
  end
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function refreshKeyList(list, table)
  if table then
      for i, child in pairs(list.spellList:getChildren()) do
          child:destroy();
      end
      for index, entry in ipairs(table) do
          local label = createLoaderWidget(spellEntry, list.spellList)
          label.showTimespell:hide();
          label.onDoubleClick = function(widget)
              local spellTable = entry;
              list.key:setText(spellTable.keyPress);
              list.castSpell:setText(spellTable.spellCast);
              for i, v in ipairs(storageProfiles.keySpells) do
                  if v == entry then
                      removeTable(storageProfiles.keySpells, i)
                  end
              end
              scriptFuncs.reindexTable(table);
              label:destroy();
          end
          label.enabled:setChecked(entry.enabled);
          label.enabled:setTooltip(not entry.enabled and 'Enable Spell' or 'Disable Spell');
          label.enabled.onClick = function(widget)
              entry.enabled = not entry.enabled;
              label.enabled:setChecked(entry.enabled);
              label.enabled:setTooltip(not entry.enabled and 'Enable Spell' or 'Disable Spell');
              scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
          end
          label.remove.onClick = function(widget)
              for i, v in ipairs(storageProfiles.keySpells) do
                  if v == entry then
                      removeTable(storageProfiles.keySpells, i)
                  end
              end
              scriptFuncs.reindexTable(storageProfiles.keySpells);
              label:destroy();
          end
          label.textToSet:setText(firstLetterUpper(entry.spellCast) .. ' | Key: ' .. entry.keyPress);
      end
  end
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

keyInterface.insertKey.onClick = function(widget)
  local keyPressed = keyInterface.key:getText();
  local spellName = keyInterface.castSpell:getText():lower():trim();

  if not keyPressed or keyPressed:len() == 0 then
      return warn('Invalid Key.')
  end
  for _, config in ipairs(storageProfiles.keySpells) do
    if config.keyPress == keyPressed then
      return warn('Key Already Added.')
    end
  end
  table.insert(storageProfiles.keySpells, {
      index = #storageProfiles.keySpells+1,
      spellCast = spellName,
      keyPress = keyPressed,
      enabled = true
  });
  refreshKeyList(keyInterface, storageProfiles.keySpells)
  scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles);
  keyInterface.key:clearText();
  keyInterface.castSpell:clearText();
end

refreshKeyList(keyInterface, storageProfiles.keySpells);


-- Persistent combo owns dispatch even if its module is missing/invalid.
local function appliedScope()
 return ComboLabBridge and ComboLabBridge.canonicalScope(ComboLabNativeConfiguration.scope())
end
local appliedNative={
 clock=function() return now end,
 release=comboLabReleaseNativeCombo,
 experimentSelected=function() return ComboLabRuntime and ComboLabRuntime.selected==true or false end,
 send=function(words) say(words);return true end,
 guards=function(spell)
  if not storage['iconScripts'].comboMacro or stopToCast() or isAnySelectedKeyPressed() or (stopCombo and stopCombo>=now) or testSpell or detectOrangeSpell or not g_game.isAttacking() then return nil end
  local target=g_game.getAttackingCreature();if not target or target:getHealthPercent()<=0 then return nil end
  if target:isPlayer() then local emblem=target:getEmblem();if not ((emblem==0 or emblem==3) or (storage.atacarTime and emblem==1)) then return nil end end
  local pp,tp=player:getPosition(),target:getPosition();if not pp or not tp or pp.z~=tp.z then return nil end
  -- Missing observability fails closed, never claims per-spell cost knowledge.
  if type(target.isVisible)~='function' or not target:isVisible() or type(target.canShoot)~='function' or not target:canShoot() then return nil end
  if type(player.getMana)~='function' then return nil end
  local mana=player:getMana();if type(mana)~='number' or mana<=0 then return nil end
  if spell and spell.manaCost~=nil and (type(spell.manaCost)~='number' or mana<spell.manaCost) then return nil end
  local distance=getDistanceBetween(pp,tp);if spell and distance>spell.distance then return nil end
  return {allowed=true,targetId=target:getId(),targetDistance=distance}
 end
}
local appliedLoadAttempted=false
local function appliedHook()
 if storageProfiles.comboLabRotation==nil then return false end
 if not appliedLoadAttempted then
  appliedLoadAttempted=true
  pcall(function()
   if not ComboLabCore then dofile('/combo_lab/core.lua') end
   if not ComboLabBridge then dofile('/combo_lab/combo_bridge.lua') end
   if not ComboLabAppliedCombo then dofile('/combo_lab/applied_combo.lua') end
  end)
 end
 if not ComboLabAppliedCombo then appliedNative.release();return true end
 local ok=pcall(ComboLabAppliedCombo.hook,appliedNative,storageProfiles,appliedScope())
 if not ok then appliedNative.release() end
 return true
end
-- macro combo
macro(100, function()
    -- Native lexical guards; heal and escape macros remain untouched.
    if ComboLabRuntime then
        local ok,owned = pcall(ComboLabRuntime.nativeTick, ComboLabRuntime, {
            allowed=function()
                return storage['iconScripts'].comboMacro == true
                    and not stopToCast() and not isAnySelectedKeyPressed()
                    and not (stopCombo and stopCombo >= now)
                    and not testSpell and not detectOrangeSpell and g_game.isAttacking()
            end,
            experimentAllowed=function()
                return not stopToCast() and not isAnySelectedKeyPressed()
                    and not (stopCombo and stopCombo >= now)
                    and not testSpell and not detectOrangeSpell and g_game.isAttacking()
            end,
            release=comboLabReleaseNativeCombo
        })
        if not ok then pcall(ComboLabRuntime.stop, ComboLabRuntime, 'native_hook_error'); return end
        if owned then
            if storageProfiles.comboLabRotation~=nil then appliedHook() end
            return
        end
    end
    if appliedHook() then return end
    -- Verifica se o combo est� ativado
    if not storage['iconScripts'].comboMacro then return end

    -- Verifica se o jogador est� parado para lan�ar feiti�os ou se alguma tecla de parada est� pressionada
    if stopToCast() or isAnySelectedKeyPressed() or (stopCombo and stopCombo >= now) then return end

    -- Obt�m a posi��o do jogador e a criatura que est� sendo atacada
    local playerPos = player:getPosition()
    local target = g_game.getAttackingCreature()

    -- Verifica se o jogador est� atacando e se o alvo existe
    if not g_game.isAttacking() or not target then return end

    -- Verifica se o alvo � um jogador e se ele pode ser atacado com base no emblema
    if target:isPlayer() then
        local emblem = target:getEmblem()
        if not ((emblem == 0 or emblem == 3) or (storage.atacarTime and emblem == 1)) then
            return -- N�o ataca se o alvo n�o for um time v�lido
        end
    end

    -- Obt�m a posi��o do alvo e calcula a dist�ncia
    local targetPos = target:getPosition()
    if not targetPos then return end
    local targetDistance = getDistanceBetween(playerPos, targetPos)

    -- Itera sobre os feiti�os do combo e lan�a os que est�o dentro da dist�ncia e sem cooldown
    -- Prioridade/condicoes do painel de Combo (zz_Combo.lua); se nao existir ou falhar, segue o laco antigo
    if ComboPriority and ComboPriority.run and ComboPriority.run(targetDistance, target) then return end
    for index, value in ipairs(storageProfiles.comboSpells) do
        if value.enabled and targetDistance <= value.distance then
            if (not value.cooldownSpells or value.cooldownSpells <= now) then
                say(value.spellCast)
            end
        end
    end
end)



-- Configura��o da UI para ativar/desativar o ataque a times
local atacarTimeButton = createLoaderWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: ATACAR TIME
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

storage.atacarTime = storage.atacarTime == true
atacarTimeButton.title:setOn(storage.atacarTime)

atacarTimeButton.title.onClick = function(widget)
    storage.atacarTime = not storage.atacarTime
    widget:setOn(storage.atacarTime)
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

-- macro fuga
local selfPlayer = g_game.getLocalPlayer()

macro(100, function()
    if not fugaIcon.title:isOn() then return end
    if isInPz() then return end

    local selfHealth = selfPlayer:getHealthPercent()

    -- Itera sobre as magias na ordem em que foram configuradas
    for i = 1, #storageProfiles.fugaSpells do
        local value = storageProfiles.fugaSpells[i]
        if value.enabled and selfHealth <= calculatePercentage(value.selfHealth) then
            if (not value.totalCooldown or value.totalCooldown <= now) then
                if not canCastFuga() then
                    stopCombo = now + 350
                    forceSay(value.spellCast)
                    break -- Interrompe o loop ap�s lan�ar a primeira magia v�lida
                end
            end
        end
    end
end)

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

-- macro key
local function manualLiberada()
  return keyIcon.title:isOn() and not modules.game_console:isChatEnabled()
end

-- no instante em que a tecla desce: toques rapidos nao se perdem entre um ciclo e outro
onKeyDown(function(keys)
  if type(keys) ~= 'string' or not manualLiberada() then return end
  local pressed = keys:lower()
  for index, value in ipairs(storageProfiles.keySpells) do
      if value.enabled and tostring(value.keyPress):lower() == pressed then
          ManualPrioridade.usar(value.spellCast)
      end
  end
end)

-- tecla segurada: repete
macro(50, function()
  if not manualLiberada() then return; end
  for index, value in ipairs(storageProfiles.keySpells) do
      if value.enabled and (not ManualKeyAllowed or ManualKeyAllowed(value)) and (keysDown(value.keyPress)) then
          ManualPrioridade.usar(value.spellCast)
      end
  end
end);

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------


onTalk(function(name, level, mode, text, channelId, pos)
    if storageProfiles.comboLabRotation~=nil and name==player:getName() and mode==44 then
        if ComboLabAppliedCombo then
            local ok=pcall(ComboLabAppliedCombo.event,appliedNative,storageProfiles,appliedScope(),name,mode,text)
            if not ok then appliedNative.release() end
        else appliedNative.release() end
    end
    text = text:lower();
    if name ~= player:getName() then return; end
    if text == 'Bijuu Yaiba' then
        yaibaSlow = os.time() + 15
    end
    for index, value in ipairs(CONFIG.regen) do
        if text == value.spell:lower() then
            value.exhaust = now + value.cooldown;
        end
    end
    for index, value in ipairs(CONFIG.pot) do
        if text == value.orangeText:lower() then
            value.exhaust = now + value.cooldown;
        end
    end
    for index, value in ipairs(CONFIG.pot2) do
        if text == value.orangeText:lower() then
            value.exhaust = now + value.cooldown;
        end
    end
    for index, value in ipairs(storageProfiles.comboSpells) do
        if storageProfiles.comboLabRotation==nil and not (ComboLabRuntime and (ComboLabRuntime.editing or ComboLabRuntime.active or ComboLabRuntime.buffWait)) and text == value.orangeSpell then
            value.cooldownSpells = now + value.cooldown;
        end
    end
    for index, value in ipairs(storageProfiles.fugaSpells) do
        if text == value.orangeSpell then
            if value.enableLifes then
                value.activeCooldown = now + (value.cooldownActive * 1000) - 250;
                value.totalCooldown = now + (value.cooldownTotal * 1000) - 250;
                value.lifes = value.amountLifes;
            end
            if value.enableRevive and not value.alreadyChecked then
                value.totalCooldown = now + (value.cooldownTotal * 1000) - 250;
                value.activeCooldown = now + (value.cooldownActive * 1000) - 250;
                value.alreadyChecked = true;
            end
            if value.enableMultiple then
                if value.count > 0 then
                    value.count = value.count - 1
                    value.activeCooldown = now + (value.cooldownActive * 1000) - 250
                    if value.count == 0 then
                        value.totalCooldown = now + (value.cooldownTotal * 1000) - 250
                        value.canReset = true;
                        break;
                    end
                end
            end
            if not (value.enableLifes or value.enableRevive or value.enableMultiple) then
                value.activeCooldown = now + (value.cooldownActive * 1000) - 250;
                value.totalCooldown = now + (value.cooldownTotal * 1000) - 250;
                --warn(text)
                break
            end
        end
    end
end);

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

onTextMessage(function(mode, text)
    for key, value in ipairs(storageProfiles.fugaSpells) do
        if value.enableLifes then
            if text:lower():find('morreu e renasceu') and value.activeCooldown and value.activeCooldown >= now then
                value.lifes = math.max(0, (value.lifes or 0) - 1);
                if value.lifes == 0 then value.activeCooldown = nil; end
            end
        end
    end
end);

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

onPlayerPositionChange(function(newPos, oldPos)
    local izanagiPos = { x = 1214, y = 686, z = 6 };
    for key, value in ipairs(storageProfiles.fugaSpells) do
        if value.enableRevive and value.spellCast == 'izanagi' then
            if newPos.x == izanagiPos.x and newPos.y == izanagiPos.y and newPos.z == izanagiPos.z then
                value.activeCooldown = nil;
                value.alreadyChecked = true;
            end
        end
    end
end);


--------------------------------------------------- REGEN && BIJUUs ------------------------------------

storage.outfitBijuu = {158, 161, 303, 269, 162, 301, 302, 268, 531}
local function inTable(tbl, val)
    for i, v in ipairs(tbl) do
      if v == val then
        return true
      end
    end
    return false
  end

CONFIG = {
    regen = {
        {spell = 'big regeneration', cooldown = 250},
    },
    regenBju = {
        {spell = 'bijuu regeneration', cooldown = 250},
    },
    pot = {
        {id = 107, orangeText = 'i feel better!', cooldown = 500},
    },
    pot2 = {
        {id = 11813, orangeText = 'i feel better!', cooldown = 500},
    }
  }

macro(1, function()
    if inTable(storage.outfitBijuu, player:getOutfit().type) then return; end
    if hppercent() >= 100 then return; end
    for index, value in ipairs(CONFIG.regen) do
        if (not value.exhaust or value.exhaust <= now) then
            say(value.spell)
        end
    end
  end);

macro(1, function()
    --local hppercent = hppercent();
    if isInPz() then return; end
    if inTable(storage.outfitBijuu, player:getOutfit().type) and hppercent() <= 99 then
        say('bijuu regeneration')
        for index, value in ipairs(CONFIG.regenBju) do
            if (not value.exhaust or value.exhaust <= now) then
                say(value.spell)
            end
        end
    end
end)

--------------------- Bijuu Yaiba --------------

os = os or modules.os;
local playerName = player:getName()

OutfitCheck = function()
	return player:getOutfit().type == tonumber(OutfitBijuu)
end

onTalk(function(name, _, _, text)
    if name == player:getName() then
        if text == 'Bijuu Yaiba' then
            yaibaSlow = os.time() + 15
        end
    end
end)

macro(1, function()
    if isInPz() then
        return
    end
    if yaibaSlow and yaibaSlow >= os.time() then return; end
        if inTable(storage.outfitBijuu, player:getOutfit().type) then
        say('bijuu yaiba')
    end
end)

------------------------------------------ BUFF --------------------------------


os = os or modules.os;

local TYPE_BUFF = "Buffs";

local ESPECIAIS_OPTIONS = {TYPE_BUFF};
local DELAYS = {};
-- Resolucao direta dos mesmos paineis, sem criar codigo Lua dinamicamente.
local function findRootPanel(widgetId)
    local root = g_ui and g_ui.getRootWidget and g_ui.getRootWidget()
    if root and type(root.recursiveGetChildById) == 'function' then
        return root:recursiveGetChildById(widgetId)
    end
    return nil
end
battlePanel = findRootPanel('battlePanel')
gameMapPanel = findRootPanel('gameMapPanel')
gameRootPanel = findRootPanel('gameRootPanel')

-- HTTP nao era utilizado por nenhum sistema deste arquivo; alias removido.
local isMobile = clientIsMobile();
local START_POS = {x = 50, y = 50};
local isMainKeyPressed = function()
  if (isMobile) then
    return keyDown("F2");
  else
    return ctrlDown();
  end
end
local TITLE = "By Finndev";
local characterName = g_game.getCharacterName();
local worldName = g_game.getWorldName();

storage.especiaisConfig = storage.especiaisConfig or {};
storage.especiaisConfig[worldName] = storage.especiaisConfig[worldName] or {};
if (storage.especiaisConfig[characterName]) then
  storage.especiaisConfig[worldName][characterName] = storage.especiaisConfig[characterName];
  storage.especiaisConfig[characterName] = nil;
end
storage.especiaisConfig[worldName][characterName] = storage.especiaisConfig[worldName][characterName] or {};

local config = storage.especiaisConfig[worldName][characterName];
if (config.macroActive == nil) then
  config.macroActive = true;
end
config.spells = config.spells or {};

for spell, value in pairs(config.spells) do
  if (not value.index) then
    config.spells[spell] = nil;
  elseif (not value.castSpellName) then
    value.castSpellName = spell;
  end
  if (value.showTimer == nil) then
    value.showTimer = true; -- Mostrar timer por padr�o
  end
end

message = modules.game_bot.message;

info = function(text) return message("info", tostring(text)); end
warn = function(text) return message("warn", tostring(text)); end
warning = warn;
error = function(text) return message("error", tostring(text)); end

function string:ucwords()
    local cases = {" ", ":", ""};
    for index, case in ipairs(cases) do
        cases[case] = true;
        cases[index] = nil;
    end
    local newStr = "";
    
    for i = 1, #self do
        local str = self:sub(i, i):lower():trim();
        local previous = self:sub(i - 1, i - 1);
        if (cases[previous]) then
            str = str:upper();
        end
        newStr = newStr .. str;
    end
    
    return newStr:trim();
end

spellsCaster = createLoaderWidget([[
Panel
  height: 17
  BotSwitch
    id: macro
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: BUFFS
    $on:
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

-- Configura o clique direito para abrir o painel
spellsCaster.macro.onMouseRelease = function(widget, mousePos, mouseButton)
  if mouseButton == 2 then -- Bot�o direito
    spellsCaster.window:show()
    spellsCaster.window:raise()
    spellsCaster.window:focus()
    return true -- Indica que o evento foi tratado
  end
end


spellsCaster.widgets = {};

spellsCaster.canCast = function(entry)
  if (not entry.enabled) then return; end
  if (
    entry.cooldownTime and
    entry.cooldownTime >= os.time() and
    entry.cooldownTime - entry.cooldownTotal <= os.time()
  ) then
    return false;
  end
  
  if (entry.key) then
    if (entry.key ~= 'AUTO') then
      return keyDown(entry.key);
    else
      return true;
    end
  else
    return true;
  end
end

spellsCaster.doCasting = function(type)
  local delay = DELAYS[type];
  if (delay and delay >= now) then return; end
  if (stopCombo and stopCombo >= now) then return; end
  local spells = spellsCaster.spells[type];
  if (#spells == 0) then return; end

  for _, value in ipairs(spells) do
    local entry = config.spells[value.castSpellName];
    if (spellsCaster.canCast(entry)) then
      DELAYS[type] = now + 100;
      return say(entry.spellName);
    end
  end
end

spellsCaster.baseMacro = macro(1, function()
  if (not config.macroActive) then return; end
  if (not spellsCaster.spells) then return; end
  if (isInPz()) then return; end
  for _, type in ipairs(ESPECIAIS_OPTIONS) do
    spellsCaster.doCasting(type);
  end
end)

spellsCaster.visibleMacro = spellsCaster.macro;

function spellsCaster.visibleMacro.onClick(widget)
  config.macroActive = not config.macroActive;
  status = config.macroActive;
  widget:setOn(status);
  spellsCaster.refreshSpells();
end

local status, result = pcall(function() spellsCaster.visibleMacro:setOn(config.macroActive) end);

if (not status) then return reload(); end

-- Combo Lab: pause ONLY this Buffs caster, remember its original ON/OFF state.
-- Its macro callback checks config.macroActive; never touch other macros here.
ComboLabBuffsMain = {
  suspend = function()
    local wasOn = config.macroActive == true
    config.macroActive = false
    pcall(function() spellsCaster.visibleMacro:setOn(false) end)
    if config.macroActive ~= false then return nil, 'main_buffs_pause_failed' end
    return {wasOn=wasOn}
  end,
  resume = function(snapshot)
    if type(snapshot) ~= 'table' or type(snapshot.wasOn) ~= 'boolean' then
      return false, 'invalid_main_buffs_snapshot'
    end
    -- An originally disabled buff remains disabled. Never unconditionally toggle ON.
    config.macroActive = snapshot.wasOn
    pcall(function() spellsCaster.visibleMacro:setOn(snapshot.wasOn) end)
    return config.macroActive == snapshot.wasOn
  end,
  -- Use the same orange-message timestamps already maintained by C_Loader.
  -- Never use dBuffs Alt getSkillLevel(3) as an indicator for this laboratory.
  status = function()
    if config.macroActive ~= false then return nil, 'main_buffs_not_paused' end
    local second = os.time()
    if type(second) ~= 'number' then return nil, 'buff_clock_unavailable' end
    if type(config.spells) ~= 'table' then return nil, 'buff_registry_unavailable' end
    local active, maximum = {}, 0
    for name, entry in pairs(config.spells) do
      if type(entry) == 'table' and type(entry.activeTime) == 'number' and entry.activeTime > second then
        local remaining = entry.activeTime - second
        maximum = math.max(maximum, remaining)
        active[#active + 1] = {name=tostring(name), remainingSeconds=remaining}
      end
    end
    table.sort(active, function(x,y) return x.name < y.name end)
    return {active=#active > 0, activeSpells=active, remainingSeconds=maximum,
      source='C_Loader.config.spells.activeTime', observedAt=second}
  end
}


spellsCaster.destroyWidget = function(key)
  if spellsCaster.widgets[key] then
    spellsCaster.widgets[key]:destroy();
    spellsCaster.widgets[key] = nil;
  end
end

spellsCaster.destroyAllWidgets = function()
  for _, child in ipairs(spellsCaster.window.mainPanel.especiaisList:getChildren()) do
    child:destroy();
  end
  for key, widget in pairs(spellsCaster.widgets) do
    spellsCaster.destroyWidget(key);
  end
end

spellsCaster.widget = [[
UIWidget
  background-color: black
  padding: 0 5
  text-auto-resize: true
]];

spellsCaster.setupWidget = function(key)
  spellsCaster.widgets[key] = createLoaderWidget(spellsCaster.widget, g_ui.getRootWidget());
  local widget = spellsCaster.widgets[key];
  spellsCaster.doRemoveMouseMove(key);
  widget.pressed = false;
  local widgetPos = config.spells[key].pos;
  widget:setPosition(widgetPos or START_POS);
end

spellsCaster.doRemoveMouseMove = function(key)
  local widget = spellsCaster.widgets[key];
  widget.onDragEnter = nil;
  widget.onDragMove = nil;
  widget:setFocusable(false);
  widget:setPhantom(true);
  widget:setDraggable(false);
  widget:setOpacity(0.7);
end

spellsCaster.doSetMouseMove = function(key)
  local widget = spellsCaster.widgets[key];
  widget:setFocusable(true);
  widget:setPhantom(false);
  widget:setDraggable(true);
  widget:setOpacity(1);

  widget.onDragEnter = function(widget, mousePos)
    widget:breakAnchors();
    widget.movingReference = {x = mousePos.x - widget:getX(), y = mousePos.y - widget:getY()};
    return true;
  end

  widget.onDragMove = function(widget, mousePos, moved)
    local parentRect = widget:getParent():getRect();
    local x = math.min(math.max(parentRect.x, mousePos.x - widget.movingReference.x), parentRect.x + parentRect.width - widget:getWidth());
    local y = math.min(math.max(parentRect.y - widget:getParent():getMarginTop(), mousePos.y - widget.movingReference.y), parentRect.y + parentRect.height - widget:getHeight());
    widget:move(x, y);
    local pos = {x = x, y = y};
    config.spells[key].pos = pos;
    return true;
  end
end

macro(1, function()
  if (not spellsCaster.widgets) then return; end
  local status = config.macroActive;
  if (not status) then return; end
  local pressed = isMainKeyPressed();
  local time = os.time();

  for key, widget in pairs(spellsCaster.widgets) do
    if (widget.pressedKey ~= pressed) then
      if (pressed) then
        spellsCaster.doSetMouseMove(key);
      else
        spellsCaster.doRemoveMouseMove(key);
      end
      widget.pressedKey = pressed;
    end
    
    local storage = config.spells[key];
    if storage and not storage.showTimer then
      widget:hide();
    else
      widget:show();
      key = key:ucwords();
      local shownText, shownColor = key .. ": 0s", "green";
      if (storage and storage.activeTime and storage.activeTime >= time) then
        local sum = storage.activeTime - time;
        shownText = key .. ": " .. sum .. "s";
        shownColor = "orange";
      elseif (storage and storage.cooldownTime and storage.cooldownTime >= time) then
        local sum = storage.cooldownTime - time;
        shownText = key .. ": " .. sum .. "s";
        shownColor = "red";
      elseif (storage.cooldownTime or storage.activeTime) then
        storage.cooldownTime, storage.activeTime = nil, nil;
      end
      widget:setText(shownText);
      widget:setColor(shownColor);
    end
  end
end)

onTalk(function(name, level, mode, text)
  if (characterName ~= name) then return; end
  
  if (mode ~= 44) then return; end
  
  text = text:lower():trim();

  local castedSpell = config.spells[text];
  if (not castedSpell) then return; end
  
  if (castedSpell.cooldownTime and castedSpell.cooldownTime >= os.time()) then return; end
  
  config.spells[text].cooldownTime = os.time() + castedSpell.cooldownTotal;
  if (castedSpell.activeTotal > 0) then
    config.spells[text].activeTime = os.time() + castedSpell.activeTotal;
  end
end)

spellsCaster.window = createLoaderWidget([[
MainWindow
  size: 670 350
  font: sans-bold-16px
  Panel
    id: mainPanel
    anchors.top: parent.top
    anchors.left: parent.left
    size: 630 295
    TextList
      id: especiaisList
      anchors.left: parent.left
      anchors.top: parent.top
      size: 300 200
      margin-top: 35
      margin-left: 10
      vertical-scrollbar: especiaisListScroll
    VerticalScrollBar
      id: especiaisListScroll
      anchors.top: especiaisList.top
      anchors.bottom: especiaisList.bottom
      anchors.right: especiaisList.right
      step: 10
      pixels-scroll: true
    Label
      id: spellNameLabel
      !text: tr("Nome do Jutsu")
      anchors.right: parent.right
      anchors.top: especiaisList.top
      margin-right: 65
      margin-top: 8
      margin-bottom: 5
    TextEdit
      id: spellName
      anchors.right: spellNameLabel.left
      anchors.top: especiaisList.top
      margin-top: 5
      margin-bottom: 5
      margin-right: 5
      height: 21
      width: 120
    Label
      id: castSpellNameLabel
      !text: tr("Orange Spell")
      anchors.right: parent.right
      anchors.top: spellNameLabel.bottom
      margin-right: 67
      margin-top: 28
      margin-bottom: 5
    TextEdit
      id: castSpellName
      anchors.right: castSpellNameLabel.left
      anchors.top: spellName.bottom
      margin-top: 20
      margin-bottom: 5
      margin-right: 15
      height: 21
      width: 120
    CheckBox
      id: sameAsAbove
      tooltip: Igual ao de cima
      anchors.left: castSpellNameLabel.right
      anchors.top: spellNameLabel.bottom
      margin-top: 28
      margin-left: 10
    Label
      id: cooldownLabel
      !text: tr("Cooldown")
      anchors.right: parent.right
      anchors.top: castSpellNameLabel.bottom
      margin-right: 98
      margin-top: 25
      margin-bottom: 5
    Button
      id: moveUp
      text: ^
      tooltip: Mover para cima
      anchors.left: prev.right
      anchors.top: prev.top
      size: 10 10
      margin-top: 1
      margin-left: 15
    Button
      id: moveDown
      text: ^
      tooltip: Mover para baixo
      anchors.left: cooldownLabel.right
      anchors.top: activeLabel.top
      size: 10 10
      margin-left: 17
      margin-top: 5
    HorizontalScrollBar
      id: cooldownScroll
      anchors.top: cooldownLabel.top
      anchors.right: castSpellName.right
      anchors.left: castSpellName.left
      step: 1
      width: 145
      margin-right: 3
    Label
      id: activeLabel
      !text: tr("Active")
      anchors.right: parent.right
      anchors.top: cooldownLabel.bottom
      margin-right: 115
      margin-bottom: 5
      margin-top: 25
    HorizontalScrollBar
      id: activeScroll
      anchors.top: activeLabel.top
      anchors.right: castSpellName.right
      anchors.left: castSpellName.left
      step: 1
      width: 145
      margin-right: 3
    TextEdit
      id: keyToPress_textBox
      anchors.right: castSpellName.right
      anchors.left: castSpellName.left
      anchors.top: activeLabel.bottom
      margin-top: 15
      height: 21
    Label
      id: keyToPress
      anchors.centerIn: keyToPress_textBox
      text-auto-resize: true
    Label
      id: keyLabel
      !text: tr("Tecla")
      anchors.right: activeLabel.right
      anchors.bottom: keyToPress_textBox.bottom
      margin-right: 7
      margin-bottom: 4
    CheckBox
      id: automaticUse
      tooltip: Automatico
      anchors.left: activeLabel.right
      anchors.top: keyLabel.top
      margin-left: 5
    Button
      id: addButton
      !text: tr("Adicionar")
      anchors.bottom: parent.bottom
      anchors.left: especiaisList.right
      margin-bottom: 5
      margin-left: 40
      height: 26
      color: #55ee77
    Button
      id: closeButton
      text: Close
      anchors.bottom: parent.bottom
      anchors.right: parent.right
      width: 75
      margin-right: 15
      margin-bottom: 5
      height: 26
    Label
      id: displayLabel
      !text: tr('')
      anchors.top: parent.top
      anchors.right: prev.left
      text-auto-resize: true
      margin-right: 30
      margin-top: 10
      margin-left: 5
    ComboBox
      id: configList
      anchors.top: parent.top
      anchors.left: especiaisList.left
      margin-top: 5
      text-offset: 3 0
    ComboBox
      id: typeList
      anchors.top: prev.top
      anchors.left: prev.right
      text-offset: 3 0
      margin-left: 5
    Button
      id: importButton
      !text: tr("Importar")
      anchors.top: prev.top
      anchors.left: prev.right
      margin-left: 15
      color: #87d8ff
  Panel
    id: logoPanel
    anchors.top: parent.top
    anchors.right: parent.right
    size: 300 410
    margin-top: -115
    margin-right: -195
]], g_ui.getRootWidget())

spellsCaster.window:setText(TITLE);
function spellsCaster.window:setText() end;
-- titulo na cor padrao do painel
spellsCaster.window.mainPanel.especiaisList:setBackgroundColor({a = 0})
spellsCaster.window.mainPanel.moveUp:hide();
spellsCaster.window.mainPanel.moveDown:hide();
spellsCaster.window:hide();

spellsCaster.mainPanel = spellsCaster.window.mainPanel;
spellsCaster.mainPanel.moveDown:setRotation(180);

if (type(config.selected) ~= "table") then
  config.selected = {};
end

spellsCaster.selected = config.selected;
spellsCaster.selected.config = spellsCaster.selected.config or characterName;
spellsCaster.selected.type = spellsCaster.selected.type or ESPECIAIS_OPTIONS[1];

spellsCaster.isEditing = true;
local NORMAL_CHANGER = function(widget, checked)
  spellsCaster.mainPanel.keyLabel:setText("Tecla");
  spellsCaster.mainPanel.keyToPress_textBox:setEnabled(not checked);
  if checked then
    spellsCaster.mainPanel.keyToPress:clearText();
  else
    spellsCaster.mainPanel.keyToPress:setText(spellsCaster.mainPanel.keyToPress.oldKey);
  end
  spellsCaster.isEditing = not checked;
end

spellsCaster.mainPanel.typeList.onOptionChange = function(widget, text)
  spellsCaster.selected.type = text;
  spellsCaster.mainPanel.automaticUse:setTooltip("Automatico");
  spellsCaster.mainPanel.automaticUse.onCheckChange = NORMAL_CHANGER;
  spellsCaster.mainPanel.automaticUse.onCheckChange(spellsCaster.mainPanel.automaticUse, spellsCaster.mainPanel.automaticUse:isChecked());
  if (spellsCaster.refreshSpells) then
    spellsCaster.refreshSpells();
  end
end

local self = spellsCaster.mainPanel.typeList;
self:setCurrentOption(config.selected.type);
self.onOptionChange(self, spellsCaster.selected.type);

spellsCaster.mainPanel.configList:setWidth(150);

if (spellsCaster.selected.config == characterName) then
  spellsCaster.mainPanel.importButton:hide();
end

for option, _ in pairs(storage.especiaisConfig[worldName]) do
  spellsCaster.mainPanel.configList:addOption(option);
end

spellsCaster.mainPanel.configList.onOptionChange = function(widget, text)
  local option = text;
  if (option ~= characterName) then
    spellsCaster.mainPanel.importButton:show();
  else
    spellsCaster.mainPanel.importButton:hide();
  end
  spellsCaster.selected.config = option;
end

spellsCaster.mainPanel.configList:setCurrentOption(spellsCaster.selected.config)

spellsCaster.mainPanel.importButton.onClick = function()
  local previousStorage = config;
  config.spells = storage.especiaisConfig[worldName][config.selected.config].spells;
  spellsCaster.mainPanel.configList:setOption(config.selected.config);
  spellsCaster.refreshSpells();
end

spellsCaster.mainPanel.keyToPress_textBox.onTextChange = function(widget)
  widget:clearText();
end

local doScrollSetup = function(widget, defaultValue, min, max)
  widget:setMinimum(min);
  widget:setMaximum(max);
  widget.onValueChange = function(widget, value)
    widget:setText(value .. "s");
  end
  widget:setValue(100);
  widget:setValue(defaultValue);
end

doScrollSetup(spellsCaster.mainPanel.cooldownScroll, 1, 1, 600);
doScrollSetup(spellsCaster.mainPanel.activeScroll, 0, 0, 180);
doScrollSetup = nil;

spellsCaster.mainPanel.castSpellName.onTextChange = function(widget, text)
  if (not spellsCaster.mainPanel.sameAsAbove:isChecked()) then return; end
  widget:clearText();
end

spellsCaster.mainPanel.sameAsAbove.onCheckChange = function(widget, checked)
  if (checked) then
    spellsCaster.mainPanel.castSpellName:setEnabled(false);
  else
    spellsCaster.mainPanel.castSpellName:setEnabled(true);
    spellsCaster.mainPanel.castSpellName:setText(spellsCaster.mainPanel.spellName:getText());
  end
end

spellsCaster.mainPanel.sameAsAbove:setChecked(true);

onKeyDown(function(keys)
  if (not spellsCaster.isEditing) then return; end
  
  if (spellsCaster.window:isHidden()) then return; end
  
  if (not spellsCaster.mainPanel.keyToPress_textBox:isFocused()) then return; end
  
  spellsCaster.mainPanel.keyToPress:setText(keys);
  spellsCaster.mainPanel.keyToPress.oldKey = keys;
end)

spellsCaster.mainPanel.closeButton.onClick = function()
  spellsCaster.window:hide();
  spellsCaster.doGameFocus();
end

spellsCaster.window.onEscape = spellsCaster.mainPanel.closeButton.onClick;

spellsCaster.doGameFocus = function()
  if gameRootPanel and type(gameRootPanel.focus) == 'function' then
    gameRootPanel:focus()
  end
end

spellsCaster.window.onEscape = spellsCaster.mainPanel.closeButton.onClick;

spellsCaster.entry = [[
Label
  background-color: alpha
  text-offset: 37 4
  focusable: true
  height: 16
  font: verdana-11px-rounded

  CheckBox
    id: enabled
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    width: 15
    height: 15
    margin-top: 2
    margin-left: 3

  CheckBox
    id: showTimer
    anchors.left: enabled.right
    anchors.verticalCenter: parent.verticalCenter
    width: 15
    height: 15
    margin-top: 2
    margin-left: 3
    tooltip: Mostrar Timer

  $focus:
    background-color: #00000055

  Button
    id: remove
    !text: tr('x')
    anchors.right: parent.right
    margin-right: 15
    text-offset: 1 0
    width: 15
    height: 15
]];

spellsCaster.getAllFromSameType = function(type)
  local childrens = {};
  for _, entry in pairs(config.spells) do
    if (entry.type == type) then
      table.insert(childrens, entry);
    end
  end
  table.sort(childrens, function(a, b)
    return a.index < b.index;
  end)
  return childrens;
end

spellsCaster.checkIndex = function(entry)
  local spells = spellsCaster.getAllFromSameType(entry.type);
  while (entry.index ~= 1) do
    local wantedIndex = entry.index - 1;
    local newEntry = table.findbyfield(spells, 'index', wantedIndex);
    if (not newEntry) then
      entry.index = wantedIndex;
    else
      spellsCaster.checkIndex(newEntry);
      break
    end
  end
end

spellsCaster.changeChildByIndex = function(newIndex)
  local child = spellsCaster.mainPanel.especiaisList:getFocusedChild();
  if (not child) then return; end
  local oldIndex = child.index;
  newIndex = newIndex + oldIndex;
  local oldChild = child:getParent():getChildByIndex(newIndex);
  config.spells[oldChild.castSpellName].index = oldIndex;
  config.spells[child.castSpellName].index = newIndex;
  spellsCaster.refreshSpells();
end

spellsCaster.mainPanel.moveDown.onClick = function()
  spellsCaster.changeChildByIndex(1);
end

spellsCaster.mainPanel.moveUp.onClick = function()
  spellsCaster.changeChildByIndex(-1);
end

spellsCaster.refreshSpells = function()
  spellsCaster.destroyAllWidgets();
  spellsCaster.window.mainPanel.moveUp:hide();
  spellsCaster.window.mainPanel.moveDown:hide();
  
  if (not config.macroActive) then return; end

  spellsCaster.spells = {};
  for _, type in ipairs(ESPECIAIS_OPTIONS) do
    spellsCaster.spells[type] = {};
  end
  
  for castSpellName, entry in pairs(config.spells) do
    spellsCaster.checkIndex(entry);
    if (entry.enabled and entry.showTimer) then
      spellsCaster.setupWidget(castSpellName);
    end
    local content = spellsCaster.spells[entry.type];
    table.insert(content, entry);
    table.sort(content, function(a, b)
      return a.index < b.index;
    end)
  end
  
  local selected = config.selected.type;
  local showSpells = spellsCaster.spells[selected];
  for _, entry in ipairs(showSpells) do
    local widget = createLoaderWidget(spellsCaster.entry, spellsCaster.mainPanel.especiaisList);
    
    widget.onFocusChange = function(widget, focused)
      if (#showSpells == 1 or not focused) then return; end
      if (entry.index == 1) then
        spellsCaster.mainPanel.moveUp:hide();
      else
        spellsCaster.mainPanel.moveUp:show();
      end
      if (entry.index == #showSpells) then
        spellsCaster.mainPanel.moveDown:hide();
      else
        spellsCaster.mainPanel.moveDown:show();
      end
    end
    widget.onDoubleClick = function()
      config.spells[entry.castSpellName] = nil;
      if (entry.spellName == entry.castSpellName) then
        spellsCaster.mainPanel.sameAsAbove:setChecked(true);
      else
        spellsCaster.mainPanel.sameAsAbove:setChecked(false);
        spellsCaster.mainPanel.castSpellName:setText(entry.castSpellName);
      end
      spellsCaster.mainPanel.spellName:setText(entry.spellName);
      spellsCaster.mainPanel.cooldownScroll:setValue(entry.cooldownTotal);
      spellsCaster.mainPanel.activeScroll:setValue(entry.activeTotal);
      if (entry.key) then
        if (entry.key ~= "AUTO") then
          spellsCaster.mainPanel.keyToPress:setText(entry.key);
        end
      end
      spellsCaster.mainPanel.automaticUse:setChecked(entry.key == 'AUTO' and true);
      spellsCaster.sucessDisplay('O buff foi removido.');
      local self = spellsCaster.mainPanel.typeList;
      self:setCurrentOption(entry.type);
      spellsCaster.refreshSpells();
    end
    widget.remove.onClick = widget.onDoubleClick;
    widget.enabled:setChecked(entry.enabled);
    widget.enabled.onCheckChange = function(widget, enabled)
      entry.enabled = enabled;
      spellsCaster.refreshSpells();
    end
    widget.showTimer:setChecked(entry.showTimer);
    widget.showTimer.onCheckChange = function(widget, checked)
      entry.showTimer = checked;
      spellsCaster.refreshSpells();
    end
    widget.castSpellName = entry.castSpellName;
    widget.index = entry.index;
    local widget_text = entry.castSpellName:ucwords();
    widget_text = widget_text .. " | CD: " .. entry.cooldownTotal .. "s";
    local EXTRA = entry.key or "AUTO";
    widget_text = widget_text .. " | " .. EXTRA;
    if entry.showTimer then
      widget_text = widget_text .. " | Timer: ON";
    else
      widget_text = widget_text .. " | Timer: OFF";
    end
    widget:setText(widget_text);
  end
end

spellsCaster.refreshSpells();

spellsCaster.errorDisplay = function(text)
  local excludeValue = now + 2000;
  spellsCaster.mainPanel.displayLabel.excludeValue = excludeValue;
  spellsCaster.mainPanel.displayLabel:setText(text);
  spellsCaster.mainPanel.displayLabel:setColor({r = 255, g = 0, b = 0, a = 255});
  schedule(2000, function()
    if (excludeValue ~= spellsCaster.mainPanel.displayLabel.excludeValue) then return; end
    
    spellsCaster.mainPanel.displayLabel:clearText('');
  end)
end
    
spellsCaster.sucessDisplay = function(text)
  local excludeValue = now + 2000;
  spellsCaster.mainPanel.displayLabel.excludeValue = excludeValue;
  spellsCaster.mainPanel.displayLabel:setText(text);
  spellsCaster.mainPanel.displayLabel:setColor({r = 0, g = 255, a = 255});
  schedule(2000, function()
    if (excludeValue ~= spellsCaster.mainPanel.displayLabel.excludeValue) then return; end
    
    spellsCaster.mainPanel.displayLabel:clearText();
  end)
end

spellsCaster.mainPanel.addButton.onClick = function()
  local spellName = spellsCaster.mainPanel.spellName:getText():lower():trim();
  local castSpellName = not spellsCaster.mainPanel.sameAsAbove:isChecked() and spellsCaster.mainPanel.castSpellName:getText():lower():trim() or spellName;
  local cooldownTime = spellsCaster.mainPanel.cooldownScroll:getValue();
  local activeTime = spellsCaster.mainPanel.activeScroll:getValue();
  local keyToPress = spellsCaster.mainPanel.automaticUse:isChecked() and 'AUTO' or spellsCaster.mainPanel.keyToPress:getText();

  if (#spellName == 0) then
    return spellsCaster.errorDisplay('Insira o nome da magia.');
  end
  
  if (#castSpellName == 0) then
    return spellsCaster.errorDisplay('Insira o texto que a magia solta.');
  end
  
  if (not keyToPress or #keyToPress == 0) then
    return spellsCaster.errorDisplay('Defina uma tecla.');
  end

  if (config.spells[castSpellName] ~= nil) then
    return spellsCaster.errorDisplay('O buff j� existe.');
  end

  config.spells[castSpellName] = {
    castSpellName = castSpellName,
    spellName = spellName,
    activeTotal = activeTime,
    cooldownTotal = cooldownTime,
    index = table.size(config.spells) + 1,
    type = config.selected.type,
    enabled = true,
    key = keyToPress,
    showTimer = true -- Mostrar timer por padr�o para novos buffs
  };

  spellsCaster.mainPanel.keyToPress:clearText();
  spellsCaster.mainPanel.spellName:clearText();
  spellsCaster.mainPanel.castSpellName:clearText();
  spellsCaster.mainPanel.sameAsAbove:setChecked(true);
  spellsCaster.mainPanel.automaticUse:setChecked(false);
  spellsCaster.mainPanel.cooldownScroll:setValue(1);
  spellsCaster.mainPanel.activeScroll:setValue(0);
  
  spellsCaster.sucessDisplay('O buff foi inserido com sucesso.');
  spellsCaster.refreshSpells();
end