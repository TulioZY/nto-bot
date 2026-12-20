-- Motor dos BUFFS (substitui o laco de uso, o contador na tela e o registro de recarga que moravam no antigo c_loader).
-- O painel (janela, lista, botao BUFFS) fica em buffs_janela e paineis/buffs; aqui fica so o que RODA.
--
-- Dados: storage.especiaisConfig[mundo][personagem] (spellsCaster.config)
--   macroActive            : botao BUFFS ligado
--   spells[mensagem laranja] = { spellName, castSpellName, cooldownTotal (s), activeTotal (s), key ('AUTO' ou tecla),
--                                showTimer, pos, index, type, enabled }
--   estado (relogio em segundos, os.time): cooldownTime, activeTime
-- Uso: a cada 100 ms por tipo, o primeiro buff da lista (ordem do painel) que estiver pronto e permitido.
--   pronto = ligado, fora da recarga, e (AUTO ou tecla segurada).
-- Recarga: a fala laranja do PROPRIO jogador (modo 44) inicia a recarga e a duracao.
--
Buffs = Buffs or {}


local OWN_SPELL_MODE = 44 -- fala laranja
local CAST_GAP_MS = 100 -- espaco minimo entre dois usos do mesmo tipo
local PAINT_MS = 100 -- o contador muda de segundo em segundo

local castDelay = {} -- por tipo: ate quando nao usa de novo (relogio `now`)

local function config()
    return spellsCaster.config
end

-- ---------------------------------------------------------------- pode usar?
-- nil = desligado, false = em recarga ou tecla solta, true = pode. (O painel de ML depende dessa diferenca.)
-- Gancho opcional: Buffs.veto(entry) devolve true para bloquear um buff agora (ex.: Madara Forms, conforme a forma).
Buffs.veto = nil

function Buffs.canCast(entry)
    if not entry.enabled then return nil end
    if Buffs.veto and Buffs.veto(entry) then return false end
    local second = os.time()
    if entry.cooldownTime and entry.cooldownTime >= second and entry.cooldownTime - entry.cooldownTotal <= second then
        return false
    end
    if entry.key and entry.key ~= "AUTO" then return Spells.keyDown(entry.key) end
    return true
end

-- o painel de ML (paineis/buffs) embrulha spellsCaster.canCast: o laco abaixo sempre chama por ali
spellsCaster.canCast = Buffs.canCast

-- ---------------------------------------------------------------- usar
local function castFirst(kind, entries)
    if (castDelay[kind] or 0) >= now then return end
    local spells = config().spells
    for _, item in ipairs(entries) do
        local entry = spells[item.castSpellName]
        if entry and spellsCaster.canCast(entry) then
            castDelay[kind] = now + CAST_GAP_MS
            say(entry.spellName)
            return
        end
    end
end

function Buffs.tick()
    if not config().macroActive then return end
    local groups = spellsCaster.spells
    if not groups or isInPz() then return end
    if stopCombo and stopCombo >= now then return end
    for kind, entries in pairs(groups) do
        if #entries > 0 then castFirst(kind, entries) end
    end
end

-- ---------------------------------------------------------------- recarga pela fala laranja
function Buffs.onOwnTalk(text, mode)
    if mode ~= OWN_SPELL_MODE then return end
    local entry = config().spells[text:trim()]
    if not entry then return end
    local second = os.time()
    if entry.cooldownTime and entry.cooldownTime >= second then return end
    entry.cooldownTime = second + (entry.cooldownTotal or 0)
    if (entry.activeTotal or 0) > 0 then entry.activeTime = second + entry.activeTotal end
end

-- ---------------------------------------------------------------- contador na tela
function Buffs.paint()
    local cfg = config()
    if not cfg.macroActive then return end
    local widgets = spellsCaster.widgets
    if not widgets then return end
    local dragging = Spells.ctrlDown()
    local second = os.time()
    for key, widget in pairs(widgets) do
        if widget.pressedKey ~= dragging then -- Ctrl solta/prende o widget para arrastar
            if dragging then
                spellsCaster.doSetMouseMove(key)
        else
            spellsCaster.doRemoveMouseMove(key)
        end
        widget.pressedKey = dragging
        end
        local entry = cfg.spells[key]
        if entry and not entry.showTimer then
            widget:hide()
        else
            widget:show()
            local text, color = key:ucwords() .. ": 0s", "green"
            if entry then
                if entry.activeTime and entry.activeTime >= second then
                    text, color = key:ucwords() .. ": " .. (entry.activeTime - second) .. "s", "orange"
                elseif entry.cooldownTime and entry.cooldownTime >= second then
                    text, color = key:ucwords() .. ": " .. (entry.cooldownTime - second) .. "s", "red"
                elseif entry.cooldownTime or entry.activeTime then
                    entry.cooldownTime, entry.activeTime = nil, nil
                end
            end
            widget:setText(text)
            widget:setColor(color)
        end
    end
end

-- ---------------------------------------------------------------- Combo Lab: pausar/retomar so os buffs principais
-- Guarda o estado ligado/desligado original: um buff que ja estava desligado continua desligado ao retomar.
ComboLabBuffsMain = {
    suspend = function()
        local cfg = config()
        local wasOn = cfg.macroActive == true
        cfg.macroActive = false
        pcall(function() spellsCaster.visibleMacro:setOn(false) end)
        if cfg.macroActive ~= false then return nil, "main_buffs_pause_failed" end
        return { wasOn = wasOn }
    end,
    resume = function(snapshot)
        if type(snapshot) ~= "table" or type(snapshot.wasOn) ~= "boolean" then
            return false, "invalid_main_buffs_snapshot"
        end
        local cfg = config()
        cfg.macroActive = snapshot.wasOn
        pcall(function() spellsCaster.visibleMacro:setOn(snapshot.wasOn) end)
        return cfg.macroActive == snapshot.wasOn
    end,
    -- buffs com efeito ativo agora, pelos mesmos relogios da fala laranja
    status = function()
        local cfg = config()
        if cfg.macroActive ~= false then return nil, "main_buffs_not_paused" end
        local second = os.time()
        if type(second) ~= "number" then return nil, "buff_clock_unavailable" end
        if type(cfg.spells) ~= "table" then return nil, "buff_registry_unavailable" end
        local active, maximum = {}, 0
        for name, entry in pairs(cfg.spells) do
            if type(entry) == "table" and type(entry.activeTime) == "number" and entry.activeTime > second then
                local remaining = entry.activeTime - second
                maximum = math.max(maximum, remaining)
                active[#active + 1] = { name = tostring(name), remainingSeconds = remaining }
            end
        end
        table.sort(active, function(x, y) return x.name < y.name end)
        return {
            active = #active > 0,
            activeSpells = active,
            remainingSeconds = maximum,
            source = "C_Loader.config.spells.activeTime",
            observedAt = second,
        }
    end,
}

-- ---------------------------------------------------------------- ligacao com o bot
Spells.onOwnTalk(Buffs.onOwnTalk)
macro(1, Buffs.tick)
macro(PAINT_MS, Buffs.paint)
