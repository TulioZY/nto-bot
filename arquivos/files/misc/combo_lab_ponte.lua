-- Ligacao entre o combo nativo e o Combo Lab (laboratorio de combos).
-- Contratos que o laboratorio usa e que nao mudam de nome:
--   ComboLabNativeConfiguration  : le/grava/atualiza a configuracao do combo nativo
--   comboLabFront()              : true quando o laboratorio (ou o combo aplicado) cuidou deste ciclo
--   ComboLabAppliedCombo         : combo aplicado pelo laboratorio (carregado so quando existe um)

-- Devolve o combo nativo para "desligado" (botao e aparencia) depois de uma edicao do laboratorio.
local function releaseNativeCombo()
    storage.iconScripts.comboMacro = false
    if comboIcon and comboIcon.title and type(comboIcon.title.setOn) == "function" then
        pcall(comboIcon.title.setOn, comboIcon.title, false)
    end
    if comboIconWidget and type(updateComboIconAppearance) == "function" then
        pcall(updateComboIconAppearance, comboIconWidget)
    end
    return storage.iconScripts.comboMacro == false
end

local function deepCopy(value)
    return json.decode(json.encode(value))
end

local function deepEqual(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for key, value in pairs(a) do
        if not deepEqual(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

-- ---------------------------------------------------------------- configuracao do combo nativo (so dados)
do
    local path = STORAGE_DIRECTORY

    -- so mexe na configuracao com o combo desligado, sem teste de CD em andamento e na mesma pasta
    local function safe()
        return STORAGE_DIRECTORY == path and storage.iconScripts.comboMacro == false
            and not CdFinder.active()
    end

    ComboLabNativeConfiguration = {
        path = path,
        safe = safe,
        scope = function()
            return {
                character = player:getName(),
                world = g_game.getWorldName(),
                config = modules.game_bot.contentsPanel.config:getCurrentOption().text,
                clientVersion = g_game.getClientVersion(),
            }
        end,
        read = function() return deepCopy(storageProfiles) end,
        write = function(value)
            if not safe() then return false end
            storageProfiles = deepCopy(value)
            if ComboLabAppliedCombo then ComboLabAppliedCombo.invalidate("configuration_write") end
            releaseNativeCombo()
            scriptFuncs.saveProfile(path, storageProfiles)
            return deepEqual(json.decode(g_resources.readFileContents(path)), storageProfiles) -- confere o que foi gravado
        end,
        refresh = function()
            if not safe() then return false end
            local before = deepCopy(storageProfiles.comboSpells)
            Combo.refreshCounters()
            for index, row in ipairs(storageProfiles.comboSpells) do row.widgetPos = before[index].widgetPos end
            return true
        end,
    }
end

-- ---------------------------------------------------------------- combo aplicado (o laboratorio decide a ordem)
local function appliedScope()
    return ComboLabBridge and ComboLabBridge.canonicalScope(ComboLabNativeConfiguration.scope())
end

-- O que o combo aplicado pode usar do nativo. `guards` devolve os dados do alvo, ou nil quando nao pode agir.
-- Falta de informacao do jogo (visibilidade, linha de tiro, mana) conta como "nao pode".
local appliedNative = {
    clock = function() return now end,
    release = releaseNativeCombo,
    experimentSelected = function() return ComboLabRuntime and ComboLabRuntime.selected == true or false end,
    send = function(words) say(words) return true end,
    guards = function(spell)
        if not (Combo.enabled() and Combo.canAct()) then return nil end
        local target = g_game.getAttackingCreature()
        if not target or target:getHealthPercent() <= 0 or not Combo.validTarget(target) then return nil end
        local myPos, targetPos = player:getPosition(), target:getPosition()
        if not myPos or not targetPos or myPos.z ~= targetPos.z then return nil end
        if type(target.isVisible) ~= "function" or not target:isVisible() then return nil end
        if type(target.canShoot) ~= "function" or not target:canShoot() then return nil end
        if type(player.getMana) ~= "function" then return nil end
        local mana = player:getMana()
        if type(mana) ~= "number" or mana <= 0 then return nil end
        if spell and spell.manaCost ~= nil and (type(spell.manaCost) ~= "number" or mana < spell.manaCost) then return nil end
        local distance = getDistanceBetween(myPos, targetPos)
        if spell and distance > spell.distance then return nil end
        return { allowed = true, targetId = target:getId(), targetDistance = distance }
    end,
}

local appliedLoadAttempted = false

-- Combo aplicado dono do ciclo: true quando existe um (mesmo que o modulo falhe, o combo nativo nao assume).
local function appliedHook()
    if storageProfiles.comboLabRotation == nil then return false end
    if not appliedLoadAttempted then
        appliedLoadAttempted = true
        pcall(function()
            if not ComboLabCore then dofile("/files/misc/combo_lab/core.lua") end
            if not ComboLabBridge then dofile("/files/misc/combo_lab/combo_bridge.lua") end
            if not ComboLabAppliedCombo then dofile("/files/misc/combo_lab/applied_combo.lua") end
        end)
    end
    if not ComboLabAppliedCombo then
        appliedNative.release()
        return true
    end
    if not pcall(ComboLabAppliedCombo.hook, appliedNative, storageProfiles, appliedScope()) then
        appliedNative.release()
    end
    return true
end

-- ---------------------------------------------------------------- porta de entrada do laboratorio
-- Mesma tabela a cada ciclo (o laboratorio guarda a referencia). `allowed` exige o botao COMBO ligado;
-- `experimentAllowed` e para os ensaios do laboratorio, que rodam com o botao desligado.
local labHooks = {
    allowed = function() return Combo.enabled() and Combo.canAct() end,
    experimentAllowed = function() return Combo.canAct() end,
    release = releaseNativeCombo,
}

function comboLabFront()
    local lab = ComboLabRuntime
    if lab then
        local ok, owned = pcall(lab.nativeTick, lab, labHooks)
        if not ok then
            pcall(lab.stop, lab, "native_hook_error")
            return true
        end
        if owned then
            if storageProfiles.comboLabRotation ~= nil then appliedHook() end
            return true
        end
    end
    return appliedHook()
end

-- o combo aplicado recebe as falas laranja do proprio jogador
Spells.onOwnTalk(function(_, mode, original)
    if storageProfiles.comboLabRotation == nil or mode ~= 44 then return end
    if not ComboLabAppliedCombo then
        appliedNative.release()
        return
    end
    local name = player:getName()
    if not pcall(ComboLabAppliedCombo.event, appliedNative, storageProfiles, appliedScope(), name, mode, original) then
        appliedNative.release()
    end
end)
