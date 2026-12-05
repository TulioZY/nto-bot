timeSpellPanelName = "timespellbot"
local ui = setupUI([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: TIME SPELL
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])
ui:setId(timeSpellPanelName);

local windowUI = setupUI([[
MainWindow
  !text: tr('CONFIG OTHERS TIMES')
  font: sans-bold-16px
  size: 520 320
  Panel
    id: MainPanel
    anchors.top: parent.top
    anchors.left: parent.left
    padding: 3
    size: 492 225
    TextList
      id: spellList
      anchors.left: parent.left
      anchors.bottom: parent.bottom
      padding: 1
      size: 270 212
      margin-bottom: 3
      margin-left: 3
      vertical-scrollbar: spellListScrollBar
    VerticalScrollBar
      id: spellListScrollBar
      anchors.top: spellList.top
      anchors.bottom: spellList.bottom
      anchors.right: spellList.right
      step: 14
      pixels-scroll: true
    Label
      id: spellNameLabel
      anchors.left: spellList.right
      anchors.top: spellList.top
      text: Spell Name:
      margin-top: 10
      margin-left: 7
    TextEdit
      id: spellName
      anchors.left: spellNameLabel.right
      anchors.top: parent.top
      margin-top: 5
      margin-left: 12
      width: 125
    Label
      id: onScreenLabel
      anchors.left: spellNameLabel.left
      anchors.top: spellName.bottom
      margin-top: 10
      text: On Screen:
    TextEdit
      id: onScreen
      anchors.left: onScreenLabel.right
      anchors.top: prev.top
      margin-top: -5
      margin-left: 17
      width: 125
    Label
      id: activeTimeLabel
      anchors.left: onScreenLabel.left
      anchors.top: onScreen.bottom
      text: Active Time (s):
      margin-top: 10
    TextEdit
      id: activeTime
      anchors.left: activeTimeLabel.right
      anchors.top: prev.top
      margin-top: -5
      margin-left: 5
      width: 125
    Label
      id: totalTimeLabel
      anchors.left: activeTimeLabel.left
      anchors.top: activeTime.bottom
      text: Total Time (s):
      margin-top: 10
    TextEdit
      id: totalTime
      anchors.left: totalTimeLabel.right
      anchors.top: prev.top
      margin-top: -5
      margin-left: 13
      width: 125
    Label
      id: posXLabel
      anchors.left: totalTimeLabel.left
      anchors.top: totalTime.bottom
      text: X:
      margin-top: 10
    TextEdit
      id: posX
      anchors.left: posXLabel.right
      anchors.top: prev.top
      margin-top: -5
      margin-left: 68
      width: 35
    Label
      id: posYLabel
      anchors.left: posX.right
      anchors.top: posX.top
      text: Y:
      margin-top: 5
      margin-left: 25
    TextEdit
      id: posY
      anchors.left: posYLabel.right
      anchors.top: prev.top
      margin-top: -5
      margin-left: 21
      width: 35
    Button
      id: addSpell
      anchors.left: spellList.right
      anchors.bottom: parent.bottom
      margin-bottom: 2
      margin-left: 8
      text: Add
      size: 200 24
      color: #55ee77
  VerticalSeparator
    id: sep
    anchors.top: parent.top
    anchors.left: prev.right
    anchors.bottom: MainPanel.bottom
    margin-left: 10
    margin-bottom: 5
  Label
    anchors.left: prev.right
    anchors.right: parent.right
    anchors.top: parent.top
    text-align: center
    text:
  HorizontalSeparator
    anchors.left: prev.left
    anchors.top: prev.bottom
    anchors.right: prev.right
    margin-top: 5
    margin-left: 10
  Label
    id: FirstAditionalLabel
    anchors.top: prev.bottom
    anchors.left: prev.left
    margin-top: 10
    margin-left: 5
    text:
  Label
    anchors.top: prev.bottom
    anchors.left: prev.left
    margin-top: 10
    text:
  Label
    anchors.top: prev.bottom
    anchors.left: prev.left
    margin-top: 10
    text:
  Label
    anchors.top: prev.bottom
    anchors.left: prev.left
    margin-top: 10
    text:
  Label
    anchors.top: prev.bottom
    anchors.left: prev.left
    margin-top: 10
    text:
  HorizontalSeparator
    id: separator
    anchors.right: parent.right
    anchors.left: parent.left
    anchors.bottom: closeButton.top
    margin-bottom: 8
  Button
    id: closeButton
    !text: tr('Close')
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-top: 15
    size: 76 26
    margin-right: 0
]], g_ui.getRootWidget());
windowUI:hide();
local configName = modules.game_bot.contentsPanel.config:getCurrentOption().text;
TimeSpellConfig = {
    spells = {},
};

local spellsWidgets = {};
TimeSpellWidgets = spellsWidgets;   -- exposto para o painel novo (zz_TimeSpell.lua)

-- A lista fica atrelada ao BOT (pasta), nao ao personagem: todos os personagens deste bot usam o mesmo arquivo.
local timeSpellFile = "/bot/" .. configName .. "/TimeSpell.json";
-- arquivo antigo (um por personagem): so e lido enquanto o novo ainda nao existe
local legacyTimeSpellFile = "/bot/" .. configName .. "/" .. name() .. "_TimeSpell.json";
local loadFile = g_resources.fileExists(timeSpellFile) and timeSpellFile or legacyTimeSpellFile;
local MainPanel = windowUI.MainPanel;

local editActiveTime = nil;
local editTotalTime = nil;

if g_resources.fileExists(loadFile) then
    local status, result = pcall(function() 
      return json.decode(g_resources.readFileContents(loadFile)) 
    end)
    if not status then
      return onError("Error loading file (" .. loadFile .. "). To fix the problem, delete TimeSpell.json. Details:" .. result)
    end
    TimeSpellConfig = result
    if (type(TimeSpellConfig.spells) ~= 'table') then
        TimeSpellConfig.spells = {};
    end

    for i, object in pairs(TimeSpellConfig.spells) do
        if (object.totalCd - now > object.totalTime) then
            TimeSpellConfig.spells[i].totalCd = 0;
            TimeSpellConfig.spells[i].activeCd = 0;
        end
    end
end

function timeSpellConfigSave()
    local configFile =  timeSpellFile;

    local status, result = pcall(function() 
        return json.encode(TimeSpellConfig, 2) 
    end);

    if not status then
        return onError("Error saving configuration. Details: " .. result);
    end
      
    if result:len() > 100 * 1024 * 1024 then
        return onError("Configuration file over 100MB will not be saved.");
    end

    g_resources.writeFileContents(timeSpellFile, result);
end

-- migra o arquivo antigo para o arquivo do bot na primeira carga
if loadFile ~= timeSpellFile and g_resources.fileExists(loadFile) then timeSpellConfigSave(); end
ui.title:setOn(TimeSpellConfig.enabled);
ui.title.onClick = function(widget)
    TimeSpellConfig.enabled = not TimeSpellConfig.enabled;
    widget:setOn(TimeSpellConfig.enabled);

    timeSpellConfigSave();

    if (not TimeSpellConfig.enabled) then
        for i, widget in pairs(spellsWidgets) do
            if (widget ~= nil) then
                spellsWidgets[i]:destroy();
                spellsWidgets[i] = nil;
            end
        end
    end
end
ui.onMouseRelease = function(widget, mousePos, mouseButton)
  if mouseButton == 2 then 
    windowUI:show();
    windowUI:raise();
    windowUI:focus();
  end
end  
windowUI.closeButton.onClick = function(widget)
    windowUI:hide();
    timeSpellConfigSave();
end

local destroySpellWidget = function(key)
    spellsWidgets[key]:destroy();
    spellsWidgets[key] = nil;
end

local refreshSpells = function()
    if TimeSpellConfig.spells then
      for i, child in pairs(MainPanel.spellList:getChildren()) do
        child:destroy();
      end
      for _, entry in pairs(TimeSpellConfig.spells) do
        local label = UI.createWidget('SpellEntry', MainPanel.spellList);
        label.onDoubleClick = function(widget)
            local spellTable = entry;
            TimeSpellConfig.spells[entry.spell] = nil;
            reindexTable(TimeSpellConfig.spells);
            if (spellsWidgets[spellTable.spell] ~= nil) then
                spellsWidgets[spellTable.spell]:destroy();
                spellsWidgets[spellTable.spell] = nil;
            end
            MainPanel.spellName:setText(spellTable.spell);
            MainPanel.onScreen:setText(spellTable.onScreen);
            MainPanel.activeTime:setText(spellTable.activeTime / 1000);
            MainPanel.totalTime:setText(spellTable.totalTime / 1000);
            MainPanel.posX:setText(spellTable.x);
            MainPanel.posY:setText(spellTable.y);
            label:destroy();
        end
        label.enabled:setChecked(entry.enabled);
        label.enabled.onClick = function(widget)
          entry.enabled = not entry.enabled;
          label.enabled:setChecked(entry.enabled);
        end
        label.remove.onClick = function(widget)
          TimeSpellConfig.spells[entry.spell] = nil;
          destroySpellWidget(entry.spell);
          reindexTable(TimeSpellConfig.spells);
          label:destroy();
        end
        label:setText('['.. entry.onScreen .. ']: Cooldown: ' .. entry.totalTime / 1000 .. 's');
      end
    end
end

refreshSpells();

MainPanel.addSpell.onClick = function(widget)

    local spellName = MainPanel.spellName:getText():trim():lower();
    local onScreenName = MainPanel.onScreen:getText():trim();
    -- digitado em segundos (ex.: 25); o arquivo guarda em milissegundos
    local activeTime = (tonumber(MainPanel.activeTime:getText()) or 0) * 1000;
    local totalTime = tonumber(MainPanel.totalTime:getText());
    if totalTime then totalTime = totalTime * 1000; end
    local posX = tonumber(MainPanel.posX:getText()) or 0;
    local posY = tonumber(MainPanel.posY:getText()) or 39;

    if (not totalTime) then
        return warn('TimeSpell: Enter a valid cooldown.');
    end

    if (not posX) then
        return warn('TimeSpell: Enter a valid Y position.');
    end

    if (not posY) then
        return warn('TimeSpell: Enter a valid Y position.');
    end

    if (spellName:len() == 0) then
        return warn('TimeSpell: Enter a valid spell.');
    end

    if (onScreenName:len() == 0) then
        return warn('TimeSpell: Put a name on OnScreen.');
    end

    TimeSpellConfig.spells[spellName] = { 
      index = #TimeSpellConfig.spells+1, 
      spell = spellName, 
      onScreen = onScreenName, 
      activeTime = activeTime,
      activeCd = 0,
      totalTime = totalTime,
      totalCd = 0,
      x = posX,
      y = posY,
      enabled = true,
    };

    MainPanel.spellName:setText('');
    MainPanel.onScreen:setText('');
    MainPanel.activeTime:setText('');
    MainPanel.totalTime:setText('');
    MainPanel.posX:setText('');
    MainPanel.posY:setText('');
    refreshSpells();
end

local spellWidget = [[
UIWidget
  background-color: #00000000
  font: verdana-11px-rounded
  opacity: 1.8
  padding: 1 5
  focusable: true
  phantom: false
  draggable: true
  text-auto-resize: true
]];

local function formatRemainingTime(time)
    return string.format("%.0f", (time - now) / 1000) .. "s";
end

local function attachSpellWidgetCallbacks(key)
    spellsWidgets[key].onDragEnter = function(widget, mousePos)
        if not ((g_keyboard and type(g_keyboard.isCtrlPressed) == 'function' and g_keyboard.isCtrlPressed()) or (type(isCtrlPressed) == 'function' and isCtrlPressed())) then
          return false
        end
        widget:breakAnchors()
        widget.movingReference = { x = mousePos.x - widget:getX(), y = mousePos.y - widget:getY() }
        return true
    end
  
    spellsWidgets[key].onDragMove = function(widget, mousePos, moved)
        local parentRect = widget:getParent():getRect()
        local x = math.min(math.max(parentRect.x, mousePos.x - widget.movingReference.x), parentRect.x + parentRect.width - widget:getWidth())
        local y = math.min(math.max(parentRect.y - widget:getParent():getMarginTop(), mousePos.y - widget.movingReference.y), parentRect.y + parentRect.height - widget:getHeight())        
        widget:move(x, y)
        return true
    end
  
    spellsWidgets[key].onDragLeave = function(widget, pos)
      TimeSpellConfig.spells[key].x = widget:getX();
      TimeSpellConfig.spells[key].y = widget:getY();
      timeSpellConfigSave();
      return true
    end
end

-- Widget-local display cache: new/recreated widgets start without cached values.
local function setTimerText(widget, text)
    if widget.gurenTimerText ~= text then
        widget:setText(text)
        widget.gurenTimerText = text
    end
end
local function setTimerColor(widget, color)
    if widget.gurenTimerColor ~= color then
        widget:setColor(color)
        widget.gurenTimerColor = color
    end
end

local TimeSpellMacro = macro(100, function() 
    if (not ui.title:isOn()) then return; end

    for index, object in pairs(TimeSpellConfig.spells) do
        if (not object.enabled and spellsWidgets[object.spell] ~= nil) then
            spellsWidgets[object.spell]:destroy();
            spellsWidgets[object.spell] = nil;
        elseif (object.enabled) then
            if (spellsWidgets[object.spell] == nil) then
                spellsWidgets[object.spell] = setupUI(spellWidget, g_ui.getRootWidget());
                spellsWidgets[object.spell]:setPosition({ x = object.x, y = object.y })
                attachSpellWidgetCallbacks(object.spell);
            end
            
            if (not object.totalCd or object.totalCd < now) then
                setTimerText(spellsWidgets[object.spell], object.onScreen .. ': 0s');
                setTimerColor(spellsWidgets[object.spell], 'green');
            elseif (object.activeCd >= now) then
                setTimerColor(spellsWidgets[object.spell], '#4dfff3');
                local timeText = formatRemainingTime(object.activeCd);

                setTimerText(spellsWidgets[object.spell], object.onScreen .. ': ' .. timeText);
            else
                setTimerColor(spellsWidgets[object.spell], '#ff007b');
                local timeText = formatRemainingTime(object.totalCd);

                setTimerText(spellsWidgets[object.spell], object.onScreen .. ': ' .. timeText);
            end
        end
    end
end);
onTalk(function(name, level, mode, text, channelId, pos)
    if (name ~= player:getName()) then return; end

    text = text:lower();

    if (TimeSpellConfig.spells[text] == nil) then 

        return; 
    end
    if (TimeSpellConfig.spells[text].activeTime > 0) then
        TimeSpellConfig.spells[text].activeCd = now + TimeSpellConfig.spells[text].activeTime;
    end
    TimeSpellConfig.spells[text].totalCd = now + TimeSpellConfig.spells[text].totalTime;
    timeSpellConfigSave();
end);
