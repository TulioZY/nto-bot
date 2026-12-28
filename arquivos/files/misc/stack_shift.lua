setDefaultTab("User")

-- Stack Shift: segurando Shift + W/A/S/D o personagem mira o monstro MAIS LONGE naquela direcao, solta os jutsus da lista
-- e devolve o alvo que ele tinha antes (o player que estava mirando).
-- O monstro do stack nunca fica como alvo guardado: o Hold-Target so guarda players, o combo fica parado durante o stack
-- (stopCombo) e o Follow Attack ignora a troca de alvo (stackBusyUntil).
--
-- Lista de jutsus: botao STACK SHIFT (aba User). Cada jutsu tem a sua recarga (s) para nao dar exhaust: depois de falado,
-- so volta a ser falado quando essa recarga passar. Dados: storage.stackShift.list = { {spell, cooldown, enabled} }.
-- Otimizacao: so mira e solta se algum jutsu estiver realmente pronto (recarga conhecida pelo cliente + a recarga acima)
-- e ha um intervalo minimo entre dois stacks.

--==[ UI ]==--
local stackz = UI.Label()
stackz:setColor(corText)
stackz:setText("~~ Stack Shift ~~")

--==[ Ajustes (ms) ]==--
local MAX_RANGE = 7 -- alcance maximo do alvo, em sqm
local CAST_DELAY = 50 -- da mira ate o 1o jutsu
local SPELL_GAP = 25 -- entre dois jutsus (quando ha mais de um)
local RESTORE_AFTER = 100 -- do ultimo jutsu ate devolver o alvo
local MIN_GAP = 450 -- minimo entre o inicio de dois stacks
local SPELL_MIN = 600 -- minimo entre duas falas do mesmo jutsu (a recarga real vem do cliente, via canCast)

local DEFAULT_SPELL = "Kosoku ido" -- stack global do jogo: quem nunca configurou comeca com ele

local lastSpell = {} -- [jutsu em minuscula] = quando foi falado pela ultima vez
local nextAllowed = 0
stackBusyUntil = 0 -- global: Follow Attack etc. ignoram a troca de alvo ate esse instante

--==[ Dados ]==--
local function key(text)
    return (tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " "))
end

-- 1a vez: usa o texto antigo (storage.stackSpell, jutsus separados por virgula); quem nunca configurou ganha o padrao
local function ensureData()
    local data = storage.stackShift
    if type(data) == "table" and type(data.list) == "table" then return data end
    data = { list = {} }
    local old = storage.stackSpell
    if old == nil then old = DEFAULT_SPELL end
    for piece in string.gmatch(tostring(old), "([^,]+)") do
        local spell = piece:trim()
        if spell:len() > 0 then data.list[#data.list + 1] = { spell = spell, cooldown = 0, enabled = true } end
    end
    storage.stackShift = data
    return data
end

local function list()
    return ensureData().list
end

--==[ Direcoes ]==--
local DIRECTIONS = {
    n = function(me, other) return other.y < me.y end,
    s = function(me, other) return other.y > me.y end,
    w = function(me, other) return other.x < me.x end,
    e = function(me, other) return other.x > me.x end,
}
local LATERAL = { -- afastamento da linha reta (desempate: o mais alinhado ganha)
    n = function(me, other) return math.abs(other.x - me.x) end,
    s = function(me, other) return math.abs(other.x - me.x) end,
    w = function(me, other) return math.abs(other.y - me.y) end,
    e = function(me, other) return math.abs(other.y - me.y) end,
}
local KEYS = { w = "n", s = "s", a = "w", d = "e" }

-- alvo valido: monstro vivo (nao conta player nem npc); summons contam
local function validMob(creature)
    if not creature:isMonster() then return false end
    local hp = creature:getHealthPercent()
    return not (hp and hp <= 0)
end

local function getStackTarget(direction)
    local inDirection, lateral = DIRECTIONS[direction], LATERAL[direction]
    if not inDirection then return nil end
    local me = pos()
    local best, bestDistance, bestLateral = nil, 0, 0
    for _, creature in pairs(getSpectators()) do
        if validMob(creature) then
            local where = creature:getPosition()
            if where and where.z == me.z and inDirection(me, where) then
                local distance = getDistanceBetween(me, where)
                if distance <= MAX_RANGE then
                    local side = lateral(me, where)
                    if distance > bestDistance or (distance == bestDistance and side < bestLateral) then
                        best, bestDistance, bestLateral = creature, distance, side
                    end
                end
            end
        end
    end
    return best
end

-- jutsus prontos agora: ligados, fora da recarga propria do jutsu e da recarga que o cliente ja conhece (canCast)
local function readySpells()
    local ready = {}
    for _, item in ipairs(list()) do
        if item.enabled ~= false then
            local gap = math.max(SPELL_MIN, (tonumber(item.cooldown) or 0) * 1000)
            local last = lastSpell[key(item.spell)]
            local fine = last == nil or now - last >= gap
            if fine and type(canCast) == "function" then
                local ok, can = pcall(canCast, item.spell, true)
                if ok and can == false then fine = false end
            end
            if fine then ready[#ready + 1] = item.spell end
        end
    end
    return ready
end

-- devolve o alvo de antes (o player); sem alvo anterior, so solta o monstro do stack
local function restoreTarget(previous)
    local back = previous and getCreatureById(previous:getId())
    if back and (back:getHealthPercent() or 1) > 0 then
        local current = g_game.getAttackingCreature()
        if not current or current:getId() ~= back:getId() then g_game.attack(back) end
    else
        g_game.cancelAttack()
    end
end

local function executeStack(target, spells)
    local previous = g_game.getAttackingCreature()
    local sameTarget = previous and previous:getId() == target:getId()
    local total = CAST_DELAY + SPELL_GAP * (#spells - 1) + RESTORE_AFTER
    stackBusyUntil = now + total + 60
    stopCombo = math.max(stopCombo or 0, stackBusyUntil) -- o combo nao solta jutsu no monstro do stack
    nextAllowed = now + math.max(MIN_GAP, total + 100)

    if not sameTarget then g_game.attack(target) end
    for index, spell in ipairs(spells) do
        schedule(CAST_DELAY + SPELL_GAP * (index - 1), function()
            lastSpell[key(spell)] = now
            say(spell)
        end)
    end
    if not sameTarget then schedule(total, function() restoreTarget(previous) end) end
end

--==[ Macro: Shift + W/A/S/D ]==--
local stackMacro = macro(50, "Stack Shift", function()
    if not modules.corelib.g_keyboard.isShiftPressed() then return end
    stopCombo = math.max(stopCombo or 0, now + 400) -- combo parado enquanto o Shift estiver pressionado
    if now < nextAllowed or #list() == 0 then return end
    for pressedKey, direction in pairs(KEYS) do
        if isKeyPressed(pressedKey) then
            if isInPz() then return end
            local spells = readySpells()
            if #spells == 0 then return end
            local target = getStackTarget(direction)
            if target then executeStack(target, spells) end
            return
        end
    end
end)

-- ligado por padrao, como antes de ter o botao; depois vale o que o jogador deixar
if storage._macros["Stack Shift"] == nil then stackMacro.setOn() end

--==[ Mini painel: lista de jutsus do stack ]==--
local window = setupUI([[
UIWindow
  size: 360 372
  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    text-align: center
    font: verdana-11px-rounded
    text: ~~ STACK SHIFT ~~
    color: #FFFFFF

  Button
    id: closeX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 6
    margin-right: 6
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded

  Label
    id: hint
    anchors.top: parent.top
    anchors.left: parent.left
    width: 330
    height: 44
    margin-top: 32
    margin-left: 12
    font: verdana-11px-rounded
    color: #9A9A9A
    text-wrap: true
    text-align: left

  ScrollablePanel
    id: listScroll
    anchors.top: parent.top
    anchors.left: parent.left
    width: 316
    height: 150
    margin-top: 82
    margin-left: 12
    vertical-scrollbar: listBar
    Panel
      id: rows
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        spacing: 3
        fit-children: true

  VerticalScrollBar
    id: listBar
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: listScroll.right
    margin-left: 2
    step: 14
    pixels-scroll: true

  Label
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 244
    margin-left: 12
    font: verdana-11px-rounded
    color: #9A9A9A
    text: Jutsu
  TextEdit
    id: spell
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 260
    margin-left: 12
    width: 220

  Label
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 244
    margin-left: 244
    font: verdana-11px-rounded
    color: #9A9A9A
    text: Recarga (s)
  TextEdit
    id: cooldown
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 260
    margin-left: 244
    width: 100

  Button
    id: save
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 292
    margin-left: 12
    width: 150
    height: 22
    font: verdana-11px-rounded
    text: Adicionar jutsu
    color: #7EE08A

  Label
    id: status
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 320
    margin-left: 12
    margin-right: 12
    height: 16
    font: verdana-11px-rounded
    color: #FF6B6B

  Button
    id: closeButton
    text: Fechar
    font: verdana-11px-rounded
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    margin-bottom: 10
    size: 100 22
]], g_ui.getRootWidget())
window:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, false) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end
window:breakAnchors()
do
    local ok, rootWidth, rootHeight = pcall(function()
        local root = g_ui.getRootWidget()
        return root:getWidth(), root:getHeight()
    end)
    if ok and type(rootWidth) == "number" and type(rootHeight) == "number" then
        window:setPosition({ x = math.max(0, math.floor((rootWidth - 360) / 2)), y = math.max(0, math.floor((rootHeight - 372) / 2)) })
    else
        window:setPosition({ x = 250, y = 120 })
    end
end

local GREEN, RED, GRAY = "#7EE08A", "#FF6B6B", "#9A9A9A"
local function child(id) return window:recursiveGetChildById(id) end
local rowsPanel, F = child("rows"), {}
for _, id in ipairs({ "spell", "cooldown", "save", "status", "hint" }) do F[id] = child(id) end
F.hint:setText("Shift + W/A/S/D: mira o monstro mais longe e solta os jutsus abaixo, na ordem. "
    .. "A recarga de cada jutsu evita exhaust (0 = usa a recarga do proprio jogo).")

local ROW = [[
UIWidget
  height: 24
  background-color: #FFFFFF12
  Label
    id: name
    phantom: true
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    margin-left: 6
    width: 150
    font: verdana-11px-rounded
    text-align: left
    color: #FFFFFF
  Label
    id: cd
    phantom: true
    anchors.left: name.right
    anchors.verticalCenter: parent.verticalCenter
    margin-left: 4
    width: 64
    font: verdana-11px-rounded
    text-align: left
    color: #9A9A9A
  Button
    id: rm
    text: X
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    margin-right: 4
    size: 20 18
    color: #FF5555
    font: verdana-11px-rounded
  Button
    id: en
    anchors.right: rm.left
    anchors.verticalCenter: parent.verticalCenter
    margin-right: 4
    size: 34 18
    font: verdana-11px-rounded
]]

local function note(text, color)
    F.status:setText(text or "")
    F.status:setColor(color or RED)
end

local build

local function cooldownText(item)
    local seconds = tonumber(item.cooldown) or 0
    return seconds > 0 and (seconds .. " s") or "jogo"
end

local function paint(row)
    local item = row.item
    row.name:setText(item.spell)
    row.cd:setText(cooldownText(item))
    local on = item.enabled ~= false
    row.en:setText(on and "ON" or "OFF")
    row.en:setColor(on and GREEN or GRAY)
end

local function makeRow(item)
    local widget = setupUI(ROW, rowsPanel)
    local row = { widget = widget, item = item }
    for _, id in ipairs({ "name", "cd", "rm", "en" }) do row[id] = widget:recursiveGetChildById(id) end
    widget.onClick = function() -- clicar na linha leva os dados para o formulario (editar a recarga)
        F.spell:setText(item.spell)
        F.cooldown:setText(tostring(tonumber(item.cooldown) or 0))
        F.save:setText("Salvar alteracoes")
        note("")
    end
    row.en.onClick = function()
        item.enabled = item.enabled == false
        paint(row)
    end
    row.rm:setTooltip("Remover (clique duas vezes)")
    local armed = 0
    row.rm.onClick = function() -- remover pede confirmacao: o 1o clique vira "?", o 2o (em ate 3 s) remove
        if now - armed > 3000 then
            armed = now
            row.rm:setText("?")
            schedule(3100, function() pcall(function() row.rm:setText("X") end) end)
            return
    end
    local items = list()
    for position, value in ipairs(items) do
        if value == item then table.remove(items, position) break end
    end
    build()
    end
    paint(row)
    return row
end

build = function()
    for _, widget in ipairs(rowsPanel:getChildren()) do widget:destroy() end
    local items = list()
    for _, item in ipairs(items) do makeRow(item) end
    if #items == 0 then
        local empty = setupUI("Label\n  height: 24\n  font: verdana-11px-rounded\n  text-align: left\n  color: #9A9A9A\n", rowsPanel)
        empty:setText("Nenhum jutsu. Adicione abaixo.")
    end
end

F.save.onClick = function()
    local spell = tostring(F.spell:getText() or ""):match("^%s*(.-)%s*$")
    if spell == "" or #spell > 200 then return note("Digite o jutsu do stack.") end
    local text = tostring(F.cooldown:getText() or ""):gsub(",", "."):match("^%s*(.-)%s*$")
    local seconds = text == "" and 0 or tonumber(text)
    if not seconds or seconds < 0 or seconds > 600 then return note("Recarga invalida (0 a 600 segundos).") end
    local items = list()
    for _, item in ipairs(items) do
        if key(item.spell) == key(spell) then -- ja existe: so atualiza a recarga (nunca duplica)
            item.spell, item.cooldown = spell, seconds
            build()
            F.save:setText("Adicionar jutsu")
            F.spell:setText("")
            F.cooldown:setText("")
            return note("Atualizado.", GREEN)
        end
    end
    items[#items + 1] = { spell = spell, cooldown = seconds, enabled = true }
    build()
    F.spell:setText("")
    F.cooldown:setText("")
    note("Jutsu adicionado.", GREEN)
end

local function close()
    window:hide()
end
child("closeButton").onClick = close
child("closeX").onClick = close

local stackListButton = UI.Button("STACK SHIFT (LISTA)", function()
    build()
    F.save:setText("Adicionar jutsu")
    F.spell:setText("")
    F.cooldown:setText("")
    note("")
    window:show()
    window:raise()
    window:focus()
end)
if ConfigsParts then ConfigsParts.add("jutsus", 40, stackListButton) end   -- painel CONFIGS > Jutsus

ensureData()

setDefaultTab("Main")
