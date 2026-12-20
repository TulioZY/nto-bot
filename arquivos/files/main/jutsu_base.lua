-- Base dos jutsus (combo, fugas, keys, buffs): criador de widgets, dados salvos (storageProfiles), listas e modelos de tela.
-- NTO Ultimate: adaptacao de APIs removidas no update (2026-11).
-- Nao altera dados persistidos, ordem de combo, fugas ou formato de configuracao.
-- A disponibilidade das APIs substitutas depende do novo cliente.
-- A UI de texto abaixo usa o parser do proprio OTClient quando exposto ao bot.
function createLoaderWidget(otml, explicitParent)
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

-- teclado e mouse: ver spells_core.lua
local ctrlDown = Spells.ctrlDown

corText = (storage.botDesign and storage.botDesign.color) or "#84003E"  -- troque pela aba User > Design do Bot

-- ---------------------------------------------------------------- leitura e gravacao dos dados
-- Os arquivos de dados em storage/ vivem dentro do JSON do personagem (Bot.readData/writeData);
-- outros caminhos continuam sendo arquivos soltos.
scriptFuncs = {}

function scriptFuncs.readProfile(filePath, callback)
    local stored = Bot.readData(filePath)
    if stored ~= nil then return callback(stored) end
    if Bot.legacyBlocked and filePath:sub(1, #Bot.dir) == Bot.dir then return end -- personagem novo: nao importa o arquivo antigo da pasta
    if not g_resources.fileExists(filePath) then return end
    local ok, result = pcall(function() return json.decode(g_resources.readFileContents(filePath)) end)
    if not ok then
        return onError("Erro carregando arquivo (" .. filePath .. "). Para consertar o problema, exclua o arquivo. Detalhes: " .. result)
    end
    callback(result)
end

function scriptFuncs.saveProfile(configFile, content)
    if Bot.writeData(configFile, content) then return end
    local ok, result = pcall(json.encode, content, 2)
    if not ok then return onError("Erro salvando configuracao. Detalhes: " .. result) end
    if #result > 100 * 1024 * 1024 then return onError("Arquivo de configuracao acima de 100MB, nao sera salvo.") end
    g_resources.writeFileContents(configFile, result)
end

-- renumera `index` (1..n) na ordem atual da lista
function scriptFuncs.reindexTable(list)
    if type(list) ~= "table" then return end
    local position = 0
    for _, entry in pairs(list) do
        position = position + 1
        entry.index = position
    end
end

-- relogio de parada do combo (fugas, Manual Keys e buffs respeitam)
stopCombo = 500



comboSpellsWidget = {};
fugaSpellsWidgets = {};



storageProfiles = {
    comboSpells = {},
    fugaSpells = {},
    keySpells = {}
}

MAIN_DIRECTORY = Bot.dir
STORAGE_DIRECTORY = MAIN_DIRECTORY .. Bot.worldName .. ".json"

-- grava combo, fugas e Manual Keys (as janelas e os paineis chamam isto depois de cada alteracao)
Jutsus = Jutsus or {}
function Jutsus.save()
    scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles)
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
        Jutsus.save()
    end
end);


firstLetterUpper = function(str)
    return (str:gsub("(%a)([%w_']*)", function(first, rest) return first:upper()..rest:lower() end))
end

storage['iconScripts'] = storage['iconScripts'] or {
    comboMacro = false,
    fugaMacro = false,
    showInfos = false,
    keyMacro = false
}


-- segundos que faltam ate `time` (relogio `now`), em texto: "12s"
formatRemainingTime = function(time)
    return string.format("%.0f", (time - now) / 1000) .. "s"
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
            Jutsus.save()
        end
        return true
    end

    widget.onDragLeave = function(self, pos)
        return true
    end
end

-- fala o jutsu e segura o combo por 350 ms (aceita texto ou tabela {toSay=..} / {text=..})
forceSay = function(spell)
    local words = type(spell) == "table" and (spell.toSay or spell.text) or spell
    stopCombo = now + 350
    return say(words)
end


widgetConfig = [[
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

-- Textos de recarga na tela: um por jutsu (arraste com Ctrl). Aparece quando o jutsu tem "Time Spell" ligado.
-- `widgets` guarda os textos pela posicao (entry.index) para a macro de pintura achar cada um.
function Jutsus.rebuildCounters(widgets, list)
    for key, widget in pairs(widgets) do
        widget:destroy()
        widgets[key] = nil
    end
    for _, entry in ipairs(list) do
        local widget = createLoaderWidget(widgetConfig, g_ui.getRootWidget())
        widget:setText(firstLetterUpper(entry.spellCast))
        attachSpellWidgetCallbacks(widget, entry.index, list)
        entry.widgetPos = entry.widgetPos or { x = 0, y = 50 }
        widget:setPosition(entry.widgetPos)
        if entry.enableTimeSpell then widget:show() else widget:hide() end
        widgets[entry.index] = widget
    end
end
