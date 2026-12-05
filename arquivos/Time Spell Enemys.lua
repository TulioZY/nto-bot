-- isolated enemy-timer persistence (2026-11-13).
timeEnemy = {};
enemy_data = {spells={}};
storage._enemy = storage._enemy or {};
local world = g_game.getWorldName();
if type(world) ~= 'string' or world == '' or world:find('[\\/:*?"<>|]') then
    warn('TimeEnemy: invalid world name; persistence disabled.');
    return;
end
local dir = configDir .. '/storage';
local legacyPath = dir .. '/' .. world .. '.json';
local path = dir .. '/time_enemy_' .. world .. '.json';
local ready = false;
local flagKeys = {'enabled', 'enemy', 'guild', 'target', 'show_panel'};

local function fail(message)
    ready = false;
    warn('TimeEnemy: ' .. tostring(message) .. ' Reload after fixing the file.');
    return false;
end

local function copy(value)
    if type(value) ~= 'table' then return value; end
    local result = {};
    for key, item in pairs(value) do result[key] = copy(item); end
    return result;
end

local function same(a, b)
    if type(a) ~= type(b) then return false; end
    if type(a) ~= 'table' then return a == b; end
    for key, value in pairs(a) do
        if not same(value, b[key]) then return false; end
    end
    for key in pairs(b) do if a[key] == nil then return false; end end
    return true;
end

local function selectData(data, allowMissingSpells)
    if type(data) ~= 'table' then return nil, 'JSON root must be a table'; end
    local spells = data.spells;
    if spells == nil and allowMissingSpells then spells = {}; end
    if type(spells) ~= 'table' then return nil, 'spells must be a list'; end
    local count = 0;
    for key in pairs(spells) do
        if type(key) ~= 'number' or key < 1 or key % 1 ~= 0 then
            return nil, 'spells must have sequential numeric indexes';
        end
        count = count + 1;
    end
    for index = 1, count do
        local entry = spells[index];
        if type(entry) ~= 'table' then return nil, 'missing spell at index ' .. index; end
        if type(entry.spellName) ~= 'string' or entry.spellName == '' or
           type(entry.onScreen) ~= 'string' or entry.onScreen == '' or
           type(entry.enabled) ~= 'boolean' then
            return nil, 'invalid spell fields at index ' .. index;
        end
        for _, key in ipairs({'cooldownActive', 'cooldownTotal'}) do
            local value = entry[key];
            if type(value) ~= 'number' or value ~= value or value < 0 or value == math.huge then
                return nil, 'invalid ' .. key .. ' at index ' .. index;
            end
        end
    end
    local result = {spells=copy(spells)};
    for _, key in ipairs(flagKeys) do
        if data[key] ~= nil then
            if type(data[key]) ~= 'boolean' then return nil, 'invalid flag ' .. key; end
            result[key] = data[key];
        end
    end
    if result.enabled == nil then result.enabled = false; end
    return result;
end

local function readData(file, allowMissingSpells)
    local ok, raw = pcall(g_resources.readFileContents, file);
    if not ok or type(raw) ~= 'string' then return nil, 'cannot read ' .. file; end
    local decoded, data = pcall(json.decode, raw);
    if not decoded then return nil, 'invalid JSON in ' .. file; end
    local result, reason = selectData(data, allowMissingSpells);
    if not result then return nil, file .. ': ' .. reason; end
    return result, nil, raw;
end

local function writeChecked(file, raw)
    local ok, result = pcall(g_resources.writeFileContents, file, raw);
    if not ok or result == false then return false, 'write failed: ' .. file; end
    -- Some resource bindings return nil on success; verify the bytes instead.
    local readOK, written = pcall(g_resources.readFileContents, file);
    if not readOK or written ~= raw then return false, 'read-back mismatch: ' .. file; end
    return true;
end

timeEnemy.save = function()
    if not ready then return false; end
    local data, reason = selectData(enemy_data, false);
    if not data then return fail(reason); end
    if g_resources.fileExists(path) then
        local current, currentError = readData(path, false);
        if not current then return fail(currentError); end
    end
    local ok, raw = pcall(json.encode, data, 4);
    if not ok or type(raw) ~= 'string' or #raw > 100 * 1024 * 1024 then
        return fail('cannot encode timer configuration');
    end
    local decodeOK, roundTrip = pcall(json.decode, raw);
    if not decodeOK or not same(data, roundTrip) then
        return fail('JSON round-trip changed timer data');
    end
    local written, writeError = writeChecked(path, raw);
    if not written then return fail(writeError); end
    return true;
end

timeEnemy.load = function()
    ready = false;
    local exists = g_resources.fileExists(path);
    local data, reason, legacyRaw;
    if exists then
        data, reason = readData(path, false);
    elseif g_resources.fileExists(legacyPath) then
        data, reason, legacyRaw = readData(legacyPath, true);
    else
        data = {spells={}, enabled=false};
    end
    if not data then return fail(reason); end
    if not g_resources.directoryExists(dir) then
        local ok = pcall(g_resources.makeDir, dir);
        if not ok or not g_resources.directoryExists(dir) then
            return fail('cannot create ' .. dir);
        end
    end
    -- Migration policy: preserve legacy bytes in place; do not create backups.
    enemy_data = data;
    ready = true;
    if not exists then return timeEnemy.save(); end
    return true;
end

-- Stop before creating UI/callbacks if loading or migration fails.
if not timeEnemy.load() then return; end

local spellEntryTimeSpell = [[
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

  Label
    id: text
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    margin-left: 25
    margin-top: 2
    text-auto-resize: true
    font: verdana-11px-rounded

  $focus:
    background-color: #00000055

  Button
    id: remove
    !text: tr('X')
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    margin-right: 15
    margin-top: 2
    width: 15
    height: 15
    tooltip: Remove
]];

local timer_add = [[
Label
  text-auto-resize: true
  font: verdana-11px-rounded
  color: orange
  margin-bottom: 5
  text-offset: 3 1
]];

timeEnemy.buttons = setupUI([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    !text: tr('TIME SPELL ENEMY')
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    font: verdana-11px-rounded
    image-source:

]]);

timeEnemy.widget = setupUI([[
Panel
  text: Enemy Spells
  font: sans-bold-16px
  size: 340 249
  anchors.left: parent.left
  anchors.top: parent.top
  margin-top: 50
  margin-left: 680
  text-align: top
  background-color: alpha
  opacity: 0.9
  visible: false
  phantom: true

  ScrollablePanel
    id: enemyList
    layout:
      type: verticalBox
    anchors.fill: parent
    margin-top: 25
    margin-left: 25
    margin-right: 10
    margin-bottom: 30

  ResizeBorder
    id: bottomResizeBorder
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    enabled: false

  ResizeBorder
    id: rightResizeBorder
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    enabled: false
]], g_ui.getRootWidget());

timeEnemy.interface = setupUI([[
MainWindow
  !text: tr('Time Spell Enemy Interface')
  font: sans-bold-16px
  size: 550 320
  Panel
    id: leftPanel
    anchors.horizontalCenter: spellList.horizontalCenter
    anchors.verticalCenter: spellList.verticalCenter
    padding: 3
    size: 310 210
  TextList
    id: spellList
    anchors.left: parent.left
    anchors.top: parent.top
    padding: 1
    margin-top: 10
    margin-left: 10
    vertical-scrollbar: spellListScrollbar
    size: 300 200
  VerticalScrollBar
    id: spellListScrollbar
    anchors.top: spellList.top
    anchors.bottom: spellList.bottom
    anchors.right: spellList.right
    step: 14
    pixels-scroll: true
  VerticalSeparator
    id: sep
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: leftPanel.top
    anchors.bottom: separator.top
    margin-bottom: 8
    margin-left: 65
  Panel
    id: rightPanel
    anchors.verticalCenter: spellList.verticalCenter
    anchors.right: parent.right
    anchors.left: sep.right
    padding: 3
    size: 210 210
    margin-left: 7
    margin-right: 5
  Label
    id: spellNameLabel
    anchors.horizontalCenter: rightPanel.horizontalCenter
    anchors.top: parent.top
    margin-top: 15
    text: Spell Name
  TextEdit
    id: spellName
    anchors.horizontalCenter: rightPanel.horizontalCenter
    anchors.top: spellNameLabel.bottom
    margin-top: 5
    width: 100
  Label
    id: onScreenLabel
    anchors.horizontalCenter: rightPanel.horizontalCenter
    anchors.top: spellName.bottom
    margin-top: 5
    text: On Screen
  TextEdit
    id: onScreen
    anchors.horizontalCenter: rightPanel.horizontalCenter
    anchors.top: onScreenLabel.bottom
    margin-top: 5
    width: 100
  Label
    id: cooldownTotalLabel
    anchors.horizontalCenter: rightPanel.horizontalCenter
    anchors.top: onScreen.bottom
    text: Cooldown Total
    margin-top: 5
  HorizontalScrollBar
    id: cooldownTotal
    anchors.horizontalCenter: rightPanel.horizontalCenter
    anchors.top: cooldownTotalLabel.bottom
    margin-top: 5
    width: 125
    minimum: 0
    maximum: 180
    step: 1
  Label
    id: cooldownAtivoLabel
    anchors.horizontalCenter: rightPanel.horizontalCenter
    anchors.top: cooldownTotal.bottom
    text: Cooldown Ativo
    margin-top: 5
  HorizontalScrollBar
    id: cooldownAtivo
    anchors.horizontalCenter: rightPanel.horizontalCenter
    anchors.top: cooldownAtivoLabel.bottom
    margin-top: 5
    width: 125
    minimum: 0
    maximum: 360
    step: 1
  Button
    id: addButton
    anchors.horizontalCenter: rightPanel.horizontalCenter
    anchors.top: cooldownAtivo.bottom
    margin-top: 10
    text: Adicionar
    image-color: #dfdfdf
    color: #55ee77
  Label
    id: warnText
    anchors.left: worldSettings.right
    anchors.bottom: parent.bottom
    margin-bottom: 10
    margin-left: 10
    color: yellow
    width: 160
  HorizontalSeparator
    id: separator
    anchors.right: parent.right
    anchors.left: parent.left
    anchors.bottom: closeButton.top
    margin-bottom: 5
    margin-left: 5
    margin-right: 5
  ComboBox
    id: worldSettings
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    width: 150
    margin-bottom: 5
    margin-left: 5
  Button
    id: closeButton
    !text: tr('Close')
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-bottom: 5
    margin-right: 5
    size: 76 26
]], g_ui.getRootWidget());
timeEnemy.interface:hide();


local button_add_color = function(bool)
    local color = (bool and "green") or "red";
    timeEnemy.interface.addButton:setImageColor(color);
    schedule(2000, function()
        timeEnemy.interface.addButton:setImageColor("#dfdfdf");
    end);
end

local warning_text = function(text)
    local widget = timeEnemy.interface.warnText;
    widget:setVisible(true);
    widget:setText(text);
    schedule(2000, function()
        widget:setText("");
        widget:setVisible(false);
    end);
end

timeEnemy.interface.closeButton.onMouseRelease = function (widget, mousePos, mouseButton)
  if mouseButton == 2 then 
      timeEnemy.interface:isVisible()
      timeEnemy.interface:show();
  else
      timeEnemy.interface:hide();
      timeEnemy.save();
    end
end
timeEnemy.buttons.onMouseRelease = function (widget, mousePos, mouseButton)
  if mouseButton == 2 then 
      timeEnemy.interface:isVisible()
      timeEnemy.interface:show();
  else
      timeEnemy.interface:hide();
      timeEnemy.save();
    end
end
timeEnemy.buttons.title.onClick = function(widget)
    enemy_data.enabled = not enemy_data.enabled;
    widget:setOn(enemy_data.enabled);
    timeEnemy.widget:setVisible(enemy_data.enabled);
    timeEnemy.save();
end

timeEnemy.clear = function()
    timeEnemy.interface.spellName:setTooltip("Mensagem laranja que sobe ao usar a spell.");
    timeEnemy.interface.onScreen:setTooltip("O que vai aparecer no time spell.");
    timeEnemy.interface.spellName:setText("");
    timeEnemy.interface.onScreen:setText("");
    timeEnemy.interface.cooldownAtivo:setText("0seg");
    timeEnemy.interface.cooldownTotal:setText("0seg");
end

timeEnemy.addOption = function()
    local worldName = g_game.getWorldName();
    timeEnemy.interface.worldSettings:addOption(worldName);
    timeEnemy.interface.worldSettings:setOption(worldName);
end

timeEnemy.onLoading = function()
    enemy_data.target = true;  -- Sempre ativo
    enemy_data.enemy = true;   -- Sempre ativo
    enemy_data.guild = true;   -- Sempre ativo
    timeEnemy.clear();
    timeEnemy.addOption();
    timeEnemy.refreshList();
    timeEnemy.buttons.title:setOn(enemy_data.enabled or false);
    timeEnemy.widget:setVisible(enemy_data.show_panel or false);
    timeEnemy.widget:setVisible(enemy_data.enabled or false);
end

timeEnemy.refreshList = function()
    for i, child in pairs(timeEnemy.interface.spellList:getChildren()) do
        child:destroy();
    end
    for index, entry in ipairs(enemy_data.spells) do
        local label = setupUI(spellEntryTimeSpell, timeEnemy.interface.spellList);
        label.remove.onClick = function(widget)
            table.remove(enemy_data.spells, index);
            timeEnemy.save();
            timeEnemy.refreshList();
        end;
        label.enabled:setChecked(entry.enabled);
        label.enabled.onClick = function(widget)
            entry.enabled = not entry.enabled;
            label.enabled:setChecked(entry.enabled);
            timeEnemy.save();
        end;
        label.onDoubleClick = function(widget)
            timeEnemy.interface.spellName:setText(entry.spellName);
            timeEnemy.interface.onScreen:setText(entry.onScreen);
            timeEnemy.interface.cooldownAtivo:setValue(entry.cooldownActive);
            timeEnemy.interface.cooldownTotal:setValue(entry.cooldownTotal);
            table.remove(enemy_data.spells, index);
            timeEnemy.save();
            timeEnemy.refreshList();
        end;
        label.text:setText(entry.spellName);
        label:setTooltip("On Screen: " .. entry.onScreen .. " | CD Ativo: " .. entry.cooldownActive .. " | CD Total: " .. entry.cooldownTotal);
    end
end

timeEnemy.doCheckCreature = function(name)
  if (tostring(name):lower() == player:getName():lower()) then
      return false;  -- Ignora as magias que o próprio jogador solta
  end
  if (enemy_data.target and g_game.isAttacking() and (g_game.getAttackingCreature():getName() == name)) then
      return true;
  end
  if enemy_data.enemy then
      local findCreature = getCreatureByName(name);
      if not findCreature then
          return false;
      end
      if (findCreature:getEmblem() ~= 1) then
          return true;
      end
  end
  if enemy_data.guild then
      local findCreature = getCreatureByName(name);
      if not findCreature then
          return false;
      end
      if ((findCreature:getEmblem() ~= 1) or findCreature:isPartyMember()) then
          return true;
      end
  end
  return false;
end

timeEnemy.interface.cooldownAtivo.onValueChange = function(widget, value)
    widget:setText(value .. "seg");
    if (value > 60) then
        widget:setTooltip(string.format("%.1fmin", value / 60));
    else
        widget:setTooltip("");
    end
end

timeEnemy.interface.cooldownTotal.onValueChange = function(widget, value)
    widget:setText(value .. "seg");
    if (value > 60) then
        widget:setTooltip(string.format("%.1fmin", value / 60));
    else
        widget:setTooltip("");
    end
end

timeEnemy.interface.addButton.onClick = function()
    local timeWidget = timeEnemy.interface;
    local spellName = timeWidget.spellName:getText():lower():trim();
    local onScreen = timeWidget.onScreen:getText();
    local cooldownAtivo = timeWidget.cooldownAtivo:getValue();
    local cooldownTotal = timeWidget.cooldownTotal:getValue();
    if (not spellName or (spellName:len() == 0)) then
        button_add_color(false);
        warning_text("Spell Name Invalida.");
        return;
    end
    if (not onScreen or (onScreen:len() == 0)) then
        button_add_color(false);
        warning_text("On Screen Invalida.");
        return;
    end
    if (not cooldownAtivo or (cooldownAtivo == 0)) then
        button_add_color(false);
        warning_text("Cooldown Ativo Invalido.");
        return;
    end
    if (not cooldownTotal or (cooldownTotal == 0)) then
        button_add_color(false);
        warning_text("Cooldown Total Invalido.");
        return;
    end
    table.insert(enemy_data.spells, {enabled=true,spellName=spellName,onScreen=onScreen,cooldownActive=cooldownAtivo,cooldownTotal=cooldownTotal});
    button_add_color(true);
    warning_text("Spell Inserida com Sucesso.");
    timeEnemy.save();
    timeEnemy.clear();
    timeEnemy.refreshList();
end

-- Reuse list rows; rebuild only after the panel identity/child count changes.
local enemyRows = {}
local enemyRowsPanel
local function sameRowText(a, b)
    if not a or #a ~= #b then return false end
    for i = 1, #b do if a[i] ~= b[i] then return false end end
    return true
end

macro(100, function()
    local panel = timeEnemy.widget.enemyList
    local children = panel:getChildren()
    local valid = panel == enemyRowsPanel and #children == #enemyRows
    if valid then
        for i, row in ipairs(enemyRows) do
            if children[i] ~= row.widget then valid = false; break end
        end
    end
    if not valid then
        for _, child in pairs(children) do child:destroy() end
        enemyRows = {}
        enemyRowsPanel = panel
    end

    local rowIndex = 0
    for index = #storage._enemy, 1, -1 do
        local entry = storage._enemy[index]
        if entry.totalCooldown <= os.time() then
            table.remove(storage._enemy, index)
        else
            rowIndex = rowIndex + 1
            local row = enemyRows[rowIndex]
            if not row then
                row = {widget = setupUI(timer_add, panel)}
                enemyRows[rowIndex] = row
            end
            local timeRemaining = entry.totalCooldown - os.time()
            local text
            if entry.activeCooldown >= os.time() then
                text = {
                    entry.playerName, "white", ":  ", "white", entry.onScreen, "#ea932e",
                    "  [ AC: ", "#4dfcff", (entry.activeCooldown - os.time()), "#4dfcff", " ]",
                    "  x", entry.count or 1
                }
            else
                text = {
                    entry.playerName, "white", ":  ", "white", entry.onScreen, "red",
                    "  [ CD: ", "red", timeRemaining, "red", " ]",
                    "  x", entry.count or 1
                }
            end
            if not sameRowText(row.text, text) then
                row.widget:setColoredText(text)
                row.text = text
            end
        end
    end
    for i = #enemyRows, rowIndex + 1, -1 do
        enemyRows[i].widget:destroy()
        enemyRows[i] = nil
    end
end);

onTalk(function(name, level, mode, text, channelId, pos)
  if not timeEnemy.doCheckCreature(name) then
      return;
  end
  text = text:lower():trim();
  for _, entry in ipairs(enemy_data.spells) do
      if (entry.spellName == text) then
          local activeCooldown = os.time() + entry.cooldownActive;
          local totalCooldown = os.time() + entry.cooldownTotal;

          -- Verifica se a magia já foi usada recentemente pelo mesmo jogador
          local found = false;
          for i, storedEntry in ipairs(storage._enemy) do
              if storedEntry.playerName == name and storedEntry.onScreen == entry.onScreen then
                  if storedEntry.totalCooldown > os.time() then
                      storedEntry.count = (storedEntry.count or 1) + 1;  -- Incrementa a contagem
                      found = true;
                      break;
                  end
              end
          end

          -- Se não encontrou uma entrada existente, adiciona uma nova
          if not found then
              table.insert(storage._enemy, {
                  playerName = name,
                  onScreen = entry.onScreen,
                  activeCooldown = activeCooldown,
                  totalCooldown = totalCooldown,
                  count = 1  -- Inicializa a contagem
              });
          end
      end
  end
end);

timeEnemy.onLoading();