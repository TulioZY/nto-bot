-- Nucleo dos sistemas de jutsu (combo, fugas, buffs).
-- Concentra o que todos eles precisam, uma vez so:
--   * Spells.onOwnTalk(fn)   : fala do PROPRIO jogador. Um unico onTalk para todo o bot; cada sistema recebe (textoMinusculo, modo, textoOriginal)
--                              e aplica o seu proprio filtro (modo 44, trim...). Nao ha "primeiro que reconhece": todos os sistemas recebem toda fala.
--   * Spells.onMessage(fn)   : mensagens do jogo (mode, text)
--   * Spells.attackerCount() : quantos players bateram em voce nos ultimos instantes (as fugas sobem o limite de vida por atacante)
--   * Spells.threshold(base) : limite de vida da fuga = base + 7% por atacante
-- Um erro em um sistema nao derruba os outros (cada handler roda isolado).
Spells = Spells or {}

local ownName = player:getName()
local talkHandlers, messageHandlers = {}, {}

function Spells.onOwnTalk(handler)
    talkHandlers[#talkHandlers + 1] = handler
end

function Spells.onMessage(handler)
    messageHandlers[#messageHandlers + 1] = handler
end

onTalk(function(name, level, mode, text)
    if name ~= ownName then return end
    local lower = text:lower()
    for index = 1, #talkHandlers do
        local ok, err = pcall(talkHandlers[index], lower, mode, text)
        if not ok then warn("[Spells] erro ao tratar uma fala: " .. tostring(err)) end
    end
end)

onTextMessage(function(mode, text)
    for index = 1, #messageHandlers do
        local ok, err = pcall(messageHandlers[index], mode, text)
        if not ok then warn("[Spells] erro ao tratar uma mensagem: " .. tostring(err)) end
    end
end)

-- ---------------------------------------------------------------- atacantes
-- "You lose N hitpoints due to an attack by <nome>." de um PLAYER visivel: vale por ATTACK_WINDOW_MS.
local ATTACK_WINDOW_MS = 2500
local ATTACK_BONUS = 7 -- % de vida a mais no limite da fuga para cada atacante
local attackers = {}

Spells.onMessage(function(mode, text)
    if not text:find("hitpoints due to an attack by", 1, true) then return end
    local attackerName = text:match("You lose %d+ hitpoints due to an attack by (.+)%.")
    if not attackerName then return end
    local creature = getCreatureByName(attackerName)
    if creature and creature:isPlayer() then attackers[attackerName] = now end
end)

function Spells.attackerCount()
    local count = 0
    for attackerName, at in pairs(attackers) do
        if now - at > ATTACK_WINDOW_MS then
            attackers[attackerName] = nil
        else
            count = count + 1
        end
    end
    return count
end

function Spells.threshold(base)
    return base + Spells.attackerCount() * ATTACK_BONUS
end

-- ---------------------------------------------------------------- teclado e mouse
-- Prefere as funcoes de teclado do proprio Bot; sem API valida nao presumimos tecla apertada (evita casts acidentais).
local missingKeyboardWarning = false
local function unavailableKeyboard()
    if missingKeyboardWarning then return false end
    missingKeyboardWarning = true
    warn("[Spells] API de teclado indisponivel; hotkeys e arraste por Ctrl desativados.")
    return false
end

-- Botoes do mouse nas Manual Keys: a tecla vira "Mouse<n>" (ex.: Mouse7, Ctrl+Mouse4). Devolve nil se nao for tecla de mouse.
function ManualMouseHeld(keys)
    if type(keys) ~= "string" or not keys:find("Mouse%d") then return nil end
    for raw in keys:gmatch("[^+]+") do
        local part = raw:match("^%s*(.-)%s*$")
        local number = part:match("^Mouse(%d+)$")
        local ok, held
        if number then
            ok, held = pcall(function() return g_mouse and g_mouse.isPressed(tonumber(number)) end)
        else
            ok, held = pcall(function()
                if type(isKeyPressed) == "function" then return isKeyPressed(part) end
                return g_keyboard and g_keyboard.isKeyPressed(part)
            end)
        end
        if not (ok and held) then return false end
    end
    return true
end

function Spells.keyDown(key)
    local mouse = ManualMouseHeld(key)
    if mouse ~= nil then return mouse end
    if type(isKeyPressed) == "function" then return not not isKeyPressed(key) end
    if g_keyboard and type(g_keyboard.isKeyPressed) == "function" then return not not g_keyboard.isKeyPressed(key) end
    return unavailableKeyboard()
end

function Spells.ctrlDown()
    if type(isCtrlPressed) == "function" then return not not isCtrlPressed() end
    if g_keyboard and type(g_keyboard.isCtrlPressed) == "function" then return not not g_keyboard.isCtrlPressed() end
    return Spells.keyDown("Ctrl")
end

-- combinacao (ex.: "Ctrl+Q") ou botao do mouse
function Spells.keysDown(keys)
    local mouse = ManualMouseHeld(keys)
    if mouse ~= nil then return mouse end
    if type(areKeysPressed) == "function" then return not not areKeysPressed(keys) end
    if g_keyboard and type(g_keyboard.areKeysPressed) == "function" then return not not g_keyboard.areKeysPressed(keys) end
    -- sem leitura de combinacao: confere uma tecla de cada vez
    if type(keys) ~= "string" or keys == "" then return unavailableKeyboard() end
    local seen = false
    for raw in keys:gmatch("[^+]+") do
        local key = raw:match("^%s*(.-)%s*$")
        if key == "" then return false end
        seen = true
        local lower = key:lower()
        local pressed
        if lower == "ctrl" or lower == "control" then
            pressed = Spells.ctrlDown()
        elseif lower == "shift" and g_keyboard and type(g_keyboard.isShiftPressed) == "function" then
            pressed = g_keyboard.isShiftPressed()
        elseif lower == "alt" and g_keyboard and type(g_keyboard.isAltPressed) == "function" then
            pressed = g_keyboard.isAltPressed()
        else
            pressed = Spells.keyDown(key)
        end
        if not pressed then return false end
    end
    return seen
end

-- ---------------------------------------------------------------- prioridade da Manual Key
-- Enquanto uma Manual Key e usada, nenhum outro jutsu do bot sai (o `say` global passa por este filtro).
-- Excecao: regeneration (cura). `stopCombo` (global) e o relogio que combo/buffs/macros respeitam.
ManualPrioridade = { janela = 600, ate = 0, ultimo = {} }
local falaDoBot = say

-- Spells.lastCast = o ultimo jutsu que o bot falou (texto em minusculo, sem espacos sobrando) e quando: o Combo Lab usa
-- para saber a que jutsu pertence a mensagem laranja que aparece em seguida.
Spells.lastCast = { words = "", at = 0 }

say = function(words, ...)
    if ManualPrioridade.ate >= now and not tostring(words):lower():find("regeneration", 1, true) then return end
    Spells.lastCast.words = (tostring(words):lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " "))
    Spells.lastCast.at = now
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
